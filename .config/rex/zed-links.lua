-- Open clicked file links in Zed on the computer running the Rex app.
--
-- Rex has no setting for the app that opens a file link. A click on a file://
-- link that a program printed (an OSC 8 hyperlink) reaches this script as
-- terminal.url_clicked. The script asks the app that owns the pane to open
-- zed://ssh/<host>/<path>, which Zed opens over SSH remoting. Links to
-- anything else, and to files that aren't on this machine, are left to Rex.
--
--   rex do ~/.config/rex/zed-links.lua --all [host=NAME]
--
-- host is the name the other computer's ssh uses for this machine. It defaults
-- to this machine's short hostname in lower case.
-- setup-rex-links.sh keeps the script running as rex-zed-links.service.

local function this_host()
  local r = rex.exec({ "hostname", "-s" })
  local name = r and r.ok and r.stdout:match("^%s*(.-)%s*$") or ""
  return name:lower()
end

local host = tostring(rex.args.host or this_host())
if host == "" then error("zed-links: no host name; pass host=NAME") end

local function percent_decode(s)
  return (s:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end))
end

local function percent_encode(s)
  return (s:gsub("[^%w%-%._~/:]", function(c) return string.format("%%%02X", c:byte()) end))
end

-- Split a file:// URL into its path and an optional line number, taken from a
-- #L12 fragment. Returns nil for any other URL.
local function file_link(url)
  local rest = url:match("^file://(.*)$")
  if not rest then return nil end
  local fragment
  rest, fragment = rest:match("^([^#]*)#?(.*)$")
  local path = rest:match("^[^/]*(/.*)$")
  if not path then return nil end
  return percent_decode(path), fragment:match("^L(%d+)")
end

local function exists(path)
  local r = rex.exec({ "test", "-e", path })
  return r ~= nil and r.ok
end

-- A path may end in :line or :line:column, which Zed understands. Return the
-- path as written if it exists, or nil.
local function existing(path)
  if exists(path) then return path end
  local bare = path:match("^(.-):%d+:%d+$") or path:match("^(.-):%d+$")
  if bare and exists(bare) then return path end
  return nil
end

rex.on("terminal.url_clicked", function(ctx, ev)
  local path, line = file_link(ev.url or "")
  if not path then return end
  path = existing(path)
  if not path then return end
  if line then path = path .. ":" .. line end

  local client = ctx.client_id
  if not client then
    local described = rex.session.describe_block{ block_id = ctx.block_id }
    client = described and described.block and described.block.owner
  end
  if not client then
    rex.log("zed-links: no app owns the pane, so nothing can open " .. path)
    return
  end

  local _, err = rex.call("client.perform", {
    client_id = client,
    action    = "client.url.open",
    args      = { url = "zed://ssh/" .. host .. percent_encode(path) },
  })
  if err then rex.log("zed-links: " .. tostring(err)) end
end)

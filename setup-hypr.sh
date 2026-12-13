#!/usr/bin/env bash
# Omarchy only: load the personal Hyprland keybindings in
# .config/hypr/bindings.lua through a small loader, rather than a symlink.
#
# Hyprland's config does require("hypr.bindings") and watches the file. A
# symlink into this repo dangles whenever the repo is missing, moved, or mid
# pull/reset, and a reload in that window fails with an error banner. The
# loader is a real file that only runs the repo's bindings when they exist, so
# a missing repo means "no personal bindings for now", never a broken config.
# Idempotent.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$DIR/files.sh"
is_omarchy || exit 0

SRC="$DIR/.config/hypr/bindings.lua"
DST="$HOME/.config/hypr/bindings.lua"
MARKER="-- Managed by dotfiles/setup-hypr.sh"

echo "==> Linking Hyprland bindings"

# Lua long-bracket string, so any path is taken literally.
loader="$MARKER. Edits go in $SRC.
-- Loads the personal bindings only when the repo file is there; see
-- setup-hypr.sh for why this is not a symlink.
local path = [==[$SRC]==]
local file = io.open(path, \"r\")
if file then
  file:close()
  local ok, err = pcall(dofile, path)
  if not ok then
    print(\"dotfiles: could not load \" .. path .. \": \" .. tostring(err))
    os.execute(\"omarchy-notification-send 'Hyprland bindings' 'dotfiles bindings.lua failed to load, see hyprctl configerrors' >/dev/null 2>&1 &\")
  end
end
"

mkdir -p "$(dirname "$DST")"
if [ -L "$DST" ]; then
  rm "$DST"                       # the old symlink into the repo
elif [ -e "$DST" ] && ! head -1 "$DST" | grep -qF "$MARKER"; then
  backup="$DST.bak"
  [ -e "$backup" ] && backup="$DST.bak.$(date +%s)"
  mv "$DST" "$backup"
  echo "   backup: $DST -> $backup"
fi

if [ "$(cat "$DST" 2>/dev/null)" != "$loader" ]; then
  # Write beside it and rename, so Hyprland never reads a half-written file.
  printf '%s' "$loader" >"$DST.tmp.$$"
  mv -f "$DST.tmp.$$" "$DST"
  echo "   loader: $DST -> $SRC"
fi

# The loader isn't watched for changes in the repo file, so apply them now.
if command -v hyprctl >/dev/null 2>&1 && hyprctl version >/dev/null 2>&1; then
  hyprctl reload >/dev/null
  errors="$(hyprctl configerrors 2>/dev/null | grep -v '^\s*$' || true)"
  if [ -n "$errors" ]; then
    echo "   hyprland config errors:" >&2
    echo "$errors" | sed 's/^/     /' >&2
  else
    echo "   reloaded Hyprland"
  fi
fi

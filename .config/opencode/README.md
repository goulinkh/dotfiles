# OpenCode

OpenCode v2 set up to match Pi, which stays the main agent: same models,
instructions and skills. Everything here is linked into `~/.config/opencode`
by [files.sh](../../files.sh), except `cli.json`, which is merged (see below).

| Path | What it is |
|---|---|
| `opencode.jsonc` | Server config: plugins (including memory) and permissions; its model and providers are written by [setup-agent-models.sh](../../setup-agent-models.sh) from [agent-models.txt](../../agent-models.txt) |
| `AGENTS.md` | Links to Pi's instructions |
| `cli.dotfiles.json` | TUI settings, merged into `cli.json` |
| `plugins/rich-markdown` | Markdown like pi-rich-markdown: tables, images, Mermaid, icons, badges |
| `plugins/rex-theme` | The `rex` theme, built from Rex's terminal colours |
| `plugins/claude-prompt` | A prompt styled like Claude Code's, and no padding around sessions |
| `plugins/memory-sync` | Syncs the Claude memory vault when OpenCode starts and exits |
| `plugins/usage-status` | Account usage for the selected model beside the prompt |
| `skills/commit-changes` | OpenCode-only skill; shared skills come from `~/.agents/skills` |

## Setup

[packages/opencode.sh](../../packages/opencode.sh) installs OpenCode into
`~/.opencode/bin`, or updates it, on `install.sh` and `dotsync`.
[setup-opencode.sh](../../setup-opencode.sh), run by `install.sh` and
`dotsync`, then:

- merges `cli.dotfiles.json` into `cli.json`. OpenCode rewrites `cli.json`
  whenever a setting changes in the TUI, which would replace a symlink. Keys in
  `cli.dotfiles.json` win; settings made in the TUI under other keys are kept.
- writes `themes/rex.json`, so the theme exists before OpenCode first starts.
- copies Pi's OpenRouter key and GitHub Copilot login from
  `~/.pi/agent/auth.json`, unless OpenCode has its own login for that
  integration. Pi's Anthropic, OpenAI Codex and Google logins aren't shared:
  their refresh tokens rotate or belong to another OAuth client, so sharing
  them would sign one of the two agents out. Log in to those inside OpenCode
  (`opencode auth login`); Claude comes from Claude Code's login through
  `opencode-claude-auth`.

Changes to `opencode.jsonc` take effect after `opencode service restart`.

## Memory

[opencode-claude-memory](https://github.com/kuitos/opencode-claude-memory)
gives OpenCode long-term memory in Claude Code's format and folder,
`~/.claude/projects/<project>/memory/`, so memories written by OpenCode or
Claude Code are read by both. It adds the `memory_*` tools, recalls relevant
memories before each turn, extracts new ones after a session goes idle, and
consolidates them about once a day. These steps are model calls on the default
model. Pi has no memory system.

The memory follows you across machines through a private git repository,
`goulinkh/claude-memory-vault`, cloned to `~/claude-memory-vault`.
[setup-claude-memory.sh](../../setup-claude-memory.sh) makes every
`~/.claude/projects/*/memory` folder a symlink into it and installs a
15-minute sync timer. A git project is stored under its remote
(`git@github.com:me/x.git` is `projects/git-github.com-me-x`), so every checkout
of it shares one memory wherever it is; other folders are stored by their path
under the home folder (`~/Notes` is `projects/home-Notes`). The
`memory-sync` plugin and Claude Code's session hooks also sync when a session
starts and ends. The script, `~/.claude/memory-vault/vault-sync.sh`, explains
the details; `vault-sync.sh status` shows the last result.

## Rex theme

Rex can't tell programs its colours (its server answers palette queries with
its own defaults), so the `rex-theme` plugin reads the dark and light theme
IDs from Rex's settings (`~/.config/rex-community/settings.ini` on Linux) and
looks them up in Rex's built-in themes (`rex-themes.json`, extracted from the
Rex client) or its custom themes. It rewrites `themes/rex.json` when Rex's
settings change and makes OpenCode reload it. OpenCode follows the terminal's
dark or light mode, as Rex does. The background stays transparent, so
OpenCode draws on Rex's own background.

Plugin options in `cli.json`, or environment variables:

| Option | Env var | Default |
|---|---|---|
| `dark` | `OPENCODE_REX_THEME_DARK` | Rex's `darkThemeId`, else `merino-dark` |
| `light` | `OPENCODE_REX_THEME_LIGHT` | Rex's `lightThemeId`, else `merino-light` |
| `inheritBackground` | `OPENCODE_REX_THEME_INHERIT_BACKGROUND` | `true`; clears the active theme's default background so OpenCode inherits the terminal's |

Each takes a Rex theme ID or a path to a Rex theme `.json` file. To refresh
`rex-themes.json` after a Rex update, re-extract the built-in theme list from
the `rex-community` binary.

## Claude Code prompt

The `claude-prompt` plugin replaces the prompt's side bar and shaded panel with
a rule above and below the input and a `❯` sign before it. The agent and model
line moves under the lower rule. OpenCode has no API for restyling the prompt,
so the plugin finds the prompt's boxes when OpenCode builds them and overrides
their border, background and padding. A change to OpenCode's prompt layout
makes the plugin leave the prompt alone rather than break it.

It also removes the padding OpenCode keeps around a session: two columns on
each side, a row at the bottom, and a row above the prompt reserved for
"Jump to latest ↓", which now only takes space while it shows. Session tabs
are off (`tabs.mode` in `cli.dotfiles.json`).

| Option | Env var | Default |
|---|---|---|
| `symbol` | `OPENCODE_CLAUDE_PROMPT_SYMBOL` | `❯` |
| `rule` | `OPENCODE_CLAUDE_PROMPT_RULE` | `border`; also `muted`, `agent`, or `#hex` |
| `compact` | `OPENCODE_CLAUDE_PROMPT_COMPACT` | `true`; `false` keeps OpenCode's session padding |

## Usage status

The `usage-status` plugin shows the selected model's account usage under the
prompt, as [pi-usage](https://github.com/goulinkh/pi-usage) does in Pi's footer:
Codex and Claude rate-limit windows, the Copilot premium quota, Antigravity
quota pools, and, for OpenRouter, the dollars the key has spent against its own
spending limit (`$14.25/$450`). It loads pi-usage from Pi's install
(`~/.pi/agent/git/github.com/goulinkh/pi-usage`) instead of copying it, so it
uses Pi's `pi-usage` settings (`usageMode`, `modelProviders`) and shares Pi's
usage cache: Pi and OpenCode send one request per account between them. It
shows nothing until Pi has installed a pi-usage version with
`src/usage/standalone.ts`.

Subscription quotas come from Pi's logins, read-only. Usage belongs to the
account, so it matches OpenCode's as long as both are logged in to the same
account. OpenCode's `openai` provider counts as Codex when OpenCode logged in
with ChatGPT. The OpenRouter key is the one OpenCode sends, else Pi's key or
`OPENROUTER_API_KEY`; a key OpenRouter rejects shows `unavailable`. The status
refreshes when the model changes and after each turn.

| Option | Env var | Default |
|---|---|---|
| `mode` | `OPENCODE_USAGE_STATUS_MODE` | Pi's `usageMode`; `used` or `left` |
| `source` | `OPENCODE_USAGE_STATUS_SOURCE` | Pi's install of pi-usage; or a checkout |

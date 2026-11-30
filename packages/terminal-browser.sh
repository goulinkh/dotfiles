#!/usr/bin/env bash
# terminal-browser: install or update, and link agent skills non-interactively
# (no manual `terminal-browser setup` needed).
#
#   macOS  Homebrew cask (`brew install --cask terminal-browser`)
#   Linux  official installer into ~/.local/bin/terminal-browser
set -euo pipefail

export PATH="$HOME/.local/bin:$PATH"

os="$(uname -s)"
case "$os" in
  Darwin)
    if ! command -v brew >/dev/null 2>&1; then
      echo "==> terminal-browser: Homebrew missing, skipping" >&2
      exit 1
    fi
    if brew list --cask terminal-browser >/dev/null 2>&1; then
      echo "==> terminal-browser already installed (Homebrew cask)"
    elif command -v terminal-browser >/dev/null 2>&1; then
      echo "==> Updating terminal-browser"
      TERMINAL_BROWSER_SKIP_SETUP=1 terminal-browser upgrade </dev/null
    else
      echo "==> Installing terminal-browser (Homebrew cask)"
      brew install --cask terminal-browser
    fi
    ;;
  Linux)
    if command -v terminal-browser >/dev/null 2>&1; then
      echo "==> Updating terminal-browser"
      TERMINAL_BROWSER_SKIP_SETUP=1 terminal-browser upgrade </dev/null
    else
      echo "==> Installing terminal-browser"
      TERMINAL_BROWSER_SKIP_SETUP=1 curl -fsSL https://terminal-browser.sh/install | bash
    fi
    ;;
  *)
    echo "==> terminal-browser: unsupported OS $os" >&2
    exit 0
    ;;
esac

if ! command -v terminal-browser >/dev/null 2>&1; then
  echo "==> terminal-browser binary not found on PATH after install" >&2
  exit 1
fi

# Link agent skills (~/.agents/skills/terminal-browser, Claude, Codex, etc.)
# and editor terminal-image settings without an interactive /dev/tty prompt.
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/terminal-browser"
mkdir -p "$state_dir"
if [ ! -f "$state_dir/skills-choice" ]; then
  printf 'yes\n' >"$state_dir/skills-choice"
fi

echo "==> Linking terminal-browser agent skills"
if [ "$os" = "Linux" ] && command -v setsid >/dev/null 2>&1; then
  # Detach /dev/tty so `setup` accepts defaults non-interactively and also
  # installs the AppArmor userns profile when Ubuntu requires it.
  setsid -w terminal-browser setup </dev/null >/dev/null || terminal-browser config path >/dev/null
else
  # Any non-help, non-setup subcommand triggers ensureSetup() silently.
  terminal-browser config path >/dev/null
fi

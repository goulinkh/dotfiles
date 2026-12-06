#!/usr/bin/env bash
# Claude Code: install it if it's missing, otherwise update it. install.sh and
# dotsync (through packages/update.sh) both run this. It uses the native
# installer, which puts claude in ~/.local/bin (on PATH through .zshrc).
#
# No login is needed: .claude/settings.json sends Claude Code through the magpie
# gateway on thinklab (setup-magpie.sh), with this machine's gateway key.
set -euo pipefail

BIN="$HOME/.local/bin/claude"

echo "==> Claude Code"
if [ -x "$BIN" ]; then
  "$BIN" update
else
  curl -fsSL https://claude.ai/install.sh | bash
fi

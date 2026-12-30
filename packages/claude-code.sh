#!/usr/bin/env bash
# Claude Code: install it if it's missing, otherwise update it. install.sh and
# dotsync (through packages/update.sh) both run this. It uses the native
# installer, which puts claude in ~/.local/bin (on PATH through .zshrc).
#
# It runs on this machine's own Claude login: `claude auth login` once per machine.
set -euo pipefail

BIN="$HOME/.local/bin/claude"

echo "==> Claude Code"
if [ -x "$BIN" ]; then
  "$BIN" update
else
  curl -fsSL https://claude.ai/install.sh | bash
fi

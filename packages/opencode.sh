#!/usr/bin/env bash
# OpenCode v2: install it if it's missing, otherwise update it. install.sh
# and dotsync (through packages/update.sh) both run this, so machines set up
# before OpenCode joined the dotfiles get it on their next sync.
#
# OpenCode lives in ~/.opencode/bin, put on PATH by .zshrc. Its configuration
# is set up by setup-opencode.sh.
set -euo pipefail

BIN="$HOME/.opencode/bin/opencode"

echo "==> OpenCode"
if [ -x "$BIN" ]; then
  "$BIN" upgrade --method curl
else
  curl -fsSL https://opencode.ai/v2/install | bash -s -- --no-modify-path
fi

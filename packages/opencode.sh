#!/usr/bin/env bash
# OpenCode v2: install it, or update the copy that's already there.
#
#   packages/opencode.sh           install OpenCode if it's missing, otherwise update it
#   packages/opencode.sh --update  update only; skip machines without OpenCode
#
# OpenCode lives in ~/.opencode/bin, put on PATH by .zshrc. Its configuration
# is set up by setup-opencode.sh.
set -euo pipefail

UPDATE_ONLY=0
case "${1:-}" in
  --update) UPDATE_ONLY=1 ;;
  "") ;;
  *) echo "usage: $0 [--update]" >&2; exit 2 ;;
esac

BIN="$HOME/.opencode/bin/opencode"

echo "==> OpenCode"
if [ -x "$BIN" ]; then
  "$BIN" upgrade --method curl
elif [ "$UPDATE_ONLY" -eq 1 ]; then
  echo "   not installed, skipping"
else
  curl -fsSL https://opencode.ai/v2/install | bash -s -- --no-modify-path
fi

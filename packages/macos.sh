#!/usr/bin/env bash
# macOS tools via Homebrew (+ colorls gem), then shared mise tools. Idempotent.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if ! command -v brew >/dev/null 2>&1; then
  echo "==> Homebrew missing — install from https://brew.sh then re-run" >&2
  exit 1
fi

echo "==> brew install"
brew install fzf bat neovim jq mise gh tmux

# Shared global runtimes/CLIs via mise.
bash "$DIR/common.sh"

# Google Cloud CLI: Homebrew cask on macOS, mise on Linux.
bash "$DIR/gcloud.sh"

# OpenCode v2, configured by setup-opencode.sh.
bash "$DIR/opencode.sh"

# Claude Code, on this machine's own Claude login (not magpie).
bash "$DIR/claude-code.sh"

# Blood and its agent skill.
bash "$DIR/blood.sh"

# terminal-browser and its agent skills.
bash "$DIR/terminal-browser.sh"

# Maple Mono NF.
bash "$DIR/maple-mono.sh"

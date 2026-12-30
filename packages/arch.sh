#!/usr/bin/env bash
# Arch Linux and Omarchy tools via pacman, then shared mise tools.
# Idempotent.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# No -y: refreshing the package databases without upgrading is a partial
# upgrade, which Arch doesn't support. If a download fails, upgrade the system
# first (omarchy-update on Omarchy, sudo pacman -Syu elsewhere), then re-run.
# base-devel + libraries: needed for AUR builds and for mise to compile Python
# from source. mise and gh are Arch packages, so pacman keeps them updated.
# clang: Blood compiles with it (16 or newer).
echo "==> pacman install (sudo)"
sudo pacman -S --needed --noconfirm \
  zsh fzf bat neovim vim jq curl git github-cli wl-clipboard unzip screen tmux \
  htop fontconfig mise base-devel clang openssl zlib xz tk

# Maple Mono NF: code + terminal font for Zed, VS Code and the terminals.
bash "$DIR/maple-mono.sh" || echo "   font install failed — re-run: ./packages/maple-mono.sh" >&2

# Shared global runtimes/CLIs via mise.
bash "$DIR/common.sh"

# Rex server (standalone binary + personal server unit); updates an existing install.
bash "$DIR/rex.sh"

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

# Omarchy: desktop apps and defaults.
if [ -d /usr/share/omarchy ] || [ -d "$HOME/.local/share/omarchy" ]; then
  bash "$DIR/omarchy.sh"
fi

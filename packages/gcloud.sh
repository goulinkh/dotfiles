#!/usr/bin/env bash
# Google Cloud CLI (gcloud): install it if it's missing. install.sh and dotsync
# (through packages/update.sh) both run this, so machines set up before gcloud
# joined the dotfiles get it on their next sync.
#
# macOS uses the Homebrew cask, which brings its own Python. mise's gcloud
# plugin needs Python 3.10+, and macOS only ships 3.9, so it fails there.
# The cask updates itself (`gcloud components update`), so it can't be pinned.
set -euo pipefail

GCLOUD_VERSION="594.0.1"

echo "==> gcloud"
case "$(uname -s)" in
  Darwin)
    if brew list --cask gcloud-cli >/dev/null 2>&1; then
      echo "   already installed"
    else
      brew install --cask gcloud-cli
    fi
    ;;
  Linux)
    command -v mise >/dev/null 2>&1 || export PATH="$HOME/.local/bin:$PATH"
    mise use -g "gcloud@$GCLOUD_VERSION"
    ;;
  *)
    echo "   unsupported OS — install gcloud manually" >&2
    ;;
esac

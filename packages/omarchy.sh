#!/usr/bin/env bash
# Desktop apps and defaults on Omarchy, run by packages/arch.sh. Idempotent.
#   Brave        the default browser (Omarchy installs it)
#   Thunderbird  mail, on Super+Shift+E (.config/hypr/bindings.lua)
#   Spotifast    native Spotify client, on Super+Shift+M
set -euo pipefail

echo "==> Omarchy apps"
omarchy-pkg-add thunderbird
# The prebuilt release; the spotifast package compiles it with cargo.
omarchy-pkg-aur-add spotifast-bin

if [ "$(omarchy-default-browser)" != brave ]; then
  omarchy-default-browser brave
fi
echo "   brave, thunderbird and spotifast installed"

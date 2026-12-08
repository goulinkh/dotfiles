#!/usr/bin/env bash
# Open file links clicked in a Rex pane in Zed, on machines that run a Rex
# server for the Rex app to reach remotely.
#
# Rex has no setting for the app that opens a file link, so
# .config/rex/zed-links.lua (linked by files.sh) listens for the click and
# asks the Rex app to open the file in Zed over SSH remoting. This script keeps
# it running as the systemd user unit rex-zed-links.service.
#
# The Rex app's computer must reach this machine with `ssh <short hostname>`.
# Skipped on macOS, where the Rex app runs its own local server, and on
# machines without a rex.service unit.
#
# Safe to re-run; install.sh and sync.sh call it.
set -euo pipefail

UNIT=rex-zed-links.service
UNITS="$HOME/.config/systemd/user"
SCRIPT="${XDG_CONFIG_HOME:-$HOME/.config}/rex/zed-links.lua"

[ "$(uname -s)" = Linux ] || exit 0
[ -e "$UNITS/rex.service" ] || exit 0

echo "==> Rex file links in Zed"
REX="$(command -v rex || true)"
if [ -z "$REX" ]; then
  echo "   rex isn't on PATH; skipped" >&2
  exit 0
fi
if [ ! -e "$SCRIPT" ]; then
  echo "   $SCRIPT is missing; run ./sync.sh to link it" >&2
  exit 1
fi
if ! systemctl --user show-environment >/dev/null 2>&1; then
  echo "   no systemd user session; skipped" >&2
  exit 0
fi

# The script exits when the server stops, so the unit restarts it until the
# server is back. --autostart=false keeps it from starting a second server.
unit="$(cat <<EOF
[Unit]
Description=Open file links clicked in Rex panes in Zed
After=rex.service
StartLimitIntervalSec=0

[Service]
ExecStart=$REX --autostart=false do $SCRIPT --all
Restart=always
RestartSec=10s

[Install]
WantedBy=default.target
EOF
)"

if [ "$(cat "$UNITS/$UNIT" 2>/dev/null || true)" = "$unit" ] \
  && systemctl --user is-active -q "$UNIT"; then
  echo "   $UNIT is running"
  exit 0
fi
printf '%s\n' "$unit" >"$UNITS/$UNIT"
systemctl --user daemon-reload
systemctl --user enable "$UNIT" >/dev/null 2>&1
systemctl --user restart "$UNIT"
echo "   $UNIT started"

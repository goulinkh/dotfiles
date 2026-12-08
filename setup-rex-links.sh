#!/usr/bin/env bash
# Open files clicked in a Rex pane in Zed. Rex has no setting for the app
# that opens a clicked file, so each side does the part it can.
#
# macOS, where the Rex app runs: for a path in a pane on another machine, the
# app downloads the file and opens that copy in the Mac's default app for its
# type. This script makes Zed that default for text and code files. The copy
# isn't the file on the other machine, so edits to it aren't saved back.
#
# Linux machines with a rex.service unit, which the Rex app reaches remotely:
# for a file:// hyperlink that a program printed, the server reports the
# click. .config/rex/zed-links.lua (linked by files.sh) listens for it and
# asks the Rex app to open the file itself in Zed over SSH remoting, which
# needs the Mac to reach this machine with `ssh <short hostname>`. This script
# keeps it running as the systemd user unit rex-zed-links.service.
#
# Safe to re-run; install.sh and sync.sh call it.
set -euo pipefail

UNIT=rex-zed-links.service
UNITS="$HOME/.config/systemd/user"
SCRIPT="${XDG_CONFIG_HOME:-$HOME/.config}/rex/zed-links.lua"

# Generic types first, then extensions, since macOS gives many extensions a
# type of their own that another app (often Xcode) already claims. Left out on
# purpose: html, svg, pdf and images, which read better in a browser or
# Preview, and names without an extension, such as Makefile, which macOS
# can't tell apart from any other data file.
ZED_TYPES=(
  public.plain-text public.source-code public.script
  .txt .md .markdown .mdx .rst .log
  .conf .cfg .ini .toml .yaml .yml .json .jsonc .json5 .jsonl .xml .csv .tsv
  .lock .diff .patch
  .sh .bash .zsh .fish .py .rb .pl .lua
  .js .mjs .cjs .jsx .ts .mts .cts .tsx .vue .svelte .css .scss .sass .less
  .go .rs .c .h .cc .cpp .cxx .hpp .hh .m .mm .swift
  .java .kt .kts .scala .cs .php .dart .ex .exs .erl .hs .ml .zig .r .jl .el
  .sql .graphql .gql .proto .tf .hcl .nix .vim .gradle .cmake .mk .tmpl
)

zed_bundle_id() {
  osascript -e 'id of app "Zed"' 2>/dev/null \
    || osascript -e 'id of app "Zed Preview"' 2>/dev/null \
    || true
}

zed_default_app() {
  echo "==> Rex file links in Zed"
  local zed
  zed="$(zed_bundle_id)"
  if [ -z "$zed" ]; then
    echo "   Zed isn't installed; skipped" >&2
    return 0
  fi
  if ! command -v duti >/dev/null 2>&1; then
    if ! command -v brew >/dev/null 2>&1; then
      echo "   duti and Homebrew are missing; skipped" >&2
      return 0
    fi
    brew install duti >/dev/null
  fi
  local type refused=""
  for type in "${ZED_TYPES[@]}"; do
    duti -s "$zed" "$type" all 2>/dev/null || refused="$refused $type"
  done
  if [ -n "$refused" ]; then
    echo "   macOS refused:$refused" >&2
  fi
  echo "   Zed is the default app for text and code files"
}

zed_links_unit() {
  [ -e "$UNITS/rex.service" ] || return 0

  echo "==> Rex file links in Zed"
  local rex unit
  rex="$(command -v rex || true)"
  if [ -z "$rex" ]; then
    echo "   rex isn't on PATH; skipped" >&2
    return 0
  fi
  if [ ! -e "$SCRIPT" ]; then
    echo "   $SCRIPT is missing; run ./sync.sh to link it" >&2
    return 1
  fi
  if ! systemctl --user show-environment >/dev/null 2>&1; then
    echo "   no systemd user session; skipped" >&2
    return 0
  fi

  # The script exits when the server stops, so the unit restarts it until the
  # server is back. --autostart=false keeps it from starting a second server.
  unit="$(cat <<EOF
[Unit]
Description=Open file links clicked in Rex panes in Zed
After=rex.service
StartLimitIntervalSec=0

[Service]
ExecStart=$rex --autostart=false do $SCRIPT --all
Restart=always
RestartSec=10s

[Install]
WantedBy=default.target
EOF
)"

  if [ "$(cat "$UNITS/$UNIT" 2>/dev/null || true)" = "$unit" ] \
    && systemctl --user is-active -q "$UNIT"; then
    echo "   $UNIT is running"
    return 0
  fi
  printf '%s\n' "$unit" >"$UNITS/$UNIT"
  systemctl --user daemon-reload
  systemctl --user enable "$UNIT" >/dev/null 2>&1
  systemctl --user restart "$UNIT"
  echo "   $UNIT started"
}

case "$(uname -s)" in
  Darwin) zed_default_app ;;
  Linux)  zed_links_unit ;;
esac

#!/usr/bin/env bash
# Open files clicked in a Rex pane in Zed, as the files themselves on the
# machine they are on, so edits on either side show up on the other. Rex has
# no setting for the app that opens a clicked file, so each side does the part
# it can.
#
# macOS, where the Rex app runs: for a path in a pane on another machine, the
# app downloads the file to ~/Downloads/Rex/<host>/ and opens that copy in the
# Mac's default app for its type. This script builds Rex Zed Links.app from
# rex-links/ and makes it that default for text and code files. It reads from
# the copy where the file came from and has Zed open the file over SSH
# remoting, which needs `ssh <host>` to work from the Mac. Any other file it
# is given goes to Zed as it is.
#
# Linux machines with a rex.service unit, which the Rex app reaches remotely:
# for a file:// hyperlink that a program printed, the server reports the
# click. .config/rex/zed-links.lua (linked by files.sh) listens for it and
# asks the Rex app to open the file in Zed the same way. This script keeps it
# running as the systemd user unit rex-zed-links.service.
#
# Safe to re-run; install.sh and sync.sh call it.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

UNIT=rex-zed-links.service
UNITS="$HOME/.config/systemd/user"
SCRIPT="${XDG_CONFIG_HOME:-$HOME/.config}/rex/zed-links.lua"

APP="$HOME/Applications/Rex Zed Links.app"
APP_ID=dotfiles.rex-zed-links
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

# Generic types first, then extensions, since macOS gives many extensions a
# type of their own that another app (often Xcode) already claims. Left out on
# purpose: html, svg, pdf and images, which read better in a browser or
# Preview, and names without an extension, such as Makefile, which macOS
# can't tell apart from any other data file.
LINK_TYPES=(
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

# Builds the app again only when its source changed.
build_links_app() {
  local stamp="$APP/Contents/Resources/source.sha256" hash
  hash="$(cat "$DIR/rex-links/ZedLinks.swift" "$DIR/rex-links/Info.plist" | shasum -a 256 | cut -d' ' -f1)"
  if [ "$(cat "$stamp" 2>/dev/null || true)" = "$hash" ]; then
    return 0
  fi
  rm -rf "$APP"
  mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
  swiftc -O -o "$APP/Contents/MacOS/rex-zed-links" "$DIR/rex-links/ZedLinks.swift"
  cp "$DIR/rex-links/Info.plist" "$APP/Contents/Info.plist"
  printf '%s\n' "$hash" >"$stamp"
  codesign --force --sign - "$APP" >/dev/null 2>&1
  "$LSREGISTER" -f "$APP"
  echo "   built $APP"
}

links_app() {
  echo "==> Rex file links in Zed"
  local result
  if ! osascript -e 'id of app "Zed"' >/dev/null 2>&1 \
    && ! osascript -e 'id of app "Zed Preview"' >/dev/null 2>&1; then
    echo "   Zed isn't installed; skipped" >&2
    return 0
  fi
  if ! command -v swiftc >/dev/null 2>&1; then
    echo "   swiftc is missing (xcode-select --install); skipped" >&2
    return 0
  fi
  build_links_app
  # macOS asks you to confirm each type that changes, so the first run on a
  # Mac shows a dialog per type. A re-run changes none and asks nothing.
  if result="$(swift -suppress-warnings "$DIR/rex-links/default-app.swift" "$APP_ID" "${LINK_TYPES[@]}")"; then
    echo "   Rex Zed Links is the default app for text and code files"
  else
    echo "   macOS ${result#*$'\n'}" >&2
    return 1
  fi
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
  Darwin) links_app ;;
  Linux)  zed_links_unit ;;
esac

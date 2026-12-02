#!/usr/bin/env bash
# Set up Pi's long-term memory (pi-memory) on this machine:
#   1. clone the private vault (goulinkh/pi-wiki-vault) to ~/pi-wiki-vault, seeding it if empty
#   2. link ~/.pi/agent/memory (pi-memory's folder) to the vault's memory/ folder
#   3. install a 15-minute background sync: launchd on macOS, a systemd user timer on Ubuntu
#   4. remove what the earlier pi-jev-wiki setup left behind
# The memory-vault Pi extension syncs at session start, after work, and at exit.
# Safe to re-run; install.sh and sync.sh call it.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EXT="$DIR/.pi/agent/extensions/memory-vault"
AGENT_DIR="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}"
VAULT="${PI_WIKI_VAULT:-$HOME/pi-wiki-vault}"
REMOTE="${PI_WIKI_VAULT_REMOTE:-git@github.com:goulinkh/pi-wiki-vault.git}"
# Used when SSH to GitHub fails; git then authenticates through gh (gh auth setup-git).
HTTPS_REMOTE="https://github.com/goulinkh/pi-wiki-vault.git"
SYNC="$AGENT_DIR/extensions/memory-vault/vault-sync.sh"
LABEL="com.goulinkh.pi-memory-vault-sync"
UNIT="pi-memory-vault-sync"
MEMORY="$AGENT_DIR/memory"

echo "==> Pi memory vault (pi-memory)"

if [ ! -d "$VAULT/.git" ]; then
  if GIT_SSH_COMMAND="ssh -o BatchMode=yes -o ConnectTimeout=15" git clone -q "$REMOTE" "$VAULT" 2>/dev/null; then
    echo "   cloned $REMOTE -> $VAULT"
  elif [ -z "${PI_WIKI_VAULT_REMOTE:-}" ] && GIT_TERMINAL_PROMPT=0 git clone -q "$HTTPS_REMOTE" "$VAULT" 2>/dev/null; then
    echo "   cloned $HTTPS_REMOTE -> $VAULT (SSH to GitHub failed)"
  else
    echo "   could not clone the vault over SSH or HTTPS — check GitHub access (ssh -T git@github.com, gh auth status), then re-run: ./setup-pi-memory.sh" >&2
    exit 1
  fi
fi

# Seed a fresh vault with its README, ignore rules, and merge rules.
for f in README.md .gitignore .gitattributes; do
  [ -e "$VAULT/$f" ] || { cp "$EXT/vault-template/$f" "$VAULT/$f"; echo "   seeded $f"; }
done
mkdir -p "$VAULT/memory"

# Background commits must not need a signing key or a prompt.
git -C "$VAULT" symbolic-ref -q HEAD >/dev/null || git -C "$VAULT" checkout -q main
git -C "$VAULT" rev-parse -q --verify HEAD >/dev/null || git -C "$VAULT" symbolic-ref HEAD refs/heads/main
git -C "$VAULT" config commit.gpgsign false
git -C "$VAULT" config branch.main.remote origin
git -C "$VAULT" config branch.main.merge refs/heads/main

# pi-memory writes to ~/.pi/agent/memory; point it at the vault. Memory written before
# the link existed moves into the vault, unless the vault already holds a file by that name.
mkdir -p "$AGENT_DIR"
if [ -L "$MEMORY" ]; then
  [ "$(readlink "$MEMORY")" = "$VAULT/memory" ] || ln -sfn "$VAULT/memory" "$MEMORY"
elif [ -d "$MEMORY" ]; then
  if (cd "$MEMORY" && find . -type f | while IFS= read -r f; do [ ! -e "$VAULT/memory/$f" ] || exit 1; done); then
    cp -R "$MEMORY/." "$VAULT/memory/"
    rm -rf "$MEMORY"
    ln -s "$VAULT/memory" "$MEMORY"
    echo "   moved existing memory into the vault"
  else
    echo "   $MEMORY and $VAULT/memory both hold files with the same names; merge them by hand, delete $MEMORY, and re-run" >&2
  fi
else
  ln -s "$VAULT/memory" "$MEMORY"
fi
[ -L "$MEMORY" ] && echo "   $MEMORY -> $VAULT/memory"
chmod +x "$EXT/vault-sync.sh"

# Earlier pi-jev-wiki setup: its config, key file, semantic index, extension link, and sync timer.
rm -rf "$AGENT_DIR/jev-wiki" "$AGENT_DIR/jev-wiki.json" "$AGENT_DIR/jev-wiki.json.bak" "$AGENT_DIR/jev-wiki.env"
[ -L "$AGENT_DIR/extensions/jev-wiki-vault" ] && rm -f "$AGENT_DIR/extensions/jev-wiki-vault"

case "$(uname -s)" in
  Darwin)
    old_plist="$HOME/Library/LaunchAgents/com.goulinkh.pi-wiki-vault-sync.plist"
    if [ -e "$old_plist" ]; then
      launchctl bootout "gui/$(id -u)/com.goulinkh.pi-wiki-vault-sync" >/dev/null 2>&1 || true
      rm -f "$old_plist"
    fi
    plist="$HOME/Library/LaunchAgents/$LABEL.plist"
    mkdir -p "$(dirname "$plist")"
    content="$(cat <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>/bin/bash</string><string>$SYNC</string><string>sync</string></array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key><string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin</string>
    <key>PI_WIKI_VAULT</key><string>$VAULT</string>
  </dict>
  <key>StartInterval</key><integer>900</integer>
  <key>RunAtLoad</key><true/>
  <key>ProcessType</key><string>Background</string>
  <key>LowPriorityIO</key><true/>
  <key>StandardOutPath</key><string>/dev/null</string>
  <key>StandardErrorPath</key><string>/dev/null</string>
</dict>
</plist>
EOF
)"
    if [ "$(cat "$plist" 2>/dev/null)" != "$content" ] || ! launchctl print "gui/$(id -u)/$LABEL" >/dev/null 2>&1; then
      printf '%s\n' "$content" >"$plist"
      launchctl bootout "gui/$(id -u)/$LABEL" >/dev/null 2>&1 || true
      if launchctl bootstrap "gui/$(id -u)" "$plist" 2>/dev/null; then
        echo "   launchd: $LABEL syncs every 15 minutes"
      else
        echo "   launchd: could not load $plist (log in to a GUI session and re-run)" >&2
      fi
    fi
    ;;
  Linux)
    if systemctl --user show-environment >/dev/null 2>&1; then
      units="$HOME/.config/systemd/user"
      if [ -e "$units/pi-wiki-vault-sync.timer" ]; then
        systemctl --user disable --now pi-wiki-vault-sync.timer >/dev/null 2>&1 || true
        rm -f "$units/pi-wiki-vault-sync.timer" "$units/pi-wiki-vault-sync.service"
      fi
      mkdir -p "$units"
      cat >"$units/$UNIT.service" <<EOF
[Unit]
Description=Sync the Pi memory vault (pi-memory)
After=network-online.target

[Service]
Type=oneshot
Environment=PI_WIKI_VAULT=$VAULT
ExecStart=/bin/bash $SYNC sync
EOF
      cat >"$units/$UNIT.timer" <<EOF
[Unit]
Description=Sync the Pi memory vault every 15 minutes

[Timer]
OnCalendar=*:0/15
RandomizedDelaySec=60
Persistent=true

[Install]
WantedBy=timers.target
EOF
      systemctl --user daemon-reload
      systemctl --user enable --now "$UNIT.timer" >/dev/null 2>&1 \
        && echo "   systemd: $UNIT.timer syncs every 15 minutes" \
        || echo "   systemd: could not enable $UNIT.timer" >&2
    else
      echo "   no systemd user session — Pi still syncs on session start, after work, and at exit" >&2
    fi
    ;;
esac

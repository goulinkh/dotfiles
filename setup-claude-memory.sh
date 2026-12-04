#!/usr/bin/env bash
# Set up the Claude memory vault on this machine:
#   1. clone the private vault (goulinkh/claude-memory-vault) to ~/claude-memory-vault,
#      seeding it if empty
#   2. link every ~/.claude/projects/*/memory folder into it (vault-sync.sh link)
#   3. install a 15-minute background sync: launchd on macOS, a systemd user timer on Ubuntu
#   4. sync once
# Claude Code hooks (.claude/settings.json) and the OpenCode memory-sync plugin also sync
# when sessions start and end. See .claude/memory-vault/vault-sync.sh for how it works.
# Safe to re-run; install.sh and sync.sh call it.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$DIR/.claude/memory-vault"
VAULT="${CLAUDE_MEMORY_VAULT:-$HOME/claude-memory-vault}"
REMOTE="${CLAUDE_MEMORY_VAULT_REMOTE:-git@github.com:goulinkh/claude-memory-vault.git}"
# Used when SSH to GitHub fails; git then authenticates through gh (gh auth setup-git).
HTTPS_REMOTE="https://github.com/goulinkh/claude-memory-vault.git"
SYNC="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/memory-vault/vault-sync.sh"
LABEL="com.goulinkh.claude-memory-vault-sync"
UNIT="claude-memory-vault-sync"

echo "==> Claude memory vault"

if [ ! -d "$VAULT/.git" ]; then
  if GIT_SSH_COMMAND="ssh -o BatchMode=yes -o ConnectTimeout=15" git clone -q "$REMOTE" "$VAULT" 2>/dev/null; then
    echo "   cloned $REMOTE -> $VAULT"
  elif [ -z "${CLAUDE_MEMORY_VAULT_REMOTE:-}" ] && GIT_TERMINAL_PROMPT=0 git clone -q "$HTTPS_REMOTE" "$VAULT" 2>/dev/null; then
    echo "   cloned $HTTPS_REMOTE -> $VAULT (SSH to GitHub failed)"
  else
    echo "   could not clone the vault over SSH or HTTPS — check GitHub access (ssh -T git@github.com, gh auth status), then re-run: ./setup-claude-memory.sh" >&2
    exit 1
  fi
fi

# Seed a fresh vault with its README, ignore rules, and merge rules.
for f in README.md .gitignore .gitattributes; do
  [ -e "$VAULT/$f" ] || { cp "$SRC/vault-template/$f" "$VAULT/$f"; echo "   seeded $f"; }
done
mkdir -p "$VAULT/projects"

# Background commits must not need a signing key or a prompt.
git -C "$VAULT" symbolic-ref -q HEAD >/dev/null || git -C "$VAULT" checkout -q main
git -C "$VAULT" rev-parse -q --verify HEAD >/dev/null || git -C "$VAULT" symbolic-ref HEAD refs/heads/main
git -C "$VAULT" config commit.gpgsign false
git -C "$VAULT" config branch.main.remote origin
git -C "$VAULT" config branch.main.merge refs/heads/main
chmod +x "$SRC/vault-sync.sh"

bash "$SRC/vault-sync.sh" link | sed 's/^/   /'

case "$(uname -s)" in
  Darwin)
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
    <key>CLAUDE_MEMORY_VAULT</key><string>$VAULT</string>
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
      mkdir -p "$units"
      cat >"$units/$UNIT.service" <<EOF
[Unit]
Description=Sync the Claude memory vault
After=network-online.target

[Service]
Type=oneshot
Environment=CLAUDE_MEMORY_VAULT=$VAULT
ExecStart=/bin/bash $SYNC sync
EOF
      cat >"$units/$UNIT.timer" <<EOF
[Unit]
Description=Sync the Claude memory vault every 15 minutes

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
      echo "   no systemd user session — sessions still sync when they start and end" >&2
    fi
    ;;
esac

bash "$SRC/vault-sync.sh" sync | sed 's/^/   /' || true

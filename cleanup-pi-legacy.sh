#!/usr/bin/env bash
# Remove what Pi's dropped add-ons left on this machine. Pi no longer has a
# memory system (pi-jev-wiki, then pi-memory synced through ~/pi-wiki-vault) or
# ghost autocomplete; OpenCode keeps memory through opencode-claude-memory.
# Removes their background sync timers, extension links, installed packages,
# config, caches, qmd (installed only for pi-memory), the ~/pi-wiki-vault clone
# and its ~/pi-wiki-backups. Only a ~/.pi/agent/memory folder that still holds
# files is kept.
#
# Safe to re-run; install.sh and sync.sh call it.
set -euo pipefail

AGENT_DIR="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}"

echo "==> Pi legacy cleanup (memory, ghost autocomplete)"

npm_run() {
  if command -v mise >/dev/null 2>&1; then mise exec node@26 -- npm "$@"; else npm "$@"; fi
}

# Background vault sync, from both memory setups.
case "$(uname -s)" in
  Darwin)
    for label in com.goulinkh.pi-memory-vault-sync com.goulinkh.pi-wiki-vault-sync; do
      plist="$HOME/Library/LaunchAgents/$label.plist"
      [ -e "$plist" ] || continue
      launchctl bootout "gui/$(id -u)/$label" >/dev/null 2>&1 || true
      rm -f "$plist"
      echo "   removed launchd job $label"
    done
    ;;
  Linux)
    units="$HOME/.config/systemd/user"
    for unit in pi-memory-vault-sync pi-wiki-vault-sync; do
      [ -e "$units/$unit.timer" ] || [ -e "$units/$unit.service" ] || continue
      systemctl --user disable --now "$unit.timer" >/dev/null 2>&1 || true
      rm -f "$units/$unit.timer" "$units/$unit.service"
      systemctl --user daemon-reload >/dev/null 2>&1 || true
      echo "   removed systemd timer $unit"
    done
    ;;
esac

# Extension links into the dotfiles, which no longer exist.
for ext in memory-vault jev-wiki-vault; do
  if [ -L "$AGENT_DIR/extensions/$ext" ]; then
    rm -f "$AGENT_DIR/extensions/$ext"
    echo "   removed extension link $ext"
  fi
done

# Packages that are no longer in settings.json; pi update doesn't uninstall them.
installed=()
for pkg in pi-memory pi-jev-wiki pi-ghost-autocomplete; do
  [ -e "$AGENT_DIR/npm/node_modules/$pkg" ] && installed+=("$pkg")
done
if [ "${#installed[@]}" -gt 0 ]; then
  if npm_run uninstall --prefix "$AGENT_DIR/npm" "${installed[@]}" >/dev/null 2>&1; then
    echo "   uninstalled ${installed[*]}"
  else
    echo "   could not uninstall ${installed[*]} from $AGENT_DIR/npm" >&2
  fi
fi

# pi-memory's folder: a link into the vault, or a folder with no files left.
memory="$AGENT_DIR/memory"
if [ -L "$memory" ]; then
  rm -f "$memory"
  echo "   removed $memory link"
elif [ -d "$memory" ]; then
  if [ -z "$(find "$memory" -type f -print -quit)" ]; then
    rm -rf "$memory"
    echo "   removed empty $memory"
  else
    echo "   kept $memory: it still holds memory files; delete it when you no longer need them"
  fi
fi

# pi-jev-wiki config, key file and semantic index; ghost autocomplete profiles and logs.
for path in "$AGENT_DIR/jev-wiki" "$AGENT_DIR/jev-wiki.json" "$AGENT_DIR/jev-wiki.json.bak" \
  "$AGENT_DIR/jev-wiki.env" "$HOME/.pi/ghost-autocomplete"; do
  if [ -e "$path" ]; then
    rm -rf "$path"
    echo "   removed $path"
  fi
done

# qmd, pi-memory's search index.
if npm_run ls --global --depth=0 @tobilu/qmd >/dev/null 2>&1; then
  npm_run uninstall -g @tobilu/qmd >/dev/null 2>&1 && echo "   uninstalled qmd" \
    || echo "   could not uninstall qmd (@tobilu/qmd)" >&2
fi
if [ -d "${XDG_CACHE_HOME:-$HOME/.cache}/qmd" ]; then
  rm -rf "${XDG_CACHE_HOME:-$HOME/.cache}/qmd"
  echo "   removed the qmd index"
fi

# The pi-memory vault clone and the backups taken when it was reset. The vault's GitHub
# repository is gone too; Claude's memory vault (setup-claude-memory.sh) replaces it.
for path in "${PI_WIKI_VAULT:-$HOME/pi-wiki-vault}" "$HOME/pi-wiki-backups"; do
  if [ -e "$path" ]; then
    rm -rf "$path"
    echo "   removed $path"
  fi
done
exit 0

#!/usr/bin/env bash
# Remove what Pi's dropped add-ons left on this machine:
#   - memory (pi-jev-wiki, then pi-memory synced through ~/pi-wiki-vault): background
#     sync timers, extension links, config, caches, qmd (installed only for pi-memory),
#     the ~/pi-wiki-vault clone and its ~/pi-wiki-backups. Only a ~/.pi/agent/memory
#     folder that still holds files is kept. OpenCode keeps memory through
#     opencode-claude-memory.
#   - ghost autocomplete, web search, subagents, the GPT Auto router (pi-jev-router)
#     and Antigravity login: installed packages, and the run state pi-subagents kept.
#   - links into this repository whose files were removed from it.
#
# Safe to re-run; install.sh and sync.sh call it.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AGENT_DIR="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}"

echo "==> Pi legacy cleanup (dropped add-ons)"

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
for pkg in pi-memory pi-jev-wiki pi-ghost-autocomplete pi-web-search pi-subagents pi-token-speed \
  pi-auto-title @pi-plugins/fast-mode @cortexkit/pi-antigravity-auth; do
  [ -e "$AGENT_DIR/npm/node_modules/$pkg" ] && installed+=("$pkg")
done
if [ "${#installed[@]}" -gt 0 ]; then
  if npm_run uninstall --prefix "$AGENT_DIR/npm" "${installed[@]}" >/dev/null 2>&1; then
    echo "   uninstalled ${installed[*]}"
  else
    echo "   could not uninstall ${installed[*]} from $AGENT_DIR/npm" >&2
  fi
fi

# Git packages that are no longer in settings.json.
for repo in goulinkh/pi-jev-router; do
  if [ -d "$AGENT_DIR/git/github.com/$repo" ]; then
    rm -rf "$AGENT_DIR/git/github.com/$repo"
    echo "   removed git package $repo"
  fi
done

# Links whose dotfiles were removed from the repository.
for dir in "$AGENT_DIR" "$AGENT_DIR/extensions" "$AGENT_DIR/prompts" "$HOME/.omp/agent" \
  "$HOME/.omp/agent/extensions" "$HOME/.omp/agent/rules" "${XDG_CONFIG_HOME:-$HOME/.config}/opencode" \
  "${XDG_CONFIG_HOME:-$HOME/.config}/opencode/plugins" "${XDG_CONFIG_HOME:-$HOME/.config}/opencode/skills"; do
  [ -d "$dir" ] || continue
  for link in "$dir"/* "$dir"/.[!.]*; do
    [ -L "$link" ] && [ ! -e "$link" ] || continue
    case "$(readlink "$link")" in
      "$DIR"/*)
        rm -f "$link"
        echo "   removed broken link $link"
        ;;
    esac
  done
done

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

# pi-jev-wiki config, key file and semantic index; ghost autocomplete profiles and
# logs (also written into this repository when pi ran here); pi-subagents' run state.
for path in "$AGENT_DIR/jev-wiki" "$AGENT_DIR/jev-wiki.json" "$AGENT_DIR/jev-wiki.json.bak" \
  "$AGENT_DIR/jev-wiki.env" "$HOME/.pi/ghost-autocomplete" "$DIR/.pi/ghost-autocomplete" \
  "$AGENT_DIR/pi-subagents"; do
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

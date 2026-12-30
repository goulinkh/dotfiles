#!/usr/bin/env bash
# Update dotfiles and installed tooling:
#   1. pull the repo
#   2. re-link any new files (via install.sh, no shell exec)
#   3. update packages, CLIs, zsh4humans, and plugins
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

FORCE=0
for arg in "$@"; do
  case "$arg" in
    -f|--force) FORCE=1 ;;
    *) echo "unknown option: $arg" >&2; exit 1 ;;
  esac
done

# Guard: repo .zsh.local is a template only. Abort if a credential-named var
# (TOKEN/SECRET/KEY/PASS/CREDENTIAL/AUTH) carries a real literal value, so no
# secret gets pulled into / pushed from version control. Non-secret config
# (usernames, hosts, URLs, model slugs) may keep literal values.
# A value is "real" if, stripped of quotes, it is non-empty, not a $VAR ref,
# and not a secret-store lookup ($(_secret name) or $(security find-generic-password ...)).
leaked="$(awk '
  /^export [A-Z_]+=/ {
    eq = index($0, "=")
    key = substr($0, 8, eq - 8)
    if (key !~ /(TOKEN|SECRET|KEY|PASS|CREDENTIAL|AUTH)/) next
    v = substr($0, eq + 1)
    sub(/[[:space:]]*#.*$/, "", v)
    gsub(/^["'\'']|["'\'']$/, "", v)
    if (v != "" && v !~ /^\$\{?[A-Za-z_]/ && v !~ /^\$\((_secret|security find-generic-password) /) print NR": "$0
  }' "$DIR/.zsh.local" 2>/dev/null)"
if [ -n "$leaked" ]; then
  echo "ERROR: repo .zsh.local has non-empty values — secrets belong in ~/.zsh.local, not the repo:" >&2
  echo "$leaked" | sed 's/^/   /' >&2
  exit 1
fi

echo "==> Pulling repo"
if [ "$FORCE" -eq 1 ]; then
  branch="$(git -C "$DIR" rev-parse --abbrev-ref HEAD)"
  git -C "$DIR" fetch origin
  echo "   force: discarding local changes"
  git -C "$DIR" reset --hard "origin/$branch"
else
  git -C "$DIR" pull --ff-only
fi

echo "==> Re-linking dotfiles"
source "$DIR/files.sh"
for f in "${FILES[@]}"; do
  src="$DIR/$f"
  dst="$HOME/$f"
  [ -e "$src" ] || continue
  if [ -e "$dst" ] && [ ! -L "$dst" ]; then
    mv "$dst" "$dst.bak"
    echo "   backup: $dst -> $dst.bak"
  fi
  mkdir -p "$(dirname "$dst")"
  ln -sfn "$src" "$dst"
done
echo "   done"

# Surface new secret keys added to the example since last sync.
if [ -e "$HOME/.zsh.local" ]; then
  missing="$(grep -oE '^export [A-Z_]+' "$DIR/.zsh.local" 2>/dev/null \
    | awk '{print $2}' \
    | while read -r k; do grep -q "^export $k" "$HOME/.zsh.local" || echo "$k"; done)"
  if [ -n "$missing" ]; then
    echo "==> New keys in repo .zsh.local missing from ~/.zsh.local:"
    echo "$missing" | sed 's/^/   /'
  fi
fi

# Update package managers and the CLI tools installed by dotpkg. Keep syncing if
# an individual updater is unavailable or temporarily fails.
bash "$DIR/packages/update.sh" || echo "   package updates failed — re-run: ./packages/update.sh" >&2

# Register the local SSH signing key with GitHub when gh is authenticated.
bash "$DIR/setup-git-signing.sh" || echo "   git signing setup failed — re-run: ./setup-git-signing.sh" >&2

# Re-link VS Code settings/keybindings (OS-specific user config dir).
bash "$DIR/setup-vscode.sh" || echo "   vscode linking failed — re-run: ./setup-vscode.sh" >&2

# Ghostty, iTerm2, Rex, and GNOME Terminal fonts.
bash "$DIR/setup-terminals.sh" || echo "   terminal font setup failed — re-run: ./setup-terminals.sh" >&2

# Omarchy: load personal Hyprland keybindings through a loader (not a symlink).
bash "$DIR/setup-hypr.sh" || echo "   hyprland bindings setup failed — re-run: ./setup-hypr.sh" >&2

# Open files clicked in Rex panes in Zed.
bash "$DIR/setup-rex-links.sh" || echo "   rex link setup failed — re-run: ./setup-rex-links.sh" >&2

# Remove what Pi's dropped add-ons left on this machine.
bash "$DIR/cleanup-pi-legacy.sh" || echo "   pi legacy cleanup failed — re-run: ./cleanup-pi-legacy.sh" >&2

# Write the model lineup in agent-models.txt into the pi, omp and OpenCode configs.
bash "$DIR/setup-agent-models.sh" || echo "   agent model setup failed — re-run: ./setup-agent-models.sh" >&2

# Claude memory vault: clone, memory folder links, background sync timer.
bash "$DIR/setup-claude-memory.sh" || echo "   claude memory vault setup failed — re-run: ./setup-claude-memory.sh" >&2

# pi, omp and OpenCode go through the magpie gateway on thinklab; run it there, check the key elsewhere.
bash "$DIR/setup-magpie.sh" || echo "   magpie setup failed — re-run: ./setup-magpie.sh" >&2

# OpenCode: TUI settings, Rex theme, and credentials copied from Pi.
bash "$DIR/setup-opencode.sh" || echo "   opencode setup failed — re-run: ./setup-opencode.sh" >&2


echo "==> Updating zsh4humans + plugins"
if command -v zsh >/dev/null 2>&1; then
  zsh -ic 'z4h update' || echo "   z4h update needs an interactive shell; run 'z4h update' manually"
fi

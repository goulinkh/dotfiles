#!/usr/bin/env bash
# Update package managers and CLI tools installed by packages/<os>.sh.
# Best effort: try every updater, then report a failure to the caller.
set -u

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
failures=0

run_update() {
  local label="$1"
  shift

  echo "==> $label"
  if ! "$@"; then
    echo "   failed: $*" >&2
    failures=$((failures + 1))
  fi
}

case "$(uname -s)" in
  Darwin)
    if command -v brew >/dev/null 2>&1; then
      run_update "Updating Homebrew metadata" brew update
      run_update "Upgrading Homebrew packages" brew upgrade
    fi
    ;;
  Linux)
    if command -v apt-get >/dev/null 2>&1; then
      run_update "Updating apt metadata" sudo apt-get update -qq
      run_update "Upgrading apt packages" sudo apt-get upgrade -y
    elif command -v omarchy-update >/dev/null 2>&1; then
      # omarchy-update also snapshots the system and runs Omarchy's migrations,
      # which a bare pacman -Syu would skip.
      echo "==> System packages: run omarchy-update (it upgrades pacman and AUR packages)"
    elif command -v pacman >/dev/null 2>&1; then
      run_update "Upgrading pacman packages" sudo pacman -Syu --noconfirm
    fi
    ;;
esac

migrate_mise_ubi_tools() {
  local repo status=0
  for repo in ajeetdsouza/zoxide lsd-rs/lsd; do
    mise config get -g "tools.\"ubi:$repo\"" >/dev/null 2>&1 || continue
    if mise use -g "github:$repo@latest"; then
      mise unuse -g --no-prune "ubi:$repo" || status=1
    else
      status=1
    fi
  done
  return "$status"
}

# mise.run installs into ~/.local/bin, which may not be on PATH in a fresh shell.
export PATH="$HOME/.local/bin:$PATH"
if command -v mise >/dev/null 2>&1; then
  # Only the mise.run copy updates itself; pacman updates Arch's /usr/bin/mise.
  if [ "$(uname -s)" = "Linux" ] && [ "$(command -v mise)" = "$HOME/.local/bin/mise" ]; then
    run_update "Updating mise" mise self-update --yes
  fi
  if mise config get -g 'tools."ubi:ajeetdsouza/zoxide"' >/dev/null 2>&1 ||
     mise config get -g 'tools."ubi:lsd-rs/lsd"' >/dev/null 2>&1; then
    run_update "Migrating mise tools off removed ubi backend" migrate_mise_ubi_tools
  fi
  run_update "Upgrading mise tools" mise upgrade --yes
  run_update "Updating global Node CLIs" mise exec node@26 -- npm install --global pnpm@latest @github/copilot@latest @goulin/launchpad-cli@latest
  run_update "Refreshing mise shims" mise reshim
fi

export BUN_INSTALL="${BUN_INSTALL:-$HOME/.bun}"
export PATH="$BUN_INSTALL/bin:$PATH"
if command -v bun >/dev/null 2>&1; then
  run_update "Updating Bun" bun upgrade
fi

if command -v pi >/dev/null 2>&1; then
  # Omarchy installs Pi as a pacman package, which omarchy-update upgrades.
  if command -v pacman >/dev/null 2>&1 && pacman -Qqo "$(command -v pi)" >/dev/null 2>&1; then
    echo "==> Pi: updated by pacman ($(pacman -Qqo "$(command -v pi)"))"
  else
    run_update "Updating Pi" pi update self
  fi
  run_update "Updating Pi extensions" pi update --extensions
fi

if command -v omp >/dev/null 2>&1; then
  run_update "Updating oh-my-pi" omp update
  # Reconcile the declared specs instead of upgrading past third-party pins.
  run_update "Updating oh-my-pi plugins" bash "$DIR/../setup-omp-plugins.sh"
fi

# Rex server on Linux, where it's installed (the Rex app updates it on macOS).
if ! bash "$DIR/rex.sh" --update; then
  echo "   failed: packages/rex.sh --update" >&2
  failures=$((failures + 1))
fi

# gcloud: installed where missing (Homebrew on macOS, mise on Linux).
if ! bash "$DIR/gcloud.sh"; then
  echo "   failed: packages/gcloud.sh" >&2
  failures=$((failures + 1))
fi

# OpenCode: installed where missing, otherwise updated.
if ! bash "$DIR/opencode.sh"; then
  echo "   failed: packages/opencode.sh" >&2
  failures=$((failures + 1))
fi

# Claude Code: installed where missing, otherwise updated.
if ! bash "$DIR/claude-code.sh"; then
  echo "   failed: packages/claude-code.sh" >&2
  failures=$((failures + 1))
fi

# Blood and its agent skill: installed where missing, otherwise updated.
if ! bash "$DIR/blood.sh"; then
  echo "   failed: packages/blood.sh" >&2
  failures=$((failures + 1))
fi

# terminal-browser and its agent skill symlinks.
if ! bash "$DIR/terminal-browser.sh"; then
  echo "   failed: packages/terminal-browser.sh" >&2
  failures=$((failures + 1))
fi

# Maple Mono NF, where it's missing.
if ! bash "$DIR/maple-mono.sh"; then
  echo "   failed: packages/maple-mono.sh" >&2
  failures=$((failures + 1))
fi

if [ "$failures" -ne 0 ]; then
  echo "==> $failures package update(s) failed" >&2
  exit 1
fi

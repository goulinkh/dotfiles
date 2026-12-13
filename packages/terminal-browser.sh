#!/usr/bin/env bash
# terminal-browser: install or update, and link agent skills non-interactively
# (no manual `terminal-browser setup` needed).
#
#   macOS  Homebrew cask (`brew install --cask terminal-browser`)
#   Linux  Electron libraries via apt or pacman, then the official installer
set -euo pipefail

export PATH="$HOME/.local/bin:$PATH"

install_apt_runtime() {
  command -v apt-get >/dev/null 2>&1 || return 0

  local arch pkg
  local -a missing=() packages=()
  arch="$(dpkg --print-architecture)"
  # GTK pulls in ATK, AT-SPI, Cairo, and Pango.
  for pkg in libgtk-3-0 libcups2 libasound2 libxdamage1 libgbm1 libnss3 libudev1; do
    if [ "$(dpkg-query -W -f='${db:Status-Status}' "$pkg:$arch" 2>/dev/null)" = installed ] ||
       [ "$(dpkg-query -W -f='${db:Status-Status}' "${pkg}t64:$arch" 2>/dev/null)" = installed ]; then
      continue
    fi
    missing+=("$pkg")
  done
  [ "${#missing[@]}" -gt 0 ] || return 0

  echo "==> Installing terminal-browser runtime libraries (sudo)"
  sudo apt-get update -qq
  for pkg in "${missing[@]}"; do
    # Newer Debian/Ubuntu releases renamed some packages; libasound2 may be virtual.
    if LC_ALL=C apt-cache policy "${pkg}t64" | grep -E '^[[:space:]]*Candidate: [0-9]' >/dev/null; then
      pkg="${pkg}t64"
    fi
    packages+=("$pkg")
  done
  sudo apt-get install -y --no-install-recommends "${packages[@]}"
}

install_pacman_runtime() {
  command -v pacman >/dev/null 2>&1 || return 0

  # GTK pulls in ATK, AT-SPI, Cairo, and Pango; mesa provides libgbm and
  # systemd-libs libudev.
  local -a packages=(gtk3 libcups alsa-lib libxdamage mesa nss systemd-libs)
  # pacman -T prints the ones that aren't installed.
  pacman -T "${packages[@]}" >/dev/null && return 0

  echo "==> Installing terminal-browser runtime libraries (sudo)"
  sudo pacman -S --needed --noconfirm "${packages[@]}"
}

os="$(uname -s)"
case "$os" in
  Darwin)
    if ! command -v brew >/dev/null 2>&1; then
      echo "==> terminal-browser: Homebrew missing, skipping" >&2
      exit 1
    fi
    if brew list --cask terminal-browser >/dev/null 2>&1; then
      echo "==> terminal-browser already installed (Homebrew cask)"
    elif command -v terminal-browser >/dev/null 2>&1; then
      echo "==> Updating terminal-browser"
      TERMINAL_BROWSER_SKIP_SETUP=1 terminal-browser upgrade </dev/null
    else
      echo "==> Installing terminal-browser (Homebrew cask)"
      brew install --cask terminal-browser
    fi
    ;;
  Linux)
    install_apt_runtime
    install_pacman_runtime
    if command -v terminal-browser >/dev/null 2>&1; then
      echo "==> Updating terminal-browser"
      TERMINAL_BROWSER_SKIP_SETUP=1 terminal-browser upgrade </dev/null
    else
      echo "==> Installing terminal-browser"
      TERMINAL_BROWSER_SKIP_SETUP=1 curl -fsSL https://terminal-browser.sh/install | bash
    fi
    ;;
  *)
    echo "==> terminal-browser: unsupported OS $os" >&2
    exit 0
    ;;
esac

if ! command -v terminal-browser >/dev/null 2>&1; then
  echo "==> terminal-browser binary not found on PATH after install" >&2
  exit 1
fi

# Link agent skills (~/.agents/skills/terminal-browser, Claude, Codex, etc.)
# and editor terminal-image settings without an interactive /dev/tty prompt.
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/terminal-browser"
mkdir -p "$state_dir"
if [ ! -f "$state_dir/skills-choice" ]; then
  printf 'yes\n' >"$state_dir/skills-choice"
fi

echo "==> Linking terminal-browser agent skills"
if [ "$os" = "Linux" ] && command -v setsid >/dev/null 2>&1; then
  # Detach /dev/tty so `setup` accepts defaults non-interactively and also
  # installs the AppArmor userns profile when Ubuntu requires it.
  setsid -w terminal-browser setup </dev/null >/dev/null || terminal-browser config path >/dev/null
else
  # Any non-help, non-setup subcommand triggers ensureSetup() silently.
  terminal-browser config path >/dev/null
fi

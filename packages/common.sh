#!/usr/bin/env bash
# Shared global tool setup via mise (macOS + Ubuntu). Idempotent.
# Requires mise on PATH (installed by packages/macos.sh or ubuntu.sh).
set -euo pipefail

# mise installed via mise.run lands in ~/.local/bin, maybe not yet on PATH.
command -v mise >/dev/null 2>&1 || export PATH="$HOME/.local/bin:$PATH"
if ! command -v mise >/dev/null 2>&1; then
  echo "==> mise missing — run packages/<os>.sh first" >&2
  exit 1
fi

echo "==> mise global tools"
mise use -g node@26
mise use -g python@3.14
mise use -g go@latest
mise use -g kubectl@latest
mise use -g terraform@latest
mise use -g vault@latest
mise use -g github:ajeetdsouza/zoxide@latest
mise use -g github:lsd-rs/lsd@latest
# Clean up legacy ubi backend entries left in global config before the backend was removed.
for repo in ajeetdsouza/zoxide lsd-rs/lsd; do
  if mise config get -g "tools.\"ubi:$repo\"" >/dev/null 2>&1; then
    mise unuse -g --no-prune "ubi:$repo"
  fi
done

mise exec node@26 -- npm install -g pnpm

# GitHub Copilot CLI (npm global; binary downloaded on postinstall).
if ! command -v copilot >/dev/null 2>&1; then
  echo "==> installing GitHub Copilot CLI (@github/copilot)"
  mise exec node@26 -- npm install -g @github/copilot
else
  echo "==> GitHub Copilot CLI already installed"
fi

# Launchpad CLI (lp, lpcli). Check the npm package rather than `lp`, which is
# also the CUPS print command; the package bundles the native binaries.
if ! mise exec node@26 -- npm ls --global --depth=0 @goulin/launchpad-cli >/dev/null 2>&1; then
  echo "==> installing Launchpad CLI (@goulin/launchpad-cli)"
  mise exec node@26 -- npm install -g @goulin/launchpad-cli
else
  echo "==> Launchpad CLI already installed"
fi

# qmd: local markdown search used by the pi-memory extension's memory_search.
if ! mise exec node@26 -- npm ls --global --depth=0 @tobilu/qmd >/dev/null 2>&1; then
  echo "==> installing qmd (@tobilu/qmd)"
  mise exec node@26 -- npm install -g @tobilu/qmd
else
  echo "==> qmd already installed"
fi

# Install Pi, then reconcile the packages declared in its linked settings.
if ! command -v pi >/dev/null 2>&1; then
  echo "==> installing Pi"
  mise exec node@26 -- npm install -g --ignore-scripts @earendil-works/pi-coding-agent
else
  echo "==> Pi already installed"
fi

echo "==> Installing Pi extensions"
mise exec node@26 -- pi update --extensions

# Install Bun (required by omp) and oh-my-pi (omp) CLI
if ! command -v bun >/dev/null 2>&1; then
  echo "==> installing bun"
  curl -fsSL https://bun.sh/install | bash
  export BUN_INSTALL="$HOME/.bun"
  export PATH="$BUN_INSTALL/bin:$PATH"
else
  echo "==> bun already installed"
fi

if ! command -v omp >/dev/null 2>&1; then
  echo "==> installing oh-my-pi (omp)"
  curl -fsSL https://omp.sh/install | sh
else
  echo "==> oh-my-pi (omp) already installed"
fi
mise reshim

JUJU_VERSION="3.6.8"
JUJU_SERIES="${JUJU_VERSION%.*}"
if [ "$(juju version 2>/dev/null | cut -d- -f1)" = "$JUJU_VERSION" ]; then
  echo "==> juju $JUJU_VERSION already installed"
else
  echo "==> juju $JUJU_VERSION via Launchpad"
  case "$(uname -s)" in
    Darwin) JUJU_OS="darwin" ;;
    Linux)  JUJU_OS="linux" ;;
    *) echo "==> unsupported OS for juju" >&2; JUJU_OS="" ;;
  esac
  case "$(uname -m)" in
    arm64|aarch64) JUJU_ARCH="arm64" ;;
    x86_64|amd64)  JUJU_ARCH="amd64" ;;
    *) echo "==> unsupported arch for juju" >&2; JUJU_ARCH="" ;;
  esac
  if [ -n "$JUJU_OS" ] && [ -n "$JUJU_ARCH" ]; then
    JUJU_TARBALL="juju-${JUJU_VERSION}-${JUJU_OS}-${JUJU_ARCH}.tar.xz"
    JUJU_URL="https://launchpad.net/juju/${JUJU_SERIES}/${JUJU_VERSION}/+download/${JUJU_TARBALL}"
    JUJU_TMP="$(mktemp -d)"
    curl -fsSL "$JUJU_URL" -o "$JUJU_TMP/$JUJU_TARBALL"
    tar -xJf "$JUJU_TMP/$JUJU_TARBALL" -C "$JUJU_TMP"
    mkdir -p "$HOME/.local/bin"
    install -m 0755 "$JUJU_TMP/juju" "$HOME/.local/bin/juju"
    rm -rf "$JUJU_TMP"
  fi
fi


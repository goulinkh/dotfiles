#!/usr/bin/env bash
# Blood (https://github.com/anomalyco/blood): install it if it's missing,
# otherwise update it, then link its agent skill. install.sh and dotsync
# (through packages/update.sh) both run this.
#
# Blood lives in ~/.blood, with ~/.blood/bin put on PATH by .zshrc. Each release
# ships the skill for its own version of the language, so the links go through
# ~/.blood/default and follow updates.
set -euo pipefail

BIN="$HOME/.blood/bin/blood"
SKILL="$HOME/.blood/default/share/skill"

echo "==> Blood"
if [ -x "$BIN" ]; then
  "$BIN" update
else
  curl -fsSL https://blood-lang.org/install.sh | sh
fi

# macOS gets clang from the Xcode Command Line Tools.
if [ "$(uname -s)" = Linux ] && ! command -v clang >/dev/null 2>&1; then
  echo "   Blood needs Clang 16 or newer to build programs; install clang" >&2
fi

if [ ! -f "$SKILL/SKILL.md" ]; then
  echo "   no agent skill at $SKILL" >&2
  exit 1
fi
# Claude Code reads ~/.claude/skills; the other agents read ~/.agents/skills.
for link in "$HOME/.agents/skills/blood" "$HOME/.claude/skills/blood"; do
  if [ -e "$link" ] && [ ! -L "$link" ]; then
    echo "   $link isn't a link, leaving it" >&2
    continue
  fi
  mkdir -p "${link%/*}"
  ln -sfn "$SKILL" "$link"
done

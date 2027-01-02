# Dotfiles symlinked into $HOME by install.sh and sync.sh.
# Single source of truth — edit here, both scripts pick it up.

# Omarchy (Arch + Hyprland) keeps its scripts and defaults in /usr/share/omarchy
# (~/.local/share/omarchy on older installs).
is_omarchy() { [ -d /usr/share/omarchy ] || [ -d "$HOME/.local/share/omarchy" ]; }

FILES=(
  .zshenv
  .zshrc
  .zlogin
  .p10k.zsh
  .alias.zsh
  .claupilot.zsh
  .mp.zsh
  .vpn.zsh
  .proj.zsh
  .gitconfig
  .screenrc
  .agents/skills/gohuman
  .agents/skills/visual-explain
  .codex/config.toml
  .codex/AGENTS.md
  .codex/hooks.json
  .codex/skills/code-review
  .omp/agent/config.yml
  .omp/agent/models.yaml
  .omp/agent/APPEND_SYSTEM.md
  .omp/agent/rules/boundary-value-validation.md
  .omp/agent/rules/code-no-placeholder-implementations.md
  .omp/agent/rules/go-no-ignored-errors.md
  .omp/agent/rules/jsdoc-tsdoc-contracts.md
  .omp/agent/rules/js-no-dynamic-eval.md
  .omp/agent/rules/js-ts-missing-contract-docs.md
  .omp/agent/rules/js-ts-oversized-functions.md
  .omp/agent/rules/py-no-mutable-default.md
  .omp/agent/rules/py-no-swallowed-exceptions.md
  .omp/agent/rules/sh-avoid-unsafe-recursive-removal.md
  .omp/agent/rules/sql-use-bound-parameters.md
  .omp/agent/rules/ts-avoid-unsafe-assertions.md
  .omp/agent/rules/ts-avoid-weak-types.md
  .omp/agent/extensions/inherit-subagent-model.ts
  .pi/agent/settings.json
  .pi/agent/models.json
  .pi/agent/pi-auto-title.json
  .pi/agent/APPEND_SYSTEM.md
  .pi/agent/prompts/explain.md
  .pi/agent/prompts/visual-explain.md
  .pi/agent/extensions/magpie-only.ts
  .pi/agent/extensions/openrouter-routing.ts
  .pi/agent/extensions/rex-session.ts
  # pi-review and the Claude /review skill read REVIEW_GUIDELINES.md beside
  # the nearest .pi (or .claude) directory, which is ~ for most projects.
  REVIEW_GUIDELINES.md
  .config/vale-general/.vale.ini
  .config/vale-general/styles/Prose/LongSentence.yml
  .config/git/ignore
  .config/pi/compact-status-line
  .config/opencode/opencode.jsonc
  .config/opencode/AGENTS.md
  .config/opencode/plugins/rich-markdown
  .config/opencode/plugins/rex-theme
  .config/opencode/plugins/claude-prompt
  .config/opencode/plugins/memory-sync
  .config/opencode/plugins/usage-status
  .config/opencode/skills/commit-changes
  .config/zed/settings.json
  .config/zed/keymap.json
  .config/zed/AGENTS.md
  .config/zed/tasks.json
  .config/htop/htoprc
  .config/rex/zed-links.lua
  .copilot/settings.json
  .claude/settings.json
  .claude/skills/gohuman
  .claude/skills/visual-explain
  .claude/skills/explain
  .claude/skills/review
  .claude/CLAUDE.md
  .claude/agents/explorer.md
  .claude/hooks
  .claude/memory-vault
)

# On Omarchy, .config/hypr/bindings.lua is loaded by setup-hypr.sh through a
# loader, not linked: a symlink breaks Hyprland whenever the repo is missing.
if ! is_omarchy; then
  # Omarchy writes its own Ghostty config, which pulls in the current theme
  # and the fixes Ghostty needs under Hyprland, so ours is linked elsewhere.
  FILES+=(.config/ghostty/config)
fi

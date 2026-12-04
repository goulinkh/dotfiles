// OpenCode TUI plugin: a prompt that looks like Claude Code's.
//
//   ──────────────────────────────────────────────
//   ❯ what you type
//   ──────────────────────────────────────────────
//     Build · Claude Opus 5.5 · OpenRouter
//
// OpenCode draws its prompt as a panel: a coloured bar on the left, a shaded
// background, and a half-block row under it. Plugins can add to the slots
// around the prompt but not restyle it, so this restyles the prompt's boxes
// when OpenCode builds them (see lib/prompt.ts). Everything else, the
// textarea, the agent and model line and the footer, stays OpenCode's.
//
// It also removes the padding OpenCode keeps around a session (lib/layout.ts),
// so the transcript and the prompt use the full width and height.
//
// Options (cli.json plugin options, or environment variables):
//   symbol  OPENCODE_CLAUDE_PROMPT_SYMBOL  the prompt sign, default "❯"
//   rule    OPENCODE_CLAUDE_PROMPT_RULE    rule colour: "border" (default),
//                                          "muted", "agent" or a #hex colour
//   compact OPENCODE_CLAUDE_PROMPT_COMPACT  false keeps OpenCode's session padding

import { Plugin } from "@opencode/plugin/tui"
import { installLayout } from "./lib/layout.ts"
import { installPrompt } from "./lib/prompt.ts"

export default Plugin.define({
  id: "dotfiles.claude-prompt",
  setup(context) {
    const option = (name: string) => {
      const value = process.env[`OPENCODE_CLAUDE_PROMPT_${name.toUpperCase()}`] ?? context.options[name]
      return typeof value === "string" && value ? value : undefined
    }
    const rule = option("rule") ?? "border"
    const compact = process.env.OPENCODE_CLAUDE_PROMPT_COMPACT ?? context.options.compact
    const cleanups: (() => void)[] = []
    if (compact === undefined || !/^(0|off|false|no)$/i.test(String(compact))) {
      cleanups.push(installLayout(context.renderer.root))
    }
    cleanups.push(installPrompt({
      symbol: option("symbol") ?? "\u276f",
      ruleColor: (agent) => {
        const theme = context.theme
        if (rule === "agent") return agent ?? theme.border.base
        if (rule === "muted") return theme.text.muted
        if (/^#[\da-f]{3,8}$/i.test(rule)) return rule
        return theme.border.base
      },
      symbolColor: () => context.theme.text.base,
    }, context.renderer.root))
    return () => {
      for (const cleanup of cleanups.reverse()) cleanup()
    }
  },
})

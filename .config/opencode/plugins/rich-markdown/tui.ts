// OpenCode TUI plugin: Markdown the way pi-rich-markdown draws it in pi.
//
// - Tables are borderless: whitespace between columns, a rule under the header.
// - Lists use depth bullets, outline numerals, and colored task checkboxes.
// - ```mermaid blocks are images, rendered by pi-rich-markdown's pipeline.
// - Paragraphs made only of `![alt](src)` images show the images.
// - Shortcodes draw Nerd Font and Font Awesome icons, and coloured badges.
//
// Images use the Kitty graphics protocol (or SIXEL); terminals without either
// get Unicode block art. Every feature can be switched off with an option in
// cli.json or an environment variable, see README.md.

import { homedir } from "node:os"
import path from "node:path"
import { Plugin } from "@opencode/plugin/tui"
import type { RGBA } from "@opentui/core"
import type { Protocol } from "./lib/fit.ts"
import { installImages } from "./lib/images.ts"
import { badgeColor, contrastText, installInline, refreshInline, type Lookup, type Tone } from "./lib/inline.ts"
import { installLists } from "./lib/lists.ts"
import { createMermaidRenderer, hasPipeline, type DiagramColors } from "./lib/mermaid.ts"
import { installTables } from "./lib/tables.ts"

const PROTOCOLS = ["auto", "kitty", "sixel", "blocks"] as const

const env = (name: string) => process.env[`OPENCODE_RICH_MARKDOWN_${name}`]

function flag(option: unknown, name: string): boolean {
  const value = env(name)
  if (value !== undefined) return !/^(0|off|false|no)$/i.test(value.trim())
  return option !== false
}

function number(option: unknown, name: string, fallback: number): number {
  const value = Number(env(name) ?? option)
  return Number.isFinite(value) && value > 0 ? value : fallback
}

function protocol(option: unknown): Protocol {
  const value = env("PROTOCOL") ?? option
  if (PROTOCOLS.includes(value as Protocol)) return value as Protocol
  // Rex speaks Kitty graphics but OpenTUI does not detect it.
  return process.env.TERM_PROGRAM === "rex" ? "kitty" : "auto"
}

type Icons = { lookup: Lookup; tone: (name: string) => Tone | undefined }

/**
 * Icon lookup from pi-rich-markdown's Nerd Font module: the official glyph
 * names, checked against the terminal's fonts where it can find them.
 * Undefined when the module is missing or the terminal cannot draw Nerd Font
 * glyphs (OPENCODE_RICH_MARKDOWN_ICONS=1 forces them on).
 */
async function loadIcons(root: string, forced: boolean): Promise<Icons | undefined> {
  const icons = await import(path.join(root, "src/icons/nerd-fonts.mjs"))
  if (!forced && !icons.iconsAvailable()) return undefined
  const style = icons.iconStyleFromEnv()
  let lookup: Lookup
  try {
    lookup = icons.iconLookup({ files: icons.iconFontFiles(), style })
  } catch {
    lookup = icons.iconLookup({ style })
  }
  return { lookup, tone: (name) => icons.iconTone(name) }
}

function hex(color: RGBA | undefined): string | undefined {
  if (!color || color.a === 0) return undefined
  const [r, g, b] = color.toInts()
  return `#${[r, g, b].map((v) => v.toString(16).padStart(2, "0")).join("")}`
}

export default Plugin.define({
  id: "dotfiles.rich-markdown",
  setup(context) {
    const options = context.options
    const imageProtocol = protocol(options.protocol)
    const cleanups: (() => void)[] = []

    if (flag(options.tables, "TABLES")) {
      cleanups.push(installTables({
        gap: number(options.tableGap, "TABLE_GAP", 3),
        rule: flag(options.tableRule, "TABLE_RULE"),
        ruleColor: () => context.theme.border.base,
      }))
    }

    if (flag(options.lists, "LISTS")) {
      cleanups.push(installLists({
        enumerationColor: () => context.theme.markdown.listEnumeration,
        punctuationColor: () => context.theme.text.muted,
        checkedColor: () => context.theme.text.feedback.success.base,
        uncheckedColor: () => context.theme.text.muted,
      }))
    }

    if (flag(options.images, "IMAGES")) {
      cleanups.push(installImages({
        protocol: imageProtocol,
        maxRows: number(options.imageRows, "IMAGE_ROWS", 24),
        directory: () => context.location?.directory ?? process.cwd(),
      }))
    }

    const root = path.resolve(
      env("PI_ROOT")
        ?? (typeof options.piRichMarkdown === "string" ? options.piRichMarkdown : undefined)
        ?? path.join(homedir(), ".pi/agent/git/github.com/goulinkh/pi-rich-markdown"),
    )
    const badges = flag(options.badges, "BADGES")
    const iconsWanted = flag(options.icons, "ICONS")
    let icons: Icons | undefined
    if (iconsWanted) {
      // Shortcodes stay text until the glyph names are loaded, then redraw.
      loadIcons(root, env("ICONS") !== undefined || options.icons === true)
        .then((loaded) => {
          icons = loaded
          if (loaded) refreshInline()
        })
        .catch(() => {})
    }
    const badgeStyle = env("BADGE_STYLE") ?? options.badgeStyle
    if (badges || iconsWanted) cleanups.push(installInline({
      lookup: (name) => icons?.lookup(name),
      tone: (name) => icons?.tone(name),
      badges,
      // The rounded caps are Nerd Font glyphs too.
      badgeStyle: () => (badgeStyle === "block" || badgeStyle === "round" ? badgeStyle : icons ? "round" : "block"),
      color: (name) => {
        const theme = context.theme
        return badgeColor(name, {
          success: theme.text.feedback.success.base,
          error: theme.text.feedback.error.base,
          warning: theme.text.feedback.warning.base,
          info: theme.text.feedback.info.base,
          accent: theme.markdown.link,
          neutral: theme.text.muted,
        })
      },
      textOn: contrastText,
    }))

    if (flag(options.mermaid, "MERMAID") && hasPipeline(root)) {
      let warned = false
      const colors = (): DiagramColors => {
        const theme = context.theme
        const dark = context.themeMode !== "light"
        return {
          panel: hex(theme.background.raised.base) ?? hex(theme.background.base) ?? (dark ? "#2c2f33" : "#f0f0f0"),
          text: hex(theme.markdown.text) ?? hex(theme.text.base) ?? (dark ? "#e6e6e6" : "#1f2328"),
          accent: hex(theme.markdown.link) ?? (dark ? "#61afef" : "#0969da"),
        }
      }
      const mermaid = createMermaidRenderer(context.renderer, {
        root,
        protocol: imageProtocol,
        maxRows: number(options.diagramRows, "DIAGRAM_ROWS", 40),
        colors,
        onError: (error) => {
          if (warned) return
          warned = true
          context.ui.toast.show({ message: `Mermaid diagram kept as code: ${error.message}`, variant: "warning" })
        },
      })
      cleanups.push(context.markdown.registerCodeBlockRenderer("mermaid", mermaid.render), mermaid.dispose)
    }

    return () => {
      for (const cleanup of cleanups.reverse()) cleanup()
    }
  },
})

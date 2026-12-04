// Icons and coloured badges in Markdown prose and table cells.
//
//   :nf-md-check_circle:    a Nerd Font icon, by its cheat-sheet name
//   :fa-github:             Font Awesome, short for :nf-fa-github:
//   :badge[passing]{green}  a coloured badge (the label may hold icons)
//
// OpenTUI's MarkdownRenderable has an inline hook: a function that rewrites
// the styled spans of each paragraph, heading, list item and table cell
// before they are drawn. Table columns are measured after it runs. Code
// spans arrive flagged and are left alone, so `:fa-github:` in backticks
// stays literal. The message text itself never changes.
//
// OpenCode sets that hook itself (session ID links, find-in-session, the
// ASCII fallback), so this composes with it: OpenCode's hook runs first, and
// reading `inlineHook` back gives the hook OpenCode set. The hook filter, the
// strings a block must contain to be hooked, gains the shortcode prefixes.

import { MarkdownRenderable, RGBA, TextAttributes } from "@opentui/core"
import { patchMethod } from "./patch.ts"

export type Lookup = (name: string) => string | undefined
export type Tone = "success" | "error" | "warning"

export interface InlineOptions {
  /** Glyph for an icon name ("fa-github"), or undefined to keep the shortcode. */
  lookup?: Lookup
  /** The status colour an icon is drawn in (a check is "success"). */
  tone?: (name: string) => Tone | undefined
  badges: boolean
  /** "round" draws Powerline half-circle caps; "block" pads with spaces. */
  badgeStyle: () => "round" | "block"
  /** Badge colour by name or #hex. */
  color: (name: string) => RGBA | undefined
  /** Badge text colour on `background`. */
  textOn: (background: RGBA) => RGBA
}

type Span = {
  text: string
  fg?: RGBA
  bg?: RGBA
  attributes?: number
  link?: unknown
  code?: boolean
  math?: string
  target?: unknown
}
type Hook = (spans: Span[], context: unknown) => Span[]

/** Strings that make a block worth hooking. */
const FILTER = [":nf-", ":fa-", ":badge["]

const BADGE = String.raw`:badge\[([^\]\n]{1,80})\](?:\{([^}\n]{0,40})\})?`
const ICON = String.raw`:(?:nf-([a-z]+)-([a-z0-9_-]+)|fa-([a-z0-9_-]+)):`
const PATTERN = new RegExp(`${BADGE}|${ICON}`, "g")
const ICON_ONLY = new RegExp(ICON, "g")

const CAP_LEFT = "\ue0b6"
const CAP_RIGHT = "\ue0b4"

const STATE = Symbol.for("opencode-rich-markdown.inline")
const ADOPTED = Symbol.for("opencode-rich-markdown.inline-adopted")
const USER_HOOK = Symbol.for("opencode-rich-markdown.inline-user-hook")
const USER_FILTER = Symbol.for("opencode-rich-markdown.inline-user-filter")
const COMPOSED = Symbol.for("opencode-rich-markdown.inline-composed")
const LIVE = Symbol.for("opencode-rich-markdown.inline-live")
const ACCESSORS = Symbol.for("opencode-rich-markdown.accessors")

const active = (): Hook | undefined => (globalThis as any)[STATE]
// Every adopted renderable, to redraw when the icon font data arrives.
const live = (): Set<WeakRef<any>> => ((globalThis as any)[LIVE] ??= new Set())

/** "fa-circle-check" → "fa-circle_check": Font Awesome names use hyphens, Nerd Fonts underscores. */
function iconName(set: string | undefined, name: string | undefined, fa: string | undefined): string {
  return set ? `${set}-${name!.replace(/-/g, "_")}` : `fa-${fa!.replace(/-/g, "_")}`
}

/** `{green}`, `{color=green}`, `{.green}`, `{#2da44e}` → the colour name. */
function colorName(attributes: string | undefined): string {
  const match = attributes?.match(/^\s*(?:color\s*=\s*)?\.?["']?(#?[\w-]+)["']?\s*$/i)
  return match?.[1]?.toLowerCase() ?? "neutral"
}

// Span boundaries are kept: OpenTUI splits a span at an escape, so
// \:fa-github: arrives as ":" + "fa-github:" and stays literal.
const plain = (span: Span) => !span.code && span.math === undefined && span.target === undefined

export function createInlineHook(options: InlineOptions): Hook {
  const icon = (set?: string, name?: string, fa?: string) => {
    const full = iconName(set, name, fa)
    return { name: full, glyph: options.lookup?.(full) }
  }

  // Shortcodes inside a badge label are drawn in the badge's colours.
  const iconizeLabel = (label: string) =>
    label.replace(ICON_ONLY, (match, set, name, fa) => icon(set, name, fa).glyph ?? match)

  function badge(span: Span, label: string, attributes: string | undefined): Span[] | undefined {
    const background = options.color(colorName(attributes))
    if (!background) return undefined
    const text = iconizeLabel(label.trim())
    const bold = (span.attributes ?? 0) | TextAttributes.BOLD
    const body: Span = { ...span, fg: options.textOn(background), bg: background, attributes: bold }
    if (options.badgeStyle() === "block") return [{ ...body, text: ` ${text} ` }]
    const cap = (glyph: string): Span => ({ ...span, text: glyph, fg: background, attributes: 0 })
    return [cap(CAP_LEFT), { ...body, text }, cap(CAP_RIGHT)]
  }

  function rewrite(span: Span): Span[] | undefined {
    if (!plain(span) || !span.text.includes(":")) return undefined
    let out: Span[] | undefined
    let at = 0
    for (const match of span.text.matchAll(PATTERN)) {
      const [whole, label, attributes, set, name, fa] = match
      let pieces: Span[] | undefined
      if (label !== undefined) {
        if (options.badges) pieces = badge(span, label, attributes)
      } else {
        const found = icon(set, name, fa)
        if (found.glyph) {
          const tone = options.tone?.(found.name)
          const fg = (tone && options.color(tone)) || span.fg
          pieces = [{ ...span, text: found.glyph, fg }]
        }
      }
      if (!pieces) continue
      out ??= []
      if (match.index > at) out.push({ ...span, text: span.text.slice(at, match.index) })
      out.push(...pieces)
      at = match.index + whole.length
    }
    if (!out) return undefined
    if (at < span.text.length) out.push({ ...span, text: span.text.slice(at) })
    return out
  }

  return (spans) => {
    if (!spans.some((span) => span.text.includes(":"))) return spans
    try {
      let changed = false
      const out = spans.flatMap((span) => {
        const pieces = rewrite(span)
        if (!pieces) return [span]
        changed = true
        return pieces
      })
      return changed ? out : spans
    } catch {
      return spans
    }
  }
}

/**
 * Turns a renderable's hook fields into accessors: reads give OpenCode's hook
 * composed with the active one, writes store OpenCode's. Runs once per
 * renderable, from its constructor; later plugin generations replace the
 * active hook, not the accessors.
 */
function adopt(markdown: any) {
  if (markdown[ADOPTED]) return
  markdown[ADOPTED] = true
  live().add(new WeakRef(markdown))
  markdown[USER_HOOK] = markdown._inlineHook
  markdown[USER_FILTER] = markdown._inlineHookFilter
  Object.defineProperty(markdown, "_inlineHook", {
    configurable: true,
    get(this: any) {
      const user: Hook | undefined = this[USER_HOOK]
      const ours = active()
      if (!ours) return user
      if (!user) return ours
      const cached = this[COMPOSED]
      if (cached?.user === user && cached.ours === ours) return cached.hook
      const hook: Hook = (spans, context) => ours(user(spans, context), context)
      this[COMPOSED] = { user, ours, hook }
      return hook
    },
    set(this: any, value: Hook | undefined) {
      this[USER_HOOK] = value
    },
  })
  Object.defineProperty(markdown, "_inlineHookFilter", {
    configurable: true,
    get(this: any) {
      // OpenCode's filters name what its own hook needs (["ses_"] links
      // session IDs); an empty list switches its hook off.
      const filter: string[] | undefined = this[USER_FILTER]
      if (!active()) return filter
      if (filter === undefined) return this[USER_HOOK] ? undefined : FILTER
      return [...new Set([...filter, ...FILTER])]
    },
    set(this: any, value: string[] | undefined) {
      this[USER_FILTER] = value
    },
  })
}

/** Makes the public `inlineHook` and `inlineHookFilter` getters return what OpenCode set. */
function patchGetter(proto: any, name: string, field: symbol): () => void {
  const originals = (proto[ACCESSORS] ??= {}) as Record<string, PropertyDescriptor>
  const original = originals[name] ?? Object.getOwnPropertyDescriptor(proto, name)
  if (!original?.get) return () => {}
  originals[name] = original
  Object.defineProperty(proto, name, {
    ...original,
    get(this: any) {
      return this[ADOPTED] ? this[field] : original.get!.call(this)
    },
  })
  return () => Object.defineProperty(proto, name, original)
}

/** Redraws the blocks that hold shortcodes, after the icon lookup changed. */
export function refreshInline() {
  for (const ref of live()) {
    const markdown = ref.deref()
    if (!markdown || markdown.isDestroyed) {
      live().delete(ref)
      continue
    }
    markdown.rerunInlineHook?.((source: string) => FILTER.some((prefix) => source.includes(prefix)))
  }
}

export function installInline(options: InlineOptions): () => void {
  const proto = MarkdownRenderable.prototype as any
  const hook = createInlineHook(options)
  ;(globalThis as any)[STATE] = hook
  // engineOptions is first called by the constructor, after it stored the
  // hook options and before the document is parsed.
  const restoreAdopt = patchMethod(proto, "engineOptions", (original) => function (this: any) {
    adopt(this)
    return original.call(this)
  })
  const restoreHook = patchGetter(proto, "inlineHook", USER_HOOK)
  const restoreFilter = patchGetter(proto, "inlineHookFilter", USER_FILTER)
  return () => {
    if ((globalThis as any)[STATE] === hook) (globalThis as any)[STATE] = undefined
    restoreFilter()
    restoreHook()
    restoreAdopt?.()
  }
}

const NAMED: Record<string, string> = {
  red: "#cf222e",
  orange: "#d1701a",
  yellow: "#c69026",
  green: "#2da44e",
  teal: "#1a9c8c",
  cyan: "#1b9fbf",
  blue: "#3b82f6",
  purple: "#8250df",
  violet: "#8250df",
  pink: "#d6409f",
  magenta: "#bf3989",
  gray: "#6e7781",
  grey: "#6e7781",
  black: "#24292f",
  white: "#f6f8fa",
}

/** Theme roles first, so badges follow the theme; then fixed colours and #hex. */
export function badgeColor(
  name: string,
  theme: { success?: RGBA; error?: RGBA; warning?: RGBA; info?: RGBA; accent?: RGBA; neutral?: RGBA },
): RGBA | undefined {
  const role: Record<string, RGBA | undefined> = {
    success: theme.success, ok: theme.success, pass: theme.success, passing: theme.success, done: theme.success,
    error: theme.error, danger: theme.error, fail: theme.error, failed: theme.error, failing: theme.error,
    warning: theme.warning, warn: theme.warning, caution: theme.warning,
    info: theme.info, note: theme.info,
    accent: theme.accent, primary: theme.accent,
    neutral: theme.neutral, muted: theme.neutral, default: theme.neutral,
  }
  if (role[name]) return role[name]
  const hex = NAMED[name] ?? (/^#(?:[0-9a-f]{3}|[0-9a-f]{6})$/i.test(name) ? name : undefined)
  return hex ? RGBA.fromHex(hex) : undefined
}

/** Dark or light text, whichever reads better on `background`. */
export function contrastText(background: RGBA): RGBA {
  const linear = (v: number) => (v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4)
  const luminance = 0.2126 * linear(background.r) + 0.7152 * linear(background.g) + 0.0722 * linear(background.b)
  return RGBA.fromHex(luminance > 0.36 ? "#1b1f24" : "#ffffff")
}

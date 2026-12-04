// An OpenCode theme (the v2 format, https://opencode.ai/theme.json) built
// from Rex's dark and light terminal themes.
//
// OpenCode themes name colours by hue scale: steps 100 to 900, where 200 is
// the colour itself and higher steps fade toward the background. The gray
// scale runs from text (200) to the background (800), and raised surfaces
// (panels, menus) sit between. Every token below refers to a scale, so the
// dark and light modes differ only in their scales. OpenCode requires the
// base to be complete on its own, so it holds every token.
//
// The background stays transparent: OpenCode draws on Rex's own background,
// so it matches even when the guessed Rex theme is wrong.

import type { RexTheme } from "./rex.ts"

type Rgb = [number, number, number]

function rgb(hex: string): Rgb {
  const h = hex.replace("#", "")
  const full = h.length === 3 ? [...h].map((c) => c + c).join("") : h.slice(0, 6)
  return [0, 2, 4].map((i) => parseInt(full.slice(i, i + 2), 16)) as Rgb
}

const hex = ([r, g, b]: Rgb) =>
  `#${[r, g, b].map((v) => Math.round(Math.max(0, Math.min(255, v))).toString(16).padStart(2, "0")).join("")}`

/** `amount` of the way from `a` to `b`. */
function mix(a: string, b: string, amount: number): string {
  const x = rgb(a)
  const y = rgb(b)
  return hex(x.map((v, i) => v + (y[i]! - v) * amount) as Rgb)
}

function saturation(color: string): number {
  const [r, g, b] = rgb(color).map((v) => v / 255) as Rgb
  const max = Math.max(r, g, b)
  const min = Math.min(r, g, b)
  return max === 0 ? 0 : (max - min) / max
}

const STEPS = [100, 200, 300, 400, 500, 600, 700, 800, 900] as const

/** A colour's scale: its bright variant, itself, then fading into the background. */
function scale(color: string, bright: string, background: string): Record<string, string> {
  const fade = [0.15, 0.3, 0.45, 0.6, 0.75, 0.88, 0.95]
  return Object.fromEntries(STEPS.map((step, i) => {
    if (step === 100) return [step, bright]
    if (step === 200) return [step, color]
    return [step, mix(color, background, fade[i - 2]!)]
  }))
}

function mode(theme: RexTheme) {
  const bg = theme.background
  const fg = theme.foreground
  const a = theme.ansi
  const dark = theme.appearance !== "light"
  // Share of the text colour in each gray step: text at 200, background at 800.
  const gray = {
    100: mix(fg, dark ? "#ffffff" : "#000000", 0.4),
    200: fg,
    300: mix(bg, fg, 0.78),
    400: mix(bg, fg, 0.58),
    500: mix(bg, fg, 0.32),
    600: mix(bg, fg, 0.13),
    700: mix(bg, fg, 0.07),
    800: bg,
    900: mix(bg, dark ? "#000000" : "#ffffff", 0.35),
  }
  // Rex uses the cursor colour as its accent.
  const accent = theme.cursor && saturation(theme.cursor) > 0.3 ? theme.cursor : a[4]!
  const hue = (normal: number, bright: number) => scale(a[normal]!, a[bright]!, bg)
  return {
    hue: {
      gray,
      red: hue(1, 9),
      green: hue(2, 10),
      yellow: hue(3, 11),
      blue: hue(4, 12),
      purple: hue(5, 13),
      cyan: hue(6, 14),
      orange: scale(mix(a[1]!, a[3]!, 0.5), mix(a[9]!, a[11]!, 0.5), bg),
      rex: scale(accent, mix(accent, dark ? "#ffffff" : "#000000", 0.25), bg),
      accent: "$hue.rex",
      interactive: "$hue.blue",
      neutral: "$hue.gray",
    },
    ...(theme.selectionBackground && theme.selectionForeground
      ? { text: { selection: theme.selectionForeground }, background: { selection: theme.selectionBackground } }
      : {}),
  }
}

const base = {
  categorical: ["blue", "purple", "green", "orange", "red", "cyan", "yellow"],
  text: {
    base: "$hue.neutral.200",
    muted: "$hue.neutral.400",
    faint: "$hue.neutral.500",
    action: {
      primary: {
        base: "$text.base",
        $disabled: "$hue.neutral.400",
        $focused: "$hue.neutral.800",
        $selected: "$hue.interactive.200",
      },
      secondary: { base: "$text.muted", $hovered: "$text.base" },
      destructive: { base: "$hue.neutral.800", $disabled: "$hue.neutral.400" },
    },
    formfield: {
      base: "$hue.neutral.200",
      $hovered: "$hue.interactive.200",
      $focused: "$hue.interactive.200",
      $pressed: "$hue.interactive.200",
      $disabled: "$hue.neutral.400",
      $selected: "$hue.interactive.200",
    },
    feedback: {
      error: { base: "$hue.red.200" },
      warning: { base: "$hue.yellow.200" },
      success: { base: "$hue.green.200" },
      info: { base: "$hue.cyan.200" },
    },
  },
  background: {
    base: "transparent",
    raised: { base: "$hue.neutral.700", high: "$hue.neutral.600", max: "$hue.neutral.500" },
    action: {
      primary: {
        base: "transparent",
        $hovered: "$hue.neutral.700",
        $focused: "$hue.interactive.200",
        $selected: "transparent",
      },
      secondary: { base: "transparent" },
      destructive: { base: "$hue.red.200" },
    },
    formfield: { base: "$background.base" },
    feedback: {
      error: { base: "$background.base" },
      warning: { base: "$background.base" },
      success: { base: "$background.base" },
      info: { base: "$background.base" },
    },
  },
  border: { base: "$hue.neutral.500" },
  scrollbar: { base: "$hue.neutral.500" },
  diff: {
    text: {
      added: "$hue.green.200",
      removed: "$hue.red.200",
      context: "$hue.neutral.400",
      hunkHeader: "$hue.neutral.400",
    },
    background: { added: "$hue.green.800", removed: "$hue.red.800", context: "$hue.neutral.700" },
    highlight: { added: "$hue.green.100", removed: "$hue.red.100" },
    lineNumber: {
      text: "$hue.neutral.400",
      background: { added: "$hue.green.700", removed: "$hue.red.700" },
    },
  },
  syntax: {
    comment: "$hue.neutral.400",
    keyword: "$hue.purple.200",
    function: "$hue.blue.200",
    variable: "$hue.red.200",
    string: "$hue.green.200",
    number: "$hue.orange.200",
    type: "$hue.yellow.200",
    operator: "$hue.cyan.200",
    punctuation: "$hue.neutral.300",
  },
  markdown: {
    text: "$hue.neutral.200",
    heading: "$hue.accent.200",
    link: "$hue.interactive.200",
    linkText: "$hue.cyan.200",
    code: "$hue.cyan.200",
    blockQuote: "$hue.neutral.400",
    emphasis: "$hue.yellow.200",
    strong: "$hue.neutral.100",
    horizontalRule: "$hue.neutral.500",
    listItem: "$hue.interactive.200",
    listEnumeration: "$hue.cyan.200",
    image: "$hue.interactive.200",
    imageText: "$hue.cyan.200",
    codeBlock: "$hue.neutral.200",
  },
  "@dialog": {
    background: {
      base: "$background.raised.base",
      action: { primary: { $hovered: "$background.raised.high" } },
    },
  },
}

/** The theme document for Rex's dark and light themes. */
export function opencodeTheme(themes: { dark: RexTheme; light: RexTheme }) {
  return {
    $schema: "https://opencode.ai/theme.json",
    // Not read by OpenCode: says where the colours came from.
    rex: { dark: themes.dark.id, light: themes.light.id },
    base,
    dark: mode(themes.dark),
    light: mode(themes.light),
  }
}

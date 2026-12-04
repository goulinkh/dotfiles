// Which terminal themes Rex shows, and their colours.
//
// Rex keeps a dark and a light theme and switches between them with the
// system appearance (colorScheme=auto). Programs can't ask Rex for them: the
// Rex server answers OSC 4 palette queries with its own default palette, not
// the client's theme, and doesn't answer OSC 10/11 at all. So this reads the
// client's settings instead:
//
//   Linux  ~/.config/rex-community/settings.ini (darkThemeId, lightThemeId)
//          and custom themes in ~/.config/rex-community/themes/*.json
//   macOS  `defaults read com.superlogical.rex`, best effort: keys ending in
//          darkThemeId / lightThemeId
//
// Built-in themes come from rex-themes.json, extracted from the Rex client.
// A theme Rex added since is read from the client binary when it's here.
// When OpenCode runs on another machine than the Rex client, nothing is found
// and Rex's default themes (Merino Dark and Merino Light) apply.

import { execFileSync } from "node:child_process"
import { existsSync, readdirSync, readFileSync } from "node:fs"
import { homedir } from "node:os"
import path from "node:path"

export interface RexTheme {
  id: string
  name: string
  appearance: "dark" | "light"
  background: string
  foreground: string
  cursor?: string
  selectionBackground?: string
  selectionForeground?: string
  /** The 16 ANSI colours: 0-7 normal, 8-15 bright. */
  ansi: string[]
}

export interface RexSelection {
  dark: RexTheme
  light: RexTheme
}

const DEFAULTS = { dark: "merino-dark", light: "merino-light" }

const configHome = () => process.env.XDG_CONFIG_HOME || path.join(homedir(), ".config")

/** Files whose changes can change the selection, for a watcher. */
export function watchedPaths(): string[] {
  const dir = path.join(configHome(), "rex-community")
  return [dir, path.join(dir, "themes")].filter((p) => existsSync(p))
}

function isTheme(value: any): value is RexTheme {
  return typeof value?.id === "string"
    && typeof value.background === "string"
    && typeof value.foreground === "string"
    && Array.isArray(value.ansi) && value.ansi.length >= 16
}

function readJson(file: string): unknown {
  try {
    return JSON.parse(readFileSync(file, "utf8"))
  } catch {
    return undefined
  }
}

function builtIns(): Map<string, RexTheme> {
  const list = readJson(new URL("../rex-themes.json", import.meta.url).pathname)
  return new Map((Array.isArray(list) ? list.filter(isTheme) : []).map((t) => [t.id, t]))
}

function customThemes(): Map<string, RexTheme> {
  const dir = path.join(configHome(), "rex-community", "themes")
  const themes = new Map<string, RexTheme>()
  let files: string[] = []
  try {
    files = readdirSync(dir).filter((f) => f.endsWith(".json"))
  } catch {}
  for (const file of files) {
    const theme = readJson(path.join(dir, file))
    if (isTheme(theme)) themes.set(theme.id, theme)
  }
  return themes
}

/** A built-in theme newer than rex-themes.json, read from the client binary. */
function fromBinary(id: string): RexTheme | undefined {
  const candidates = [path.join(homedir(), ".local/bin/rex-community"), "/usr/bin/rex-community"]
  const binary = candidates.find((f) => existsSync(f))
  if (!binary) return undefined
  try {
    const data = readFileSync(binary)
    const at = data.indexOf(`"id": "${id}"`)
    if (at < 0) return undefined
    const start = data.lastIndexOf("{", at)
    const end = data.indexOf("]", at)
    const close = data.indexOf("}", end)
    const theme = JSON.parse(data.subarray(start, close + 1).toString("utf8"))
    return isTheme(theme) ? theme : undefined
  } catch {
    return undefined
  }
}

/** darkThemeId and lightThemeId from the Rex client's settings. */
function selectedIds(): Partial<Record<"dark" | "light", string>> {
  if (process.platform === "darwin") {
    try {
      const out = execFileSync("defaults", ["read", "com.superlogical.rex"], {
        encoding: "utf8", timeout: 1000, stdio: ["ignore", "pipe", "ignore"],
      })
      const read = (key: string) => out.match(new RegExp(`${key}"?\\s*=\\s*"?([\\w-]+)"?;`, "i"))?.[1]
      return { dark: read("darkThemeId"), light: read("lightThemeId") }
    } catch {
      return {}
    }
  }
  try {
    const ini = readFileSync(path.join(configHome(), "rex-community", "settings.ini"), "utf8")
    const read = (key: string) => ini.match(new RegExp(`^${key}=(.+)$`, "m"))?.[1]?.trim() || undefined
    return { dark: read("darkThemeId"), light: read("lightThemeId") }
  } catch {
    return {}
  }
}

/**
 * The themes Rex shows in dark and light mode. `overrides` (theme IDs or
 * paths to theme files) win over Rex's settings.
 */
export function rexThemes(overrides: Partial<Record<"dark" | "light", string>> = {}): RexSelection {
  const ids = selectedIds()
  const custom = customThemes()
  const builtin = builtIns()
  const find = (mode: "dark" | "light"): RexTheme => {
    for (const ref of [overrides[mode], ids[mode], DEFAULTS[mode]]) {
      if (!ref) continue
      if (ref.endsWith(".json")) {
        const theme = readJson(ref.replace(/^~(?=\/)/, homedir()))
        if (isTheme(theme)) return theme
        continue
      }
      const theme = custom.get(ref) ?? builtin.get(ref) ?? fromBinary(ref)
      if (theme) return theme
    }
    return builtin.get(DEFAULTS[mode])!
  }
  return { dark: find("dark"), light: find("light") }
}

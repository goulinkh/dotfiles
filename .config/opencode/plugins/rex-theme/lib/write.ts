// Writes the generated theme to OpenCode's themes directory.

import { mkdirSync, readFileSync, renameSync, writeFileSync } from "node:fs"
import { homedir } from "node:os"
import path from "node:path"
import { opencodeTheme } from "./palette.ts"
import { rexThemes } from "./rex.ts"

export const THEME_NAME = "rex"

export function themesDir(): string {
  const config = process.env.XDG_CONFIG_HOME || path.join(homedir(), ".config")
  return path.join(config, "opencode", "themes")
}

export interface WriteOptions {
  dark?: string
  light?: string
  dir?: string
}

/** Writes themes/rex.json; true when its contents changed. */
export function writeTheme(options: WriteOptions = {}): { file: string; changed: boolean; dark: string; light: string } {
  const themes = rexThemes({ dark: options.dark, light: options.light })
  const dir = options.dir ?? themesDir()
  const file = path.join(dir, `${THEME_NAME}.json`)
  const content = `${JSON.stringify(opencodeTheme(themes), null, 2)}\n`
  let previous: string | undefined
  try {
    previous = readFileSync(file, "utf8")
  } catch {}
  const result = { file, changed: previous !== content, dark: themes.dark.id, light: themes.light.id }
  if (!result.changed) return result
  mkdirSync(dir, { recursive: true })
  const temp = `${file}.${process.pid}.tmp`
  writeFileSync(temp, content)
  renameSync(temp, file)
  return result
}

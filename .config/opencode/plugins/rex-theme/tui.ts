// OpenCode TUI plugin: keeps the "rex" theme in step with Rex's colours.
//
// At startup, and whenever Rex's settings or custom themes change, it
// regenerates ~/.config/opencode/themes/rex.json from the dark and light
// themes Rex shows (see lib/rex.ts), then asks OpenCode to reload its themes.
// Select the theme with `"theme": { "name": "rex" }` in cli.json; OpenCode
// then follows the terminal's dark or light mode, as Rex does.
//
// Options (cli.json plugin options, or environment variables):
//   dark               OPENCODE_REX_THEME_DARK                theme ID or .json file, instead of Rex's
//   light              OPENCODE_REX_THEME_LIGHT               likewise for light mode
//   inheritBackground  OPENCODE_REX_THEME_INHERIT_BACKGROUND  false keeps the active theme's default bg

import { watch, type FSWatcher } from "node:fs"
import { Plugin } from "@opencode/plugin/tui"
import { installInheritBackground } from "./lib/background.ts"
import { watchedPaths } from "./lib/rex.ts"
import { writeTheme } from "./lib/write.ts"

const flag = (option: unknown, name: string): boolean => {
  const value = process.env[`OPENCODE_REX_THEME_${name}`]
  if (value !== undefined) return !/^(0|off|false|no)$/i.test(value.trim())
  return option !== false
}

// OpenCode re-reads its theme files when the TUI process gets SIGUSR2. With
// no handler, SIGUSR2 would end the process, so only send it to a listener.
const reloadThemes = () => {
  if (process.listenerCount("SIGUSR2") > 0) process.kill(process.pid, "SIGUSR2")
}

export default Plugin.define({
  id: "dotfiles.rex-theme",
  setup(context) {
    const pick = (name: "dark" | "light") => {
      const value = process.env[`OPENCODE_REX_THEME_${name.toUpperCase()}`] ?? context.options[name]
      return typeof value === "string" && value ? value : undefined
    }
    const sync = () => {
      try {
        if (writeTheme({ dark: pick("dark"), light: pick("light") }).changed) reloadThemes()
      } catch (error) {
        context.ui.toast.show({ message: `Rex theme not updated: ${(error as Error).message}`, variant: "warning" })
      }
    }
    sync()

    let timer: ReturnType<typeof setTimeout> | undefined
    const later = () => {
      clearTimeout(timer)
      timer = setTimeout(sync, 300)
    }
    const watchers: FSWatcher[] = []
    for (const dir of watchedPaths()) {
      try {
        watchers.push(watch(dir, later))
      } catch {}
    }
    const restoreBg = flag(context.options.inheritBackground, "INHERIT_BACKGROUND")
      ? installInheritBackground(context.renderer, () => context.theme.background.base)
      : undefined
    return () => {
      restoreBg?.()
      clearTimeout(timer)
      for (const watcher of watchers) watcher.close()
    }
  },
})

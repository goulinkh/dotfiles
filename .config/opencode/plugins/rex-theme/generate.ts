// Writes ~/.config/opencode/themes/rex.json from Rex's current themes.
//
//   node generate.ts [--dark <id|file.json>] [--light <id|file.json>] [--dir <themes dir>]
//
// The TUI plugin (tui.ts) does the same at startup and whenever Rex's
// settings change; this is for setup scripts and machines without Rex.

import { parseArgs } from "node:util"
import { writeTheme } from "./lib/write.ts"

const { values } = parseArgs({
  options: {
    dark: { type: "string" },
    light: { type: "string" },
    dir: { type: "string" },
  },
})
const result = writeTheme(values)
console.log(`${result.changed ? "wrote" : "unchanged"} ${result.file} (dark: ${result.dark}, light: ${result.light})`)

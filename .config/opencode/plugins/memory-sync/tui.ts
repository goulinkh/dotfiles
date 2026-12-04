// OpenCode TUI plugin: syncs the Claude memory vault when OpenCode starts and exits.
//
// opencode-claude-memory keeps OpenCode's memory in Claude Code's memory folders, which
// ~/.claude/memory-vault/vault-sync.sh links into a git repository shared by every machine
// (see setup-claude-memory.sh). `kick` links new memory folders, then starts the sync in the
// background, so neither startup nor exit waits for the network. A 15-minute timer and
// Claude Code's session hooks run the same script.

import { spawn } from "node:child_process"
import { existsSync } from "node:fs"
import { homedir } from "node:os"
import { join } from "node:path"
import { Plugin } from "@opencode/plugin/tui"

const script = join(process.env.CLAUDE_CONFIG_DIR || join(homedir(), ".claude"), "memory-vault", "vault-sync.sh")

const kick = () => {
  if (!existsSync(script)) return
  try {
    const child = spawn("bash", [script, "kick"], { detached: true, stdio: "ignore" })
    child.on("error", () => {})
    child.unref()
  } catch {}
}

export default Plugin.define({
  id: "dotfiles.memory-sync",
  setup() {
    kick()
    return kick
  },
})

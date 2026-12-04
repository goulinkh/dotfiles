// Removes the empty space OpenCode 2.4 leaves around a session.
//
//   session-pane
//   └─ row
//      └─ column   two columns of padding left and right, one row below
//         ├─ transcript   (the scrollbox)
//         ├─ status       one row, always kept, for "Jump to latest ↓"
//         │               and "Loading session history…"
//         └─ composer     the prompt
//
// This drops the column's padding, so the transcript and the prompt use the
// full width and reach the bottom row, and lets the status row shrink to
// nothing while it has nothing to show. A session laid out another way is
// left alone.

import { ScrollBoxRenderable, type Renderable } from "@opentui/core"
import { children, Locks, onAdded, visit, type Node } from "./tree.ts"

const STYLED = Symbol.for("opencode-claude-prompt.layout")

/** The session's column around `scrollbox`, or undefined if it isn't one. */
function sessionParts(scrollbox: Node) {
  const transcript = scrollbox.parent as Node | null
  const column = transcript?.parent as Node | null
  const pane = column?.parent?.parent as Node | null
  if (!transcript || !column || pane?.id !== "session-pane") return undefined
  const kids = children(column)
  if (kids.length !== 3 || kids[0] !== transcript) return undefined
  const status = kids[1]!
  if (status.height !== 1) return undefined
  return { column, status }
}

export function installLayout(root?: Renderable): () => void {
  const locks = new Locks()
  const styled: Node[] = []

  function style(scrollbox: Node) {
    if (scrollbox.isDestroyed || scrollbox[STYLED]) return
    const parts = sessionParts(scrollbox)
    if (!parts) return
    scrollbox[STYLED] = true
    styled.push(scrollbox)
    locks.lock(parts.column, "paddingLeft", () => 0, 2)
    locks.lock(parts.column, "paddingRight", () => 0, 2)
    locks.lock(parts.column, "paddingBottom", () => 0, 1)
    locks.lock(parts.status, "height", () => "auto", 1)
  }

  const check = (node: Node) => {
    if (node instanceof ScrollBoxRenderable) style(node)
  }
  const stop = onAdded((child) => {
    // The session pane can be attached after its scrollbox was added.
    if (child.id === "session-pane") visit(child, check)
    else check(child)
  })
  if (root) visit(root as Node, check)

  return () => {
    stop()
    locks.release()
    for (const node of styled) delete node[STYLED]
  }
}

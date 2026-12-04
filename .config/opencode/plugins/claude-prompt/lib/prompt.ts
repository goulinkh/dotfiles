// Restyles OpenCode's prompt in place.
//
// OpenCode 2.4 builds the prompt from these boxes:
//
//   root
//   ├─ panel      border on the left (the agent colour)
//   │  └─ body    shaded background, padding
//   │     ├─ (image previews)
//   │     ├─ textarea
//   │     └─ info  agent · model · provider row
//   ├─ edge      one row of half blocks under the panel
//   └─ footer    the prompt.footer slot
//
// When a textarea is added to a body in that shape, this turns the panel's
// left border into a rule above the textarea, removes the body's background
// and padding, puts a rule above the info row, hides the edge row and draws
// the prompt sign left of the textarea. The prompt's other textareas
// (dialogs, questions) have another shape and are left alone.

import { BorderChars, TextareaRenderable, type Renderable, type RGBA } from "@opentui/core"
import { children, Locks, onAdded, visit, type Node } from "./tree.ts"

export type RuleColor = RGBA | string

export interface PromptOptions {
  symbol: string
  /** Rule colour; gets the agent colour OpenCode would give its left bar. */
  ruleColor: (agent: RGBA | undefined) => RuleColor
  symbolColor: () => RGBA
}

const STYLED = Symbol.for("opencode-claude-prompt.styled")

// A border on the top side only: the horizontal line, no corners.
const RULE = { ...BorderChars.single, topLeft: "\u2500", topRight: "\u2500", vertical: " " }

/** The prompt's boxes around `textarea`, or undefined if it isn't the prompt. */
function promptParts(textarea: Node) {
  const body = textarea.parent as Node | null
  const panel = body?.parent as Node | null
  const root = panel?.parent as Node | null
  if (!body || !panel || !root) return undefined
  const rootKids = children(root)
  if (rootKids.length !== 3 || rootKids[0] !== panel) return undefined
  const edge = rootKids[1]!
  if (children(edge).length !== 1 || children(panel).length !== 1) return undefined
  const border = panel.border
  if (!Array.isArray(border) || border.length !== 1 || border[0] !== "left") return undefined
  const bodyKids = children(body)
  const info = bodyKids[bodyKids.indexOf(textarea) + 1]
  if (!info || info instanceof TextareaRenderable) return undefined
  return { body, panel, edge, info }
}

export function installPrompt(options: PromptOptions, root?: Renderable): () => void {
  const locks = new Locks()
  const undo: (() => void)[] = []
  const width = [...options.symbol].length + 1

  function style(textarea: Node) {
    if (textarea.isDestroyed || textarea[STYLED]) return
    const parts = promptParts(textarea)
    if (!parts) return
    textarea[STYLED] = true
    const { body, panel, edge, info } = parts
    let agent: RGBA | undefined

    const ruleColor = () => options.ruleColor(agent)
    const infoColor = locks.lock(info, "borderColor", ruleColor)
    locks.lock(panel, "border", () => ["top"])
    locks.lock(panel, "customBorderChars", () => RULE)
    locks.lock(panel, "borderColor", (incoming) => {
      agent = incoming
      // The info rule has no effect of its own, so it follows the panel's.
      if (infoColor) infoColor.node.borderColor = undefined
      return ruleColor()
    })
    locks.lock(body, "backgroundColor", () => "transparent")
    locks.lock(body, "paddingLeft", () => 0)
    locks.lock(body, "paddingRight", () => 0)
    locks.lock(body, "paddingTop", () => 0)
    locks.lock(info, "border", () => ["top"])
    locks.lock(info, "customBorderChars", () => RULE)
    locks.lock(info, "paddingTop", () => 0)
    locks.lock(info, "paddingLeft", () => width)
    // Room for the sign. "100%" plus a margin would overflow the box.
    locks.lock(textarea, "marginLeft", () => width)
    locks.lock(textarea, "width", () => "auto", "100%")
    locks.lock(edge, "visible", () => false)

    const previous = body.renderAfter
    body.renderAfter = function (this: Node, buffer: any, delta: number) {
      previous?.call(this, buffer, delta)
      if (textarea.isDestroyed || !textarea.visible) return
      buffer.drawText(options.symbol, textarea.x - width, textarea.y, options.symbolColor())
    }
    undo.push(() => {
      if (!body.isDestroyed) body.renderAfter = previous
      if (!textarea.isDestroyed) delete textarea[STYLED]
    })
  }

  undo.push(onAdded((child) => {
    if (child instanceof TextareaRenderable) style(child)
  }))
  // Prompts built before this plugin loaded, after a hot reload for example.
  if (root) visit(root as Node, (node) => {
    if (node instanceof TextareaRenderable) style(node)
  })

  return () => {
    for (const fn of undo.reverse()) fn()
    locks.release()
  }
}

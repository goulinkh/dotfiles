// Helpers for restyling renderables that OpenCode builds and keeps updating.

import { Renderable } from "@opentui/core"

export type Node = Renderable & Record<string | symbol, any>

const ORIGINALS = Symbol.for("opencode-claude-prompt.originals")

function descriptor(node: object, name: string): PropertyDescriptor | undefined {
  for (let proto = Object.getPrototypeOf(node); proto; proto = Object.getPrototypeOf(proto)) {
    const found = Object.getOwnPropertyDescriptor(proto, name)
    if (found) return found
  }
  return undefined
}

interface Lock {
  node: Node
  name: string
  /** The last value OpenCode set, restored on unlock. */
  incoming: unknown
}

/**
 * Overrides properties on renderables. OpenCode keeps setting some of them
 * from its own effects, so each locked property becomes an accessor on the
 * instance that applies our value whenever OpenCode sets it.
 */
export class Locks {
  private entries: Lock[] = []

  /**
   * Makes `node[name]` apply `value(incoming)` whenever it's set, and applies
   * it now. `initial` is what OpenCode last set, when the getter doesn't
   * return it (sizes read back as the computed layout).
   */
  lock(node: Node, name: string, value: (incoming: any) => unknown, initial?: unknown): Lock | undefined {
    const inherited = descriptor(node, name)
    if (!inherited?.set) return undefined
    const entry: Lock = { node, name, incoming: initial ?? inherited.get?.call(node) }
    Object.defineProperty(node, name, {
      configurable: true,
      enumerable: false,
      get: () => inherited.get?.call(node),
      set: (next) => {
        entry.incoming = next
        inherited.set!.call(node, value(next))
      },
    })
    inherited.set.call(node, value(entry.incoming))
    this.entries.push(entry)
    return entry
  }

  release() {
    for (const { node, name, incoming } of this.entries.reverse()) {
      if (node.isDestroyed) continue
      delete node[name]
      try {
        node[name] = incoming
      } catch {}
    }
    this.entries = []
  }
}

export function children(node: Node | undefined | null): Node[] {
  return (node?.getChildren?.() ?? []) as Node[]
}

export function visit(node: Node, fn: (node: Node) => void) {
  fn(node)
  for (const child of children(node)) visit(child, fn)
}

type Handler = (child: Node) => void
const handlers = new Set<Handler>()

/**
 * Calls `handler` with every renderable added to the tree, a microtask later:
 * OpenCode builds a component's boxes synchronously, so by then they're
 * complete. Returns a cleanup.
 */
export function onAdded(handler: Handler): () => void {
  if (handlers.size === 0) install()
  handlers.add(handler)
  return () => {
    handlers.delete(handler)
    if (handlers.size === 0) uninstall?.()
  }
}

let uninstall: (() => void) | undefined

function install() {
  const proto = Renderable.prototype as unknown as Record<string | symbol, any>
  const originals = (proto[ORIGINALS] ??= {}) as Record<string, (...args: any[]) => any>
  const undo: (() => void)[] = []
  for (const name of ["add", "insertBefore"]) {
    const original = originals[name] ?? proto[name]
    if (typeof original !== "function") continue
    originals[name] = original
    const wrapper = function (this: Node, child: Node, ...rest: unknown[]) {
      const result = original.call(this, child, ...rest)
      if (child instanceof Renderable) {
        queueMicrotask(() => {
          if (child.isDestroyed) return
          for (const handler of handlers) handler(child)
        })
      }
      return result
    }
    proto[name] = wrapper
    undo.push(() => {
      if (proto[name] === wrapper) proto[name] = original
    })
  }
  uninstall = () => {
    for (const fn of undo) fn()
    uninstall = undefined
  }
}

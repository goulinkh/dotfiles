// Prototype patches that survive plugin hot reloads.
//
// OpenCode reloads a plugin by running the old generation's cleanup and then
// the new generation's setup. The original method is kept on the prototype
// under a symbol, so a new generation always wraps the original and never the
// previous generation's wrapper, even if a cleanup was skipped.

const ORIGINALS = Symbol.for("opencode-rich-markdown.originals")

type Method = (this: any, ...args: any[]) => any
type Originals = Record<string, Method>

/**
 * Replaces `proto[name]` with `make(original)` and returns a function that
 * restores the original. Returns undefined when the method does not exist,
 * for example after an OpenTUI update renamed it.
 */
export function patchMethod(proto: object, name: string, make: (original: Method) => Method): (() => void) | undefined {
  const target = proto as Record<string | symbol, unknown>
  const originals = (target[ORIGINALS] ??= {}) as Originals
  const original = originals[name] ?? target[name]
  if (typeof original !== "function") return undefined
  originals[name] = original as Method
  const wrapper = make(original as Method)
  target[name] = wrapper
  return () => {
    if (target[name] === wrapper) target[name] = original
  }
}

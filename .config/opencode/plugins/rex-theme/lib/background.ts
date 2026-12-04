import type { CliRenderer, OptimizedBuffer, RGBA } from "@opentui/core"

export function installInheritBackground(
  renderer: CliRenderer,
  baseColor: () => RGBA | undefined,
): () => void {
  const clearBase = (buffer: OptimizedBuffer) => {
    const base = baseColor()
    if (!base || base.a === 0 || base.intent === "default") return
    const [r, g, b, a] = base.buffer
    buffer.withBuffers(({ bg }) => {
      for (let i = 0, n = bg.length; i < n; i += 4) {
        if (bg[i] === r && bg[i + 1] === g && bg[i + 2] === b && bg[i + 3] === a) {
          bg[i] = 0
          bg[i + 1] = 0
          bg[i + 2] = 0
          bg[i + 3] = 0
        }
      }
    })
  }

  renderer.addPostProcessFn(clearBase)
  if (!renderer.isDestroyed) renderer.requestRender()

  return () => {
    renderer.removePostProcessFn(clearBase)
    if (!renderer.isDestroyed) renderer.requestRender()
  }
}

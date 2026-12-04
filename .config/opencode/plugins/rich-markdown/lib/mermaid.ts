// ```mermaid blocks drawn as images. While a diagram renders in the worker,
// the block shows its code; a diagram that fails to render keeps it.

import { existsSync } from "node:fs"
import path from "node:path"
import { Worker } from "node:worker_threads"
import { BoxRenderable, type CliRenderer, type MarkdownCodeBlockRenderer } from "@opentui/core"
import { cellSize, fittedImage, type Protocol } from "./fit.ts"
import type { MermaidRequest, MermaidResponse } from "./mermaid-worker.ts"

export interface DiagramColors {
  panel: string
  text: string
  accent: string
}

export interface MermaidOptions {
  /** A pi-rich-markdown checkout with its dependencies installed. */
  root: string
  protocol: Protocol
  maxRows: number
  colors: () => DiagramColors
  onError: (error: Error) => void
}

interface Png {
  png: Uint8Array
  width: number
  height: number
}

const TIMEOUT_MS = 20_000
const CACHE_SIZE = 32

/** Whether `root` holds what the worker imports. */
export function hasPipeline(root: string): boolean {
  return ["src/markdown/images.mjs", "node_modules/@resvg/resvg-js", "node_modules/beautiful-mermaid"]
    .every((file) => existsSync(path.join(root, file)))
}

export function createMermaidRenderer(renderer: CliRenderer, options: MermaidOptions) {
  const cache = new Map<string, Png>()
  const inflight = new Map<string, Promise<Png>>()
  const waiting = new Map<number, { resolve: (png: Png) => void; reject: (error: Error) => void; timer: Timer }>()
  let worker: Worker | undefined
  let nextId = 0

  const fail = (error: Error) => {
    worker?.terminate()
    worker = undefined
    for (const request of waiting.values()) {
      clearTimeout(request.timer)
      request.reject(error)
    }
    waiting.clear()
  }

  const start = () => {
    if (worker) return worker
    worker = new Worker(new URL("./mermaid-worker.ts", import.meta.url))
    worker.on("message", (response: MermaidResponse) => {
      const request = waiting.get(response.id)
      if (!request) return
      waiting.delete(response.id)
      clearTimeout(request.timer)
      if ("error" in response) request.reject(new Error(response.error))
      else request.resolve({ png: new Uint8Array(response.png), width: response.width, height: response.height })
      if (waiting.size === 0) worker?.unref()
    })
    worker.on("error", (error) => fail(error instanceof Error ? error : new Error(String(error))))
    return worker
  }

  const rasterize = (key: string, request: Omit<MermaidRequest, "id">): Promise<Png> => {
    const pending = inflight.get(key)
    if (pending) return pending
    const promise = new Promise<Png>((resolve, reject) => {
      const id = ++nextId
      const timer = setTimeout(() => fail(new Error("Mermaid rendering timed out")), TIMEOUT_MS)
      waiting.set(id, { resolve, reject, timer })
      const target = start()
      target.ref()
      target.postMessage({ ...request, id })
    }).then((png) => {
      cache.set(key, png)
      if (cache.size > CACHE_SIZE) cache.delete(cache.keys().next().value!)
      return png
    }).finally(() => inflight.delete(key))
    inflight.set(key, promise)
    return promise
  }

  const render: MarkdownCodeBlockRenderer = (block, context) => {
    // Wait for the closing fence: a half-streamed diagram rarely parses.
    if (!block.closed || !block.text.trim()) return context.defaultRender()
    const colors = options.colors()
    const cell = cellSize(renderer)
    const maxColumns = Math.max(20, renderer.terminalWidth - 6)
    const key = [colors.panel, colors.text, colors.accent, cell.width.toFixed(2), cell.height.toFixed(2), maxColumns, block.text].join("\0")
    const image = (png: Png, onLoad?: () => void) => fittedImage(renderer, {
      source: png.png,
      natural: { width: png.width, height: png.height },
      maxRows: options.maxRows,
      protocol: options.protocol,
      onLoad,
    })

    const cached = cache.get(key)
    if (cached) return image(cached)

    const placeholder = context.defaultRender()
    if (!placeholder) return null
    const box = new BoxRenderable(renderer, { width: "100%", flexDirection: "column", flexShrink: 0 })
    box.add(placeholder)
    rasterize(key, {
      root: options.root,
      source: block.text,
      colors,
      // pi-rich-markdown's scale: a CSS line of diagram text (~18px) is one terminal row.
      scale: cell.height / 18,
      maxWidth: maxColumns * cell.width,
      maxHeight: options.maxRows * cell.height,
    }).then(
      (png) => {
        if (box.isDestroyed) return
        // Hide the placeholder once the image has decoded, not before.
        box.add(image(png, () => {
          if (!placeholder.isDestroyed) placeholder.visible = false
        }))
      },
      (error: Error) => options.onError(error),
    )
    return box
  }

  return {
    render,
    dispose() {
      fail(new Error("plugin unloaded"))
      cache.clear()
    },
  }
}

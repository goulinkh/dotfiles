// Markdown images (`![alt](path-or-url)`) drawn inline.
//
// OpenCode hands plugins only code blocks, so this patches OpenTUI's
// MarkdownRenderable: a top-level paragraph made only of images is shown as
// those images, with the paragraph's text as the placeholder while they load
// and as the fallback when one fails. Paths may be absolute, start with `~/`,
// be relative to the session's directory, or be file:, http(s): or data: URLs.

import { homedir } from "node:os"
import path from "node:path"
import { fileURLToPath } from "node:url"
import { BoxRenderable, MarkdownRenderable, type Renderable } from "@opentui/core"
import { fittedImage, type Protocol } from "./fit.ts"
import { patchMethod } from "./patch.ts"

// OpenTUI's native block kind for paragraphs (first of its kind names).
const PARAGRAPH = 0
const IMAGE = /!\[([^\]]*)\]\(\s*(<[^>]*>|[^\s)]+)(?:\s+(?:"[^"]*"|'[^']*'))?\s*\)/g
const STATE = Symbol("opencode-rich-markdown.image")

export interface ImageOptions {
  protocol: Protocol
  maxRows: number
  directory: () => string
}

interface Shown {
  default?: Renderable
  [STATE]?: { raw: string; box: Renderable }
}

/** The images of a paragraph made of nothing else, or undefined. */
export function imageParagraph(raw: string): { alt: string; src: string }[] | undefined {
  const text = raw.trim()
  if (!text.startsWith("![")) return undefined
  const images: { alt: string; src: string }[] = []
  const rest = text.replace(IMAGE, (_, alt: string, src: string) => {
    images.push({ alt, src: src.replace(/^<|>$/g, "") })
    return ""
  })
  return images.length > 0 && rest.trim() === "" ? images : undefined
}

export function resolveSource(src: string, directory: string): string {
  if (/^(https?|data|blob):/i.test(src)) return src
  if (/^file:/i.test(src)) return fileURLToPath(src)
  if (src === "~" || src.startsWith("~/")) return path.join(homedir(), src.slice(1))
  return path.resolve(directory, decodeURI(src))
}

export function installImages(options: ImageOptions): () => void {
  const proto = MarkdownRenderable.prototype as any

  const candidate = (md: any, block: any) =>
    block.parent === undefined
    && block.kind === PARAGRAPH
    && md.sourceText(block.sourceStart, block.sourceEnd).trimStart().startsWith("![")

  // Rebuild image paragraphs on every change, even without a custom renderer,
  // so a paragraph that streams in becomes an image once its `)` arrives.
  const restoreCustom = patchMethod(proto, "rendersCustom", (original) => function (this: any, block: any) {
    return original.call(this, block) || candidate(this, block)
  })

  const restoreResolve = patchMethod(proto, "resolve", (original) => function (this: any, index: number) {
    const block = this._doc.blocks[index]
    if (!candidate(this, block)) return original.call(this, index)
    const shown: Shown = this._shown[index]
    const text: Renderable | undefined = this.buildDefault(index, shown.default) ?? undefined
    const raw: string = this.sourceText(block.sourceStart, block.sourceEnd)
    const images = imageParagraph(raw)
    if (!images || !text) {
      shown[STATE] = undefined
      return { renderable: text, fallback: text }
    }
    const kept = shown[STATE]
    if (kept && kept.raw === raw && !kept.box.isDestroyed && text.parent === kept.box) {
      return { renderable: kept.box, fallback: text }
    }
    const box = new BoxRenderable(this.ctx, { width: "100%", flexDirection: "column", flexShrink: 0 })
    box.add(text)
    const directory = options.directory()
    // The alt text shows until an image has loaded, and stays if any fails.
    let failed = false
    for (const { src } of images) {
      box.add(fittedImage(this.ctx, {
        source: resolveSource(src, directory),
        maxRows: options.maxRows,
        protocol: options.protocol,
        onLoad: () => {
          if (!failed && !text.isDestroyed) text.visible = false
        },
        onError: () => {
          failed = true
          if (!text.isDestroyed) text.visible = true
        },
      }))
    }
    shown[STATE] = { raw, box }
    return { renderable: box, fallback: text }
  })

  return () => {
    restoreResolve?.()
    restoreCustom?.()
  }
}

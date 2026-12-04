// Mermaid → PNG off the UI thread, with pi-rich-markdown's pipeline:
// beautiful-mermaid lays the diagram out in the theme's colors, the text is
// fitted to the terminal font, and resvg rasterizes it.

import { parentPort } from "node:worker_threads"
import { pathToFileURL } from "node:url"
import path from "node:path"

export interface MermaidRequest {
  id: number
  root: string
  source: string
  colors: { panel: string; text: string; accent: string }
  /** Terminal pixels per CSS pixel. */
  scale: number
  maxWidth: number
  maxHeight: number
}

export type MermaidResponse =
  | { id: number; png: Uint8Array; width: number; height: number }
  | { id: number; error: string }

type Pipeline = {
  mermaidSvg: (source: string, theme: unknown) => { svg: string; grow: number }
  svgNaturalSize: (svg: string) => { widthPx: number; heightPx: number } | undefined
  diagramFont: () => { family: string; fontFiles?: string[] }
  Resvg: new (svg: string, options: unknown) => { render(): { asPng(): Uint8Array; width: number; height: number } }
}

let pipeline: Promise<Pipeline> | undefined

function load(root: string): Promise<Pipeline> {
  const from = (file: string) => import(pathToFileURL(path.join(root, file)).href)
  return (pipeline ??= Promise.all([
    from("src/markdown/images.mjs"),
    from("src/graphics/rasterize.mjs"),
    from("src/markdown/diagram-font.mjs"),
    import(pathToFileURL(path.join(root, "node_modules/@resvg/resvg-js/index.js")).href),
  ]).then(([images, rasterize, font, resvg]) => ({
    mermaidSvg: images.mermaidSvg,
    svgNaturalSize: rasterize.svgNaturalSize,
    diagramFont: font.diagramFont,
    Resvg: resvg.Resvg ?? resvg.default?.Resvg,
  })))
}

const rgb = (hex: string) => {
  const [r, g, b] = [1, 3, 5].map((i) => Number.parseInt(hex.slice(i, i + 2), 16))
  return { kind: "rgb", r, g, b }
}

async function render(request: MermaidRequest): Promise<MermaidResponse> {
  const { mermaidSvg, svgNaturalSize, diagramFont, Resvg } = await load(request.root)
  // pi-rich-markdown reads its colors from a pi theme.
  const theme = {
    colors: { toolPendingBg: rgb(request.colors.panel), text: rgb(request.colors.text), accent: rgb(request.colors.accent) },
  }
  const { svg, grow } = mermaidSvg(request.source, theme)
  const size = svgNaturalSize(svg)
  if (!size) throw new Error("diagram has no size")
  const zoom = Math.min(request.scale * grow, request.maxWidth / size.widthPx, request.maxHeight / size.heightPx)
  const font = diagramFont()
  const rendered = new Resvg(svg, {
    fitTo: { mode: "zoom", value: zoom },
    font: font.fontFiles
      ? { loadSystemFonts: false, fontFiles: font.fontFiles, defaultFontFamily: font.family }
      : { loadSystemFonts: true, defaultFontFamily: font.family },
  }).render()
  return { id: request.id, png: rendered.asPng(), width: rendered.width, height: rendered.height }
}

parentPort?.on("message", (request: MermaidRequest) => {
  render(request).then(
    (response) => parentPort?.postMessage(response),
    (error) => parentPort?.postMessage({ id: request.id, error: error instanceof Error ? error.message : String(error) }),
  )
})

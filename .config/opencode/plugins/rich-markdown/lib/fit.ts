// An image sized to whole terminal cells, the way pi-rich-markdown lays out
// its Kitty images: as wide as its natural size allows, never wider than the
// block it sits in, and never taller than `maxRows`.

import { BoxRenderable, ImageRenderable, type ImageRenderableSource, type Renderable, type RenderContext } from "@opentui/core"

export type Protocol = "auto" | "kitty" | "sixel" | "blocks"

export interface CellSize {
  width: number
  height: number
}

/** Pixel size of one terminal cell, or a common 1:2 guess before the terminal reports it. */
export function cellSize(ctx: RenderContext): CellSize {
  const columns = ctx.terminalWidth ?? 0
  const rows = ctx.terminalHeight ?? 0
  const resolution = ctx.resolution
  if (columns > 0 && rows > 0 && resolution && resolution.width > 0 && resolution.height > 0) {
    return { width: resolution.width / columns, height: resolution.height / rows }
  }
  return { width: 8, height: 16 }
}

/** Whole cells for an image of `natural` pixels in at most `maxColumns` x `maxRows` cells. */
export function planCells(
  natural: { width: number; height: number },
  maxColumns: number,
  maxRows: number,
  cell: CellSize,
): { columns: number; rows: number } {
  const aspect = natural.height / natural.width
  let columns = Math.max(1, Math.min(Math.floor(maxColumns), Math.ceil(natural.width / cell.width)))
  let rows = Math.max(1, Math.round((columns * cell.width * aspect) / cell.height))
  if (rows > maxRows) {
    rows = Math.max(1, Math.floor(maxRows))
    columns = Math.max(1, Math.min(columns, Math.round((rows * cell.height) / aspect / cell.width)))
  }
  return { columns, rows }
}

export interface FittedImageOptions {
  source: ImageRenderableSource
  /** Natural size in terminal pixels; measured from the decoded image when absent. */
  natural?: { width: number; height: number }
  maxRows: number
  protocol: Protocol
  /** Shown until the image has loaded, and kept when it fails. */
  placeholder?: Renderable
  onLoad?: () => void
  onError?: (error: unknown) => void
}

/**
 * A full-width box that shows `placeholder` until the image loads, then the
 * image. Relayouts when the box changes width, so the image follows terminal
 * resizes and narrow containers.
 */
export function fittedImage(ctx: RenderContext, options: FittedImageOptions): BoxRenderable {
  let natural = options.natural
  let loaded = false
  const box = new BoxRenderable(ctx, { width: "100%", flexDirection: "column", flexShrink: 0 })
  const image = new ImageRenderable(ctx, {
    source: options.source,
    fit: "fit",
    protocol: options.protocol,
    width: 1,
    height: 1,
    flexShrink: 0,
    visible: false,
    onLoad: (decoded) => {
      if (box.isDestroyed) return
      natural ??= { width: decoded.width, height: decoded.height }
      loaded = true
      layout()
      image.visible = true
      if (options.placeholder && !options.placeholder.isDestroyed) options.placeholder.visible = false
      options.onLoad?.()
    },
    onError: (error) => options.onError?.(error),
  })

  const layout = () => {
    if (!natural || !loaded || box.isDestroyed) return
    const available = box.width > 0 ? box.width : Math.max(20, (ctx.terminalWidth ?? 80) - 6)
    const { columns, rows } = planCells(natural, available, options.maxRows, cellSize(ctx))
    if (image.width !== columns) image.width = columns
    if (image.height !== rows) image.height = rows
  }

  if (options.placeholder) box.add(options.placeholder)
  box.add(image)
  box.onSizeChange = layout
  return box
}

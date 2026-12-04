// Borderless Markdown tables, like pi-rich-markdown's: columns separated by
// whitespace, the header in the heading style, and a thin rule under each
// header cell.
//
// OpenCode hard-codes a boxed grid in every <markdown> it renders, and plugins
// cannot pass table options. This patches OpenTUI's MarkdownRenderable, which
// resolves those options in one method, so every table follows these settings
// whatever OpenCode asked for.

import { MarkdownRenderable, TextTableRenderable, type RGBA } from "@opentui/core"
import { patchMethod } from "./patch.ts"

export interface TableOptions {
  /** Spaces between columns. */
  gap: number
  /** Draw a rule under the header row. */
  rule: boolean
  ruleColor: () => RGBA | undefined
}

// Marks a table whose second row is the header rule.
const RULED = Symbol("opencode-rich-markdown.ruled")
// A table's Markdown source lines: header, delimiter row, then body rows.
const SOURCE = Symbol("opencode-rich-markdown.source")

type Chunk = { __isChunk: true; text: string; fg?: RGBA }

const width = (text: string) =>
  typeof Bun !== "undefined" ? Bun.stringWidth(text) : [...text].length

const cellWidth = (cell: Chunk[]) =>
  Math.max(0, ...cell.map((chunk) => chunk.text).join("").split("\n").map(width))

export function installTables(options: TableOptions): () => void {
  const proto = MarkdownRenderable.prototype as any

  const restoreOptions = patchMethod(proto, "resolveTableRenderableOptions", (original) => function (this: any) {
    return {
      ...original.call(this),
      columnWidthMode: "content",
      columnGap: options.gap,
      cellPaddingX: 0,
      cellPaddingY: 0,
      border: false,
      outerBorder: false,
      showBorders: false,
    }
  })

  const restoreFill = patchMethod(proto, "fillTable", (original) => function (this: any, index: number) {
    // fillTable reuses the previous content's cells only when they are
    // equal, so the rule row shifting rows down is harmless.
    original.call(this, index)
    const table = this._shown[index]?.default
    const content: Chunk[][][] | undefined = table?.content
    if (!content) return
    const block = this._doc.blocks[index]
    table[SOURCE] = this.sourceText(block.sourceStart, block.sourceEnd).split("\n").filter((line: string) => line.trim())
    table[RULED] = false
    if (!options.rule || content.length < 2) return
    const fg = options.ruleColor() ?? this.getStyle?.("conceal")?.fg
    const rule = content[0]!.map((_, column) => {
      const columnWidth = Math.max(1, ...content.map((row) => cellWidth(row[column] ?? [])))
      return [{ __isChunk: true, text: "─".repeat(columnWidth), fg } as Chunk]
    })
    table[RULED] = true
    table.content = [content[0], rule, ...content.slice(1)]
  })

  // The rule is as wide as each column's widest cell. When the table has to
  // shrink a column, keep the rule on one line: the overflow is clipped.
  const restoreHeights = options.rule
    ? patchMethod(TextTableRenderable.prototype, "computeRowHeights", (original) => function (this: any, ...args: any[]) {
        const heights: number[] = original.apply(this, args)
        if (this[RULED] && heights.length > 1) heights[1] = 1
        return heights
      })
    : undefined

  // Copying more than one cell gives the Markdown source of the selected
  // rows, under the table's header, as pi-rich-markdown does. A selection
  // inside one cell, or down one column, stays plain text. The rule is never
  // copied.
  const restoreCopy = patchMethod(TextTableRenderable.prototype, "getSelectedText", (original) => function (this: any) {
    const plain = (): string => {
      const text: string = original.call(this)
      return this[RULED] ? text.split("\n").filter((line) => !/^[─\t]+$/.test(line)).join("\n") : text
    }
    const source: string[] | undefined = this[SOURCE]
    if (!source || this._lastSelectionMode !== "grid") return plain()
    const rows: number[] = []
    for (let row = 0; row < this._rowCount; row++) {
      if (this[RULED] && row === 1) continue
      const selected = (this._cells[row] ?? []).some((cell: any) =>
        cell?.textBufferView.hasSelection() && cell.textBufferView.getSelectedText().length > 0)
      if (selected) rows.push(this[RULED] && row > 1 ? row - 1 : row)
    }
    const bodyRows = this._rowCount - (this[RULED] ? 2 : 1)
    if (rows.length === 0 || source.length !== bodyRows + 2) return plain()
    const body = rows.filter((row) => row > 0).map((row) => source[row + 1]!)
    return [source[0]!, source[1]!, ...body].join("\n")
  })

  // A drag that starts outside the table's cells (above it, or at the left
  // edge of the message) selects whole rows. OpenTUI otherwise locks the
  // selection to one column when the drag starts and ends over the same
  // column, which a grid table avoids only because its border sits at the
  // left edge.
  const restoreSelection = patchMethod(TextTableRenderable.prototype, "resolveSelectionResolution", (original) => function (this: any, selection: any) {
    const resolved = original.call(this, selection)
    if (resolved?.mode === "column-locked" && !resolved.anchorCell && !this.border) return { ...resolved, mode: "grid" }
    return resolved
  })

  return () => {
    restoreSelection?.()
    restoreCopy?.()
    restoreHeights?.()
    restoreFill?.()
    restoreOptions?.()
  }
}

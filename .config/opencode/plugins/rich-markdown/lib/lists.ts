import {
  BoxRenderable,
  MarkdownRenderable,
  StyledText,
  TextAttributes,
  TextRenderable,
  createTextAttributes,
  type RGBA,
  type TextChunk,
} from "@opentui/core"
import { patchMethod } from "./patch.ts"

const QUOTE = 8
const LIST = 9
const ITEM = 10

const ORDERED = 4
const TIGHT = 8
const TASK = 16
const CHECKED = 32
const OPEN = 2048

const BULLETS = ["•", "◦", "▪", "▫"] as const
const DEFAULT_UNCHECKED = "\u2610"
const DEFAULT_CHECKED = "\u2611"

const ROMAN: readonly [number, string][] = [
  [1000, "m"], [900, "cm"], [500, "d"], [400, "cd"],
  [100, "c"], [90, "xc"], [50, "l"], [40, "xl"],
  [10, "x"], [9, "ix"], [5, "v"], [4, "iv"], [1, "i"],
]

const LIVE = Symbol.for("opencode-rich-markdown.lists-live")
const SEEN = Symbol.for("opencode-rich-markdown.lists-seen")
const INLINE_LIVE = Symbol.for("opencode-rich-markdown.inline-live")
const LAYOUT_KEY = Symbol("opencode-rich-markdown.list-layout")

export interface ListOptions {
  enumerationColor?: () => RGBA | undefined
  punctuationColor?: () => RGBA | undefined
  checkedColor?: () => RGBA | undefined
  uncheckedColor?: () => RGBA | undefined
  checkedMarker?: string
  uncheckedMarker?: string
  dimChecked?: boolean
}

const live = (): Set<WeakRef<any>> => ((globalThis as any)[LIVE] ??= new Set())
const seen = (): WeakSet<object> => ((globalThis as any)[SEEN] ??= new WeakSet())

function track(md: any) {
  const s = seen()
  if (s.has(md)) return
  s.add(md)
  live().add(new WeakRef(md))
}

function colorsEqual(a: RGBA | undefined, b: RGBA | undefined): boolean {
  if (!a || !b) return a === b
  return a.equals(b)
}

function sameChunks(a: TextChunk[], b: TextChunk[]): boolean {
  return a.length === b.length && a.every((chunk, i) =>
    chunk.text === b[i]!.text
    && colorsEqual(chunk.fg, b[i]!.fg)
    && colorsEqual(chunk.bg, b[i]!.bg)
    && (chunk.attributes ?? 0) === (b[i]!.attributes ?? 0),
  )
}

export function toAlpha(n: number): string {
  if (n <= 0) return `${n}`
  let out = ""
  let value = n
  while (value > 0) {
    value -= 1
    out = String.fromCharCode(97 + (value % 26)) + out
    value = Math.floor(value / 26)
  }
  return out
}

export function toRoman(n: number): string {
  if (n <= 0 || n >= 4000) return `${n}`
  let out = ""
  let value = n
  for (const [unit, glyph] of ROMAN) {
    while (value >= unit) {
      out += glyph
      value -= unit
    }
  }
  return out
}

export function formatOrdinal(n: number, depth: number): string {
  const level = depth % 3
  if (level === 1) return toAlpha(n)
  if (level === 2) return toRoman(n)
  return `${n}`
}

function maxOrdinalWidth(start: number, count: number, depth: number): number {
  if (count <= 0) return formatOrdinal(start, depth).length
  if (depth % 3 !== 2) return formatOrdinal(start + count - 1, depth).length
  let max = 0
  for (let i = 0; i < count; i++) {
    const length = formatOrdinal(start + i, depth).length
    if (length > max) max = length
  }
  return max
}

function listDepth(blocks: any[], index: number, ordered: boolean): number {
  let depth = 0
  for (let at = blocks[index]?.parent; at !== undefined; at = blocks[at]?.parent) {
    const block = blocks[at]
    if (!block || block.kind === QUOTE) break
    if (block.kind === LIST && ((block.flags & ORDERED) !== 0) === ordered) depth++
  }
  return depth
}

function isCheckedTaskChild(md: any, index: number): boolean {
  const parent = md._doc?.blocks?.[index]?.parent
  if (parent === undefined) return false
  const item = md._doc.blocks[parent]
  return item?.kind === ITEM && (item.flags & TASK) !== 0 && (item.flags & CHECKED) !== 0
}

function isMutedSyntax(md: any): boolean {
  const base = md.getStyle?.("default")?.fg
  const list = md.getStyle?.("markup.list")?.fg
  const checked = md.getStyle?.("markup.list.checked")?.fg
  const unchecked = md.getStyle?.("markup.list.unchecked")?.fg
  return !!(base && list && checked && unchecked && base.equals(list) && list.equals(checked) && list.equals(unchecked))
}

function refreshLive() {
  const targets = new Set<any>()
  for (const set of [live(), (globalThis as any)[INLINE_LIVE] as Set<WeakRef<any>> | undefined]) {
    if (!set) continue
    for (const ref of set) {
      const md = ref.deref()
      if (!md || md.isDestroyed) {
        if (set === live()) set.delete(ref)
        continue
      }
      targets.add(md)
    }
  }
  for (const md of targets) {
    const blocks = md._doc?.blocks
    const shownList = md._shown
    if (!Array.isArray(blocks) || !Array.isArray(shownList)) continue
    const limit = Math.min(blocks.length, shownList.length)
    let touched = false
    for (let i = 0; i < limit; i++) {
      const block = blocks[i]
      if (block.kind === LIST && !md.isHidden?.(i)) {
        md.updateList(i)
        touched = true
      } else if (block.parent !== undefined && blocks[block.parent]?.kind === ITEM && !md.isHidden?.(i)) {
        const shown = shownList[i]
        if (shown?.default instanceof TextRenderable) {
          md.styleText(i, shown.default)
          touched = true
        }
      }
    }
    if (touched) md.requestRender?.()
  }
}

export function installLists(options: ListOptions = {}): () => void {
  const proto = MarkdownRenderable.prototype as any
  const checkedDefault = options.checkedMarker ?? "\u2714"
  const uncheckedDefault = options.uncheckedMarker ?? DEFAULT_UNCHECKED
  const dimChecked = options.dimChecked !== false

  const restoreStyleText = patchMethod(proto, "styleText", (original) => function (this: any, index: number, text: any) {
    original.call(this, index, text)
    if (this._conceal && dimChecked && isCheckedTaskChild(this, index)) {
      text.attributes = (text.attributes ?? 0) | TextAttributes.DIM
    }
  })

  const restoreUpdateList = patchMethod(proto, "updateList", (original) => function (this: any, index: number, listed?: number[]) {
    track(this)
    if (!this._conceal) {
      if (this._shown?.[index]) this._shown[index][LAYOUT_KEY] = undefined
      return original.call(this, index, listed)
    }

    const list = this._shown[index]
    if (!list || !(list.default instanceof BoxRenderable) || this.isHidden(index)) return

    const blocks = this._doc.blocks
    const block = blocks[index]
    const recount = listed === undefined || list.count === undefined
    let items: number[] = recount ? this.childrenOf(index) : listed
    let count: number = recount ? 0 : list.count
    if (recount) list.loose = false
    for (const item of items) {
      const shown = this._shown[item]
      if (recount || shown.ordinal === undefined) shown.ordinal = count++
      list.loose ||= this.isLoose(item)
    }
    list.count = count

    const tight = (block.flags & OPEN) !== 0 ? !list.loose : (block.flags & TIGHT) !== 0
    const gap = tight ? 0 : 1
    const ordered = (block.flags & ORDERED) !== 0
    const depth = listDepth(blocks, index, ordered)
    const olDepth = ordered && block.number > 0 ? depth : 0
    const numWidth = ordered ? maxOrdinalWidth(block.number, count, olDepth) : 0
    const width = ordered ? numWidth + 1 : 1
    const layoutKey = `${ordered ? 1 : 0}:${ordered ? olDepth : depth}:${width}`

    if (gap !== list.gap || width !== list.width || layoutKey !== list[LAYOUT_KEY]) {
      list.gap = gap
      list.width = width
      list[LAYOUT_KEY] = layoutKey
      list.default.rowGap = gap
      if (listed) items = this.childrenOf(index)
    }

    const base = this.baseStyle(index)
    const listStyle = this.getStyle("markup.list")
    const checkedStyle = this.getStyle("markup.list.checked")
    const uncheckedStyle = this.getStyle("markup.list.unchecked")
    const muted = isMutedSyntax(this)

    const bg = listStyle?.bg ?? base.bg
    const attrs = listStyle ? createTextAttributes(listStyle) : base.attributes
    const bulletFg = listStyle?.fg ?? base.fg
    const enumFg = this.getStyle("markup.list.enumeration")?.fg
      ?? (muted ? bulletFg : options.enumerationColor?.() ?? bulletFg)
    const dotFg = uncheckedStyle?.fg ?? (muted ? bulletFg : options.punctuationColor?.() ?? bulletFg)
    const checkedFg = checkedStyle?.fg ?? options.checkedColor?.() ?? base.fg
    const checkedBg = checkedStyle?.bg ?? bg
    const checkedAttrs = checkedStyle ? createTextAttributes(checkedStyle) : attrs
    const uncheckedFg = uncheckedStyle?.fg ?? options.uncheckedColor?.() ?? base.fg
    const uncheckedBg = uncheckedStyle?.bg ?? bg
    const uncheckedAttrs = uncheckedStyle ? createTextAttributes(uncheckedStyle) : attrs

    const current = this._taskMarkers
    const checkedGlyph = current?.checked && current.checked !== DEFAULT_CHECKED ? current.checked : checkedDefault
    const uncheckedGlyph = current?.unchecked && current.unchecked !== DEFAULT_UNCHECKED ? current.unchecked : uncheckedDefault
    const bullet = BULLETS[depth % BULLETS.length]!

    for (const item of items) {
      const shown = this._shown[item]
      if (!shown?.marker || !(shown.container instanceof BoxRenderable)) continue
      const flags = blocks[item].flags
      const isTask = (flags & TASK) !== 0
      const isChecked = (flags & CHECKED) !== 0

      let chunks: TextChunk[]
      if (ordered) {
        const numeral = formatOrdinal(block.number + shown.ordinal, olDepth).padStart(numWidth)
        chunks = [
          { __isChunk: true, text: numeral, fg: enumFg, bg, attributes: attrs },
          { __isChunk: true, text: ". ", fg: dotFg, bg, attributes: attrs },
        ]
        if (isTask) {
          chunks.push({
            __isChunk: true,
            text: `${isChecked ? checkedGlyph : uncheckedGlyph} `,
            fg: isChecked ? checkedFg : uncheckedFg,
            bg: isChecked ? checkedBg : uncheckedBg,
            attributes: isChecked ? checkedAttrs : uncheckedAttrs,
          })
        }
      } else if (isTask) {
        chunks = [{
          __isChunk: true,
          text: `${isChecked ? checkedGlyph : uncheckedGlyph} `,
          fg: isChecked ? checkedFg : uncheckedFg,
          bg: isChecked ? checkedBg : uncheckedBg,
          attributes: isChecked ? checkedAttrs : uncheckedAttrs,
        }]
      } else {
        chunks = [{ __isChunk: true, text: `${bullet} `, fg: bulletFg, bg, attributes: attrs }]
      }

      if (!sameChunks(shown.marker.chunks, chunks)) {
        shown.marker.content = new StyledText(chunks)
      }
      if (shown.gap !== gap) shown.container.rowGap = shown.gap = gap

      for (const child of this.childrenOf(item)) {
        const childShown = this._shown[child]
        if (childShown?.default instanceof TextRenderable) {
          this.styleText(child, childShown.default)
        }
      }
    }
  })

  refreshLive()

  return () => {
    restoreUpdateList?.()
    restoreStyleText?.()
    refreshLive()
  }
}

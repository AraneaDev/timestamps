// What every view of the pane is laid out with: styled segments, the rows
// they make up, and the few shapes the views share (a section title, a bar, a
// stacked bar, a panel, a row spread to both edges). The looks are those of
// the AraneaDev UI kit (kit/). Pure: nothing here reads, measures or draws.
// live.tsx turns rows into elements.
import { cells as cellsOf, fit as cutTo } from './kit/cells'
import type { Tone } from './kit/colours'
import type { Row as KitRow } from './kit/parts'

/**
 * A pressable segment, drawn as a plain Button: `label`, or `hotkey: label`
 * when it has a hotkey. The segment's `text` is those cells as drawn, so
 * the layout can count them.
 */
export type Press = { id: string; label: string; hotkey?: string }

/** A one-line text field: drawn as an Input holding `value`, in the cells its segment's text takes. */
export type Field = { id: string; value: string; placeholder: string }

/**
 * A run of text in one style. `color` and `bg` say what the
 * colour is for, as the UI kit names them; `dim` is its quiet text.
 * `hidden` marks a pressable drawn out of sight, there only so its hotkey
 * works (a tab's digit, where the tab itself shows only its name).
 */
export type Segment = { text: string; color?: Tone; dim?: boolean; bold?: boolean; bg?: Tone; press?: Press; hidden?: true; field?: Field }

/** One line of the pane. */
export type Row = {
  key: string
  segments: Segment[]
  /** the marker stands on it: its edge lights up, and the row's text keeps its column */
  mark?: true
  /** every other row of a list has a ground of its own */
  stripe?: true
  /** as wide as the pane's margins allow: the header, the tiles, a panel */
  wide?: true
  /** starts in the text's column and ends at the pane's margin: a list with a panel beside it */
  bleed?: true
}

/** How many cells a text takes. */
export const cells = cellsOf

/** `text` in at most `room` cells, an ellipsis in the last one when it was cut. */
export const fit = (text: string, room: number): string => (cells(text) <= room ? text : cutTo(text, room).trimEnd())

export const padEnd = (text: string, width: number): string => text + ' '.repeat(Math.max(0, width - cells(text)))
export const padStart = (text: string, width: number): string => ' '.repeat(Math.max(0, width - cells(text))) + text

/** The cells a run of segments takes; a hidden one takes none. */
export const width = (segments: readonly Segment[]): number =>
  segments.reduce((sum, s) => sum + (s.hidden === true ? 0 : cells(s.text)), 0)

/** Segments cut to `room` cells: whole ones kept, the one that crosses the edge fitted. */
export function clip(segments: readonly Segment[], room: number): Segment[] {
  const out: Segment[] = []
  let left = Math.max(0, room)
  for (const s of segments) {
    if (s.hidden === true) {
      out.push(s)
      continue
    }
    if (left <= 0) continue
    const size = cells(s.text)
    if (size <= left) {
      out.push(s)
      left -= size
    } else {
      out.push({ ...s, text: fit(s.text, left) })
      left = 0
    }
  }
  return out
}

/** A row with `left` at the left edge and `right` at the right; `left` gives way when both do not fit. */
export function spread(key: string, left: readonly Segment[], right: readonly Segment[], columns: number): Row {
  const rightWidth = width(right)
  if (rightWidth >= columns) return { key, segments: clip(right, columns) }
  const room = columns - rightWidth
  const kept = width(left) + 1 > room ? clip(left, Math.max(0, room - 1)) : [...left]
  const gap = Math.max(0, columns - width(kept) - rightWidth)
  return { key, segments: [...kept, { text: ' '.repeat(gap) }, ...right] }
}

export const blank = (key: string): Row => ({ key, segments: [{ text: '' }] })

/** The blank row above a section. */
export const apart = (key: string): Row[] => [blank(`gap-${key}`)]

/** The blank row under a title, which a pane without room to spare leaves out. */
export const under = (key: string): Row => blank(`under-${key}`)

/** The rows of a pane set tight: without the blank ones under its titles. */
export const tight = (rows: readonly Row[]): Row[] =>
  // Beside a detail a blank row of the list shares its line with a row that says something.
  rows.filter(r => !r.key.startsWith('under-') || r.segments.some(s => s.text.trim() !== ''))

/** The rows of a pane with no room to spare: without its blank ones. */
export const dense = (rows: readonly Row[]): Row[] => tight(rows).filter(r => !r.key.startsWith('gap-') || r.segments.some(s => s.text.trim() !== ''))

/** A row of the UI kit as one of the pane's. The two pieces of a shortcut, its key and what it does, are one button here. */
export function fromKit(key: string, row: KitRow<Press>): Row {
  const segments: Segment[] = []
  for (const s of row) {
    const last = segments[segments.length - 1]
    if (s.press !== undefined && last?.press === s.press) {
      segments[segments.length - 1] = { ...last, text: last.text + s.text, color: s.tone }
      continue
    }
    segments.push({ text: s.text, color: s.tone, bg: s.fill, ...(s.bold ? { bold: true } : {}), ...(s.press === undefined ? {} : { press: s.press }) })
  }
  return { key, segments, wide: true }
}

/** A hotkey with nothing drawn: the key works, the row keeps its cells. */
export const hotkey = (id: string, label: string, key: string): Segment => ({ text: '', hidden: true, press: { id, label, hotkey: key } })

/** Segments padded with spaces to exactly `size` cells, or cut to it. */
export function padTo(segments: readonly Segment[], size: number): Segment[] {
  const cut = clip(segments, size)
  const short = size - width(cut)
  return short > 0 ? [...cut, { text: ' '.repeat(short) }] : cut
}

/** Two columns of rows side by side: the left padded to `leftWidth`, a gap, then the right, which ends at the pane's margin. */
export function beside(left: readonly Row[], right: readonly Row[], leftWidth: number, gap: number): Row[] {
  const out: Row[] = []
  for (let i = 0; i < Math.max(left.length, right.length); i++) {
    const l = left[i]
    const r = right[i]
    out.push({
      key: `${l?.key ?? `left-${i}`}+${r?.key ?? `right-${i}`}`,
      ...(l?.mark === true ? { mark: true as const } : {}),
      ...(l?.stripe === true ? { stripe: true as const } : {}),
      bleed: true,
      segments: [...padTo(l?.segments ?? [], leftWidth), ...(r === undefined ? [] : [{ text: ' '.repeat(gap) }, ...r.segments])],
    })
  }
  return out
}

/** A section's title in capitals, and what goes with it. Too narrow for the note, it goes first; then the title is cut. */
export const heading = (key: string, title: string, note: string, columns: number): Row => titled(key, title.toUpperCase(), note, columns)

/** A title that is itself a name, such as a command or a turn: as it is written. */
export function titled(key: string, name: string, note: string, columns: number): Row {
  const head: Segment[] = [{ text: name, color: 'second', bold: true }]
  const whole: Segment[] = note === '' ? head : [...head, { text: `  ${note}`, dim: true }]
  return { key, segments: width(whole) <= columns ? whole : clip(head, columns) }
}

/** The names over a list's columns. */
export const heads = (key: string, text: string): Row => ({ key, segments: [{ text: text.toUpperCase(), color: 'second', bold: true }] })

/** Rows on a ground of their own with a coloured edge, `size` cells wide. A roomy one has air around them. */
export function panel(key: string, rows: readonly Row[], size: number, isRoomy: boolean): Row[] {
  const lead = isRoomy ? 3 : 2
  const line = (row: Row): Row => ({
    key: row.key,
    wide: true,
    segments: [{ text: '▎', color: 'second', bg: 'panel' }, ...padTo([{ text: ' '.repeat(lead - 1) }, ...clip(row.segments, panelRoom(size, isRoomy))], size - 1).map((s): Segment => ({ ...s, bg: 'panel' }))],
  })
  const air = (end: string): Row[] => (isRoomy ? [line({ key: `${key}-${end}`, segments: [] })] : [])
  return [...air('above'), ...rows.map(line), ...air('end')]
}

/** The cells a panel's rows have for themselves. */
export const panelRoom = (size: number, isRoomy: boolean): number => Math.max(1, size - (isRoomy ? 6 : 3))

/** A thin bar `size` cells long, `fraction` of it drawn in `color` and the rest a thin track. Something above nothing shows at least one cell. */
export function bar(fraction: number, size: number, color: Tone): Segment[] {
  if (size <= 0) return []
  const share = Number.isFinite(fraction) ? Math.min(1, Math.max(0, fraction)) : 0
  const filled = share > 0 ? Math.max(1, Math.round(share * size)) : 0
  const out: Segment[] = []
  if (filled > 0) out.push({ text: '━'.repeat(filled), color })
  if (filled < size) out.push({ text: '─'.repeat(size - filled), color: 'line' })
  return out
}

/**
 * A stacked bar `size` cells long: each part its share of the whole in its
 * colour, the cells adding up to exactly `size`. A part above nothing is
 * never rounded away while there are cells to go round: it takes one from
 * the largest.
 * A part without a colour is the remainder, drawn as a dim shade.
 */
export function stacked(parts: readonly { value: number; color?: Tone }[], size: number): Segment[] {
  const total = parts.reduce((sum, p) => sum + Math.max(0, p.value), 0)
  if (size <= 0) return []
  if (total <= 0) return [{ text: '░'.repeat(size), dim: true }]
  const exact = parts.map(p => (Math.max(0, p.value) / total) * size)
  // Every part above nothing gets a cell while there are cells to go round.
  const positive = exact.filter(x => x > 0).length
  const share = exact.map(x => (x > 0 && positive <= size ? Math.max(1, Math.floor(x)) : Math.floor(x)))
  let sum = share.reduce((a, b) => a + b, 0)
  // Too many: the largest gives a cell back. Too few: the largest remainder takes one.
  while (sum > size) {
    const most = share.indexOf(Math.max(...share))
    share[most] = (share[most] ?? 0) - 1
    sum -= 1
  }
  const byRemainder = exact.map((x, i) => ({ i, rest: x - Math.floor(x) })).sort((a, b) => b.rest - a.rest)
  for (let k = 0; sum < size; k++) {
    const i = byRemainder[k % byRemainder.length]?.i ?? 0
    share[i] = (share[i] ?? 0) + 1
    sum += 1
  }
  const out: Segment[] = []
  parts.forEach((p, i) => {
    const n = share[i] ?? 0
    if (n <= 0) return
    out.push(p.color === undefined ? { text: '░'.repeat(n), dim: true } : { text: '█'.repeat(n), color: p.color })
  })
  return out
}

/** Words wrapped to `room` cells; a word longer than a line is cut across lines. */
export function wrap(text: string, room: number): string[] {
  if (room <= 0) return []
  const lines: string[] = []
  let line = ''
  for (const word of text.split(' ').filter(w => w !== '')) {
    let rest = word
    while (cells(rest) > room) {
      if (line !== '') {
        lines.push(line)
        line = ''
      }
      lines.push([...rest].slice(0, room).join(''))
      rest = [...rest].slice(room).join('')
    }
    if (line === '') line = rest
    else if (cells(line) + 1 + cells(rest) <= room) line += ` ${rest}`
    else {
      lines.push(line)
      line = rest
    }
  }
  if (line !== '') lines.push(line)
  return lines
}

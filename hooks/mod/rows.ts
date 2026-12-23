// What every view of the pane is laid out with: styled segments, the rows
// they make up, and the few shapes the views share (a ruled section title, a
// bar, a stacked bar, a row spread to both edges). Pure: nothing here reads,
// measures or draws. live.tsx turns rows into elements.

/**
 * A pressable segment, drawn as a plain Button: `label`, or `hotkey: label`
 * when it has a hotkey. The segment's `text` is those cells as drawn, so
 * the layout can count them.
 */
export type Press = { id: string; label: string; hotkey?: string }

/** A one-line text field: drawn as an Input holding `value`, in the cells its segment's text takes. */
export type Field = { id: string; value: string; placeholder: string }

/**
 * A run of text in one style. `color` and `bg` are Claude Code theme keys.
 * `hidden` marks a pressable drawn out of sight, there only so its hotkey
 * works (a tab's digit, where the tab itself shows only its name).
 */
export type Segment = { text: string; color?: string; dim?: boolean; bold?: boolean; bg?: string; press?: Press; hidden?: true; field?: Field }

/** One line of the pane. */
export type Row = {
  key: string
  segments: Segment[]
  /** the marker stands on it: drawn in the margin, so the row's text keeps its column */
  mark?: true
  /** drawn a cell further out, for a row that starts with a padded word */
  hang?: true
}

// Every glyph the pane draws is one cell wide, so a code point is a cell.
export const cells = (text: string): number => [...text].length

/** `text` in at most `room` cells, an ellipsis in the last one when it was cut. */
export function fit(text: string, room: number): string {
  const points = [...text]
  if (points.length <= room) return text
  if (room <= 0) return ''
  if (room === 1) return '…'
  return `${points.slice(0, room - 1).join('')}…`
}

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

/** The space above a section. Its first row goes when the page is too long for its room, so a section is always set apart. */
export const apart = (key: string): Row[] => [blank(`air-${key}`), blank(`gap-${key}`)]

/** The rows without those kept for space: 'air' alone, or every blank one. */
export const without = (rows: readonly Row[], what: 'air' | 'space'): Row[] =>
  // Beside a detail a blank row of the list shares its line with a row that says something.
  rows.filter(r => r.segments.some(s => s.text.trim() !== '') || !(r.key.startsWith('air-') || (what === 'space' && r.key.startsWith('gap-'))))

/** A pressable: its label, or `hotkey: label`, which is what a plain Button draws. */
export function button(id: string, label: string, hotkey?: string): Segment {
  return hotkey === undefined ? { text: label, press: { id, label } } : { text: `${hotkey}: ${label}`, press: { id, label, hotkey } }
}

/** A hotkey with nothing drawn: the key works, the row keeps its cells. */
export const hotkey = (id: string, label: string, key: string): Segment => ({ text: '', hidden: true, press: { id, label, hotkey: key } })

/** Segments padded with spaces to exactly `size` cells, or cut to it. */
export function padTo(segments: readonly Segment[], size: number): Segment[] {
  const cut = clip(segments, size)
  const short = size - width(cut)
  return short > 0 ? [...cut, { text: ' '.repeat(short) }] : cut
}

/** Two columns of rows side by side: the left padded to `leftWidth`, a gap, then the right. */
export function beside(left: readonly Row[], right: readonly Row[], leftWidth: number, gap: number): Row[] {
  const out: Row[] = []
  for (let i = 0; i < Math.max(left.length, right.length); i++) {
    const l = left[i]
    const r = right[i]
    out.push({
      key: `${l?.key ?? `left-${i}`}+${r?.key ?? `right-${i}`}`,
      ...(l?.mark === true ? { mark: true as const } : {}),
      segments: [...padTo(l?.segments ?? [], leftWidth), ...(r === undefined ? [] : [{ text: ' '.repeat(gap) }, ...r.segments])],
    })
  }
  return out
}

/**
 * A section's title on a rule: `◷  Title  ─────────  note`, the glyph in the
 * accent colour, the title bold, the note and the rule dim. It starts and ends
 * where the section's own rows do. Too narrow for the note, it goes first;
 * then the title is cut.
 */
export function rule(key: string, glyph: string, title: string, note: string, columns: number, glyphColor = 'claude'): Row {
  const head: Segment[] = [{ text: `${glyph}  `, color: glyphColor }, { text: title, bold: true }]
  const tail: Segment[] = note === '' ? [] : [{ text: `  ${note}`, dim: true }]
  for (const end of [tail, []]) {
    const fill = columns - width(head) - 2 - width(end)
    if (fill >= 2) return { key, segments: [...head, { text: `  ${'─'.repeat(fill)}`, dim: true }, ...end] }
  }
  return { key, segments: clip(head, columns) }
}

/** A thin bar `size` cells long, `fraction` of it drawn in `color` and the rest a dim track. Something above nothing shows at least one cell. */
export function bar(fraction: number, size: number, color: string): Segment[] {
  if (size <= 0) return []
  const share = Number.isFinite(fraction) ? Math.min(1, Math.max(0, fraction)) : 0
  const filled = share > 0 ? Math.max(1, Math.round(share * size)) : 0
  const out: Segment[] = []
  if (filled > 0) out.push({ text: '━'.repeat(filled), color })
  if (filled < size) out.push({ text: '·'.repeat(size - filled), dim: true })
  return out
}

/**
 * A stacked bar `size` cells long: each part its share of the whole in its
 * colour, the cells adding up to exactly `size`. A part above nothing is
 * never rounded away while there are cells to go round: it takes one from
 * the largest.
 * A part without a colour is the remainder, drawn as a dim shade.
 */
export function stacked(parts: readonly { value: number; color?: string }[], size: number): Segment[] {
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

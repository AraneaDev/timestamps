import { expect, test } from 'claude-code/testing'
import { bar, beside, cells, clip, dense, fit, fromKit, heading, hotkey, padTo, panel, panelRoom, spread, stacked, tight, titled, under, width, wrap } from './rows.ts'
import type { Segment } from './rows.ts'

const text = (segments: readonly Segment[]) => segments.filter(s => s.hidden !== true).map(s => s.text).join('')

test('fit cuts with an ellipsis in the last cell', () => {
  expect(fit('abcdef', 6)).toBe('abcdef')
  expect(fit('abcdef', 4)).toBe('abc…')
  expect(cells(fit('abcdef', 1))).toBe(1)
  expect(fit('abcdef', 0)).toBe('')
})

test('a hidden segment takes no cells', () => {
  expect(width([{ text: 'ab' }, hotkey('x', 'x', '1'), { text: 'c' }])).toBe(3)
})

test('clip keeps whole segments, fits the one that crosses the edge, and keeps hidden keys', () => {
  const cut = clip([{ text: 'abc' }, hotkey('k', 'k', '1'), { text: 'defgh', bold: true }, { text: 'zzz' }], 6)
  expect(text(cut)).toBe('abcde…')
  expect(cut.some(s => s.hidden === true)).toBe(true)
  expect(cut.find(s => s.text === 'de…')?.bold).toBe(true)
})

test('spread puts the right side on the right edge, and the left gives way', () => {
  expect(text(spread('k', [{ text: 'left' }], [{ text: 'right' }], 14).segments)).toBe('left     right')
  expect(text(spread('k', [{ text: 'a long left side' }], [{ text: 'right' }], 12).segments)).toBe('a lon… right')
  expect(text(spread('k', [{ text: 'left' }], [{ text: 'a right side too long' }], 8).segments)).toBe('a right…')
})

test('a heading is in capitals with its note beside it, and drops the note before the title', () => {
  expect(text(heading('k', 'Title', 'note', 30).segments)).toBe('TITLE  note')
  expect(text(heading('k', 'Title', 'a note far too long', 16).segments)).toBe('TITLE')
  expect(text(heading('k', 'Title', '', 4).segments)).toBe('TIT…')
  expect(text(titled('k', 'npm test', '', 20).segments)).toBe('npm test')
})

test('a panel is one width on one ground, with air round its rows where it is roomy', () => {
  for (const [isRoomy, height] of [[true, 4], [false, 2]] as const) {
    const rows = panel('p', [{ key: 'a', segments: [{ text: 'short' }] }, { key: 'b', segments: [{ text: 'x'.repeat(40) }] }], 20, isRoomy)
    expect(rows.map(r => width(r.segments))).toEqual(Array.from({ length: height }, () => 20))
    expect(rows.every(r => r.segments.every(s => s.bg === 'panel') && r.segments[0]?.text === '▎')).toBe(true)
    expect(panelRoom(20, isRoomy)).toBe(isRoomy ? 14 : 17)
  }
})

test('a tight pane keeps the rows between its parts, a dense one keeps none', () => {
  const rows = [{ key: 'a', segments: [{ text: 'a' }] }, under('a'), { key: 'b', segments: [{ text: 'b' }] }, { key: 'gap-b', segments: [{ text: '' }] }, { key: 'c', segments: [{ text: 'c' }] }]
  expect(tight(rows).map(r => r.key)).toEqual(['a', 'b', 'gap-b', 'c'])
  expect(dense(rows).map(r => r.key)).toEqual(['a', 'b', 'c'])
})

test('a bar shows something for anything above nothing, and never more than its size', () => {
  expect(text(bar(0.5, 10, 'accent'))).toBe('━━━━━─────')
  expect(text(bar(0.001, 10, 'accent'))).toBe('━─────────')
  expect(text(bar(0, 4, 'accent'))).toBe('────')
  expect(text(bar(7, 4, 'accent'))).toBe('━━━━')
  expect(text(bar(Number.NaN, 3, 'accent'))).toBe('───')
  expect(bar(1, 0, 'accent')).toEqual([])
})

test('a stacked bar is exactly its size, and keeps a small part visible', () => {
  const drawn = stacked([{ value: 97, color: 'accent' }, { value: 1, color: 'second' }, { value: 2 }], 10)
  expect(cells(text(drawn))).toBe(10)
  expect(drawn.map(s => s.color)).toEqual(['accent', 'second', undefined])
  expect(text(stacked([{ value: 1, color: 'accent' }, { value: 1, color: 'second' }], 4))).toBe('████')
  expect(text(stacked([], 5))).toBe('░░░░░')
  expect(text(stacked([{ value: 0, color: 'accent' }], 3))).toBe('░░░')
})

test('wrap breaks on words, and cuts a word longer than the line', () => {
  expect(wrap('one two three four', 9)).toEqual(['one two', 'three', 'four'])
  expect(wrap('abcdefghij kl', 4)).toEqual(['abcd', 'efgh', 'ij', 'kl'])
  expect(wrap('', 5)).toEqual([])
})

test('the two pieces of a shortcut are one button, and its hotkey stays on it', () => {
  const press = { id: 'open', label: 'open turn', hotkey: 'o' }
  const row = fromKit('keys', [{ text: 'o: ', tone: 'accent', press }, { text: 'open turn', tone: 'quiet', press }, { text: ' ' }])
  expect(row.segments).toEqual([{ text: 'o: open turn', color: 'quiet', bg: undefined, press }, { text: ' ', color: undefined, bg: undefined }])
})

test('padTo fills or cuts to exactly the size', () => {
  expect(text(padTo([{ text: 'ab' }], 5))).toBe('ab   ')
  expect(text(padTo([{ text: 'abcdefg' }], 5))).toBe('abcd…')
})

test('beside lays two columns side by side, the shorter one padded out', () => {
  const rows = beside([{ key: 'a', segments: [{ text: 'L1' }] }], [{ key: 'x', segments: [{ text: 'R1' }] }, { key: 'y', segments: [{ text: 'R2' }] }], 4, 2)
  expect(rows.map(r => text(r.segments))).toEqual(['L1    R1', '      R2'])
})

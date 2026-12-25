// The pane as rows: a header (title, status, tabs), the open tab's body and
// a bar of keys. Pure: paneLayout turns the data, where the person is and
// the room there is into rows, and live.tsx draws them, in the AraneaDev
// house style (kit/). All text starts in one column and ends in one column;
// tiles, panels and the marked row's ground reach further out, to the pane's
// margins. A blank row between things of a different kind, and side by side
// only what is in columns.
import type { PaneCall, PaneCheck, PaneCommand, PaneData, PaneSetting, PaneTab, PaneTurn, PaneView, PaneWaited } from '../../types'
import { formatDuration } from './format.ts'
import { besideSeconds, callName, callsByTurn, checkState, composition, days, overUsual, OVER_USUAL, ownSeconds, toolName, usualOf, workingSeconds } from './pane-data.ts'
import type { Share } from './pane-data.ts'
import type { Tone } from './kit/colours'
import { footer, header, isRoomy as hasRoom, MARKS, SIGNS, tabs as kitTabs, tiles as kitTiles } from './kit/parts'
import type { Tile as KitTile } from './kit/parts'
import { apart, bar, beside, blank, cells, clip, fit, fromKit, heading, heads, titled, hotkey, padEnd, padStart, padTo, panel, panelRoom, spread, stacked, dense, tight, under, width, wrap } from './rows.ts'
import type { Press, Row, Segment } from './rows.ts'

/** The tabs in hotkey order. */
export const TABS: { id: PaneTab; full: string; hotkey: string }[] = [
  { id: 'overview', full: 'Overview', hotkey: '1' },
  { id: 'turns', full: 'Turns', hotkey: '2' },
  { id: 'commands', full: 'Commands', hotkey: '3' },
  { id: 'checks', full: 'Checks', hotkey: '4' },
  { id: 'told', full: 'Told Claude', hotkey: '5' },
  { id: 'history', full: 'History', hotkey: '6' },
  { id: 'settings', full: 'Settings', hotkey: '7' },
  { id: 'doctor', full: 'Doctor', hotkey: '8' },
]

// What the UI kit calls the colours the views use.
const SECOND = 'second'
const ACCENT = 'accent'
const OK = 'good'
const WARN = 'look'
const BAD = 'wrong'
// One tone per slice of a composition bar; none of them a status colour.
const SERIES: readonly Tone[] = ['accent', 'second', 'text']
const OTHER_HUE = 'quiet'

/** A clock time in the configured zone: hour and minute, with seconds when asked. */
export type Clock = (epoch: number, withSeconds?: boolean) => string

/** What `o` opens from the marked row: a turn on the Turns tab. */
export type Target = { turn: number }

export type Layout = {
  rows: Row[]
  /** how many rows of the open tab the marker can stand on */
  count: number
  /** what the marked row opens, when it opens anything */
  open?: Target
}

type Body = { rows: Row[]; targets: (Target | null)[] }

const fmt = (seconds: number) => formatDuration(seconds)
// A command's time from the memory: under a second is said so, not rounded to nothing.
const span = (ms: number) => (ms < 1000 ? '<1s' : formatDuration(ms / 1000))
// The cells between a list and the detail beside it.
const COLUMN_GAP = 4
// The most cells a line of prose runs to, however wide the pane.
const MEASURE = 96
const plural = (n: number, one: string, many = `${one}s`) => `${n} ${n === 1 ? one : many}`
const dimText = (key: string, text: string): Row => ({ key, segments: [{ text, dim: true }] })

/** A row the marker can stand on, `size` cells wide: it is lit when it does, and every other one of the rest is striped. */
function marked(key: string, isMarked: boolean, segments: Segment[], size: number, at = 0): Row {
  const row = padTo(segments, size)
  const first = row.findIndex(s => s.text.trim() !== '')
  if (isMarked) return { key, segments: row.map((s, i) => (s.press === undefined ? { ...s, bg: 'selected' as const, ...(i === first ? { color: ACCENT, bold: true, dim: false } : {}) } : s)), mark: true }
  return at % 2 === 1 ? { key, segments: row.map(s => ({ ...s, bg: 'stripe' as const })), stripe: true } : { key, segments: row }
}

// ---------------------------------------------------------------- header --

function titleRow(data: PaneData | null, columns: number): Row {
  const open = data?.turns[data.turns.length - 1]
  const isRunning = open?.how === 'running'
  const words =
    data === null || !data.hasSession ? 'no turns yet' : `${fmt(data.elapsed)} · ${isRunning && open !== undefined ? `turn ${open.n} running ${fmt(open.secs)}` : 'between turns'}`
  const context = [data?.project ?? '', words].filter(t => t !== '').join(' · ')
  const status = isRunning ? ({ state: 'fine', text: 'live' } as const) : ({ state: 'neutral', text: 'idle' } as const)
  return fromKit('title', header({ mark: MARKS.timestamps, name: 'timestamps', context, status }, columns))
}

// A tab's name where the full one does not fit: its first word.
const shortName = (full: string) => full.split(' ')[0] ?? full

function tabRow(view: PaneView, columns: number): Row {
  const active = Math.max(0, TABS.findIndex(tab => tab.id === view.tab))
  const named = (name: (full: string) => string) => TABS.map(tab => ({ label: name(tab.full), press: { id: `tab-${tab.id}`, label: name(tab.full) } satisfies Press, key: `tab-${tab.id}` }))
  // The names as long as they fit; where even the short ones do not, those around the open tab stay.
  const isWhole = named(full => full).reduce((sum, tab) => sum + cells(tab.label) + 3, -1) <= columns
  const row = fromKit('tabs', kitTabs<Press>(named(isWhole ? full => full : shortName), active, columns))
  // The digits are always there, drawn or not: a tab is one key away at any width.
  return { ...row, segments: [...row.segments, ...TABS.map(tab => hotkey(`key-${tab.id}`, tab.full, tab.hotkey))] }
}

function keysRow(view: PaneView, open: Target | undefined, columns: number, above = 0, below = 0): Row {
  const press = (id: string, label: string, key: string): { key: string; does: string; press: Press } => ({ key, does: label, press: { id, label, hotkey: key } })
  const acts = [
    ...(open !== undefined ? [press('open', 'open turn', 'o')] : []),
    ...(view.tab === 'turns' ? [press('order', view.isByTime ? 'as they happened' : 'longest first', 's')] : []),
    ...(view.tab === 'commands' ? [press('order', view.isByTime ? 'slowest first' : 'most time this session', 's')] : []),
    ...(view.tab === 'settings' ? [press('change', 'change', 'e'), press('type', 'type a value', 't'), press('default', 'default', 'd')] : []),
    press('reload', 'reload', 'r'),
  ]
  // What the room does not show, against the right edge: j and k reach it.
  const hiding = [above > 0 ? `↑ ${above} more` : '', below > 0 ? `↓ ${below} more` : ''].filter(t => t !== '').join('  ')
  const right: Segment[] = hiding === '' ? [] : [{ text: hiding, dim: true }]
  const room = columns - (hiding === '' ? 0 : cells(hiding) + 2)
  const row = fromKit('keys', footer<Press>([{ key: 'j k', does: 'move' }, ...acts, { key: '1-8', does: 'tabs' }], room))
  // A key without room for its words still works, out of sight.
  const drawn = new Set(row.segments.map(s => s.press?.id))
  const hidden = [press('down', 'down', 'j'), press('up', 'up', 'k'), ...acts].filter(a => !drawn.has(a.press.id)).map(a => hotkey(a.press.id, a.press.label, a.key))
  return { key: 'keys', wide: true, segments: [...(right.length === 0 ? row.segments : spread('', row.segments, right, columns).segments), ...hidden] }
}

// -------------------------------------------------------------- overview --

type Figure = { figure: string; label: string; color?: Tone }

/** The figures the pane leads with, four tiles that say the rest of them under their own. */
function tiles(data: PaneData, columns: number, isRoomy: boolean): Row[] {
  const count = (outcome: PaneCall['outcome']) => data.calls.filter(c => c.outcome === outcome).length
  const [stopped, failed] = [count('limit'), count('fail')]
  // Short enough for the narrowest tile: the tabs say which was which.
  const flags = stopped > 0 && failed > 0 ? `${stopped + failed} stopped/failed` : stopped > 0 ? `${stopped} stopped` : failed > 0 ? `${failed} failed` : 'none failed'
  const waited = data.claudeWaited
  const all: KitTile[] = [
    { label: 'session', figure: fmt(data.elapsed), remark: `${fmt(data.away)} away`, state: 'neutral' },
    { label: 'you waited', figure: fmt(data.waiting), remark: `in ${plural(data.turns.length, 'turn')}`, state: 'neutral' },
    { label: 'slow calls', figure: String(data.calls.length), remark: flags, state: failed > 0 ? 'wrong' : stopped > 0 ? 'look' : 'fine' },
    waited === null
      ? { label: 'over their usual', figure: String(overUsual(data).length), remark: 'of the slow calls', state: overUsual(data).length > 0 ? 'look' : 'fine' }
      : { label: 'Claude waited', figure: waitedFigure(waited), remark: isUntimed(waited) ? 'not measured' : 'on you', state: isUntimed(waited) ? 'neutral' : waited.waitedSecs > 0 ? 'look' : 'fine' },
  ]
  return kitTiles(all, columns, { roomy: isRoomy && columns >= 64 }).map((row, i) => fromKit(`tiles-${i}`, row))
}

type Slice = { name: string; ms: number; color?: Tone }

/** A composition's slices: the largest shares each in a colour, the rest of the listed calls as one, then what no call accounts for. */
function slices(shares: Share[], wholeMs: number): Slice[] {
  const top = shares.slice(0, SERIES.length)
  const out: Slice[] = top.map((s, i) => ({ name: s.name, ms: s.ms, color: SERIES[i] }))
  const other = shares.slice(top.length).reduce((sum, s) => sum + s.ms, 0)
  if (other > 0) out.push({ name: 'other listed calls', ms: other, color: OTHER_HUE })
  const listed = shares.reduce((sum, s) => sum + s.ms, 0)
  if (wholeMs > listed) out.push({ name: 'the rest', ms: wholeMs - listed })
  return out
}

// A share in whole percents; one too small for that is said so, not rounded to nothing.
const share = (ms: number, wholeMs: number) => (wholeMs <= 0 ? '' : ms > 0 && ms / wholeMs < 0.005 ? '<1%' : `${Math.round((ms / wholeMs) * 100)}%`)

/** The legend under a stacked bar: a row for each slice, its mark and name, then its time and share in columns. The time goes where room is short. */
function legend(key: string, parts: Slice[], wholeMs: number, columns: number, isCompact: boolean): Row[] {
  const nameW = Math.max(8, Math.min(isCompact ? 28 : 44, columns - 22, Math.max(0, ...parts.map(p => cells(p.name)))))
  return parts.map((p, i) => ({
    key: `${key}-${i}`,
    segments: clip(
      [
        p.color === undefined ? { text: '░  ', dim: true } : { text: '■  ', color: p.color },
        { text: padEnd(fit(p.name, nameW), nameW) },
        ...(isCompact ? [] : [{ text: padStart(span(p.ms), 11), bold: true }]),
        { text: padStart(share(p.ms, wholeMs), isCompact ? 5 : 8), dim: true },
      ],
      columns,
    ),
  }))
}

const LEGEND_GAP = 4

/** Rows of one width set out in as many columns as fit, for a room too short to give each its own line. */
function columnsOf(rows: Row[], columns: number): Row[] {
  const size = Math.max(0, ...rows.map(r => width(r.segments)))
  const across = Math.max(1, Math.floor((columns + LEGEND_GAP) / (size + LEGEND_GAP)))
  const out: Row[] = []
  for (let i = 0; i < rows.length; i += across) {
    const [first, ...others] = rows.slice(i, i + across)
    if (first !== undefined) out.push({ key: first.key, segments: others.reduce((all, r) => [...all, { text: ' '.repeat(LEGEND_GAP) }, ...r.segments], first.segments) })
  }
  return out
}

const HOW_WORDS: Record<PaneTurn['how'], string> = {
  stop: 'ended normally',
  interrupted: 'interrupted',
  error: 'ended in an error',
  running: 'running',
}

const CHECK_WORDS = { ok: 'passed', fail: 'failed', limit: 'was stopped at its limit' } as const

function checkRow(check: PaneCheck, now: number, nameW: number): Segment[] {
  const state = checkState(check)
  const color = state === 'fresh' ? OK : state === 'stale' ? WARN : BAD
  const glyph = SIGNS[state === 'fresh' ? 'fine' : state === 'stale' ? 'look' : 'wrong']
  const since =
    check.changed === null
      ? check.outcome === 'ok'
        ? ''
        : ' · not run since'
      : check.changed === 0
        ? check.outcome === 'ok'
          ? ' · nothing changed since'
          : ' · not run since'
        : ` · ${plural(check.changed, 'file')} changed since`
  return [
    { text: `${glyph}  `, color, bold: true },
    { text: padEnd(fit(check.key, nameW), nameW) },
    { text: `    ${CHECK_WORDS[check.outcome]} ${fmt(Math.max(0, now - check.at))} ago`, color: state === 'fresh' ? undefined : color },
    { text: since, dim: true },
  ]
}

function checksSummary(checks: readonly PaneCheck[]): string {
  const count = { fresh: 0, stale: 0, bad: 0 }
  for (const c of checks) count[checkState(c)] += 1
  const parts: string[] = []
  if (count.bad > 0) parts.push(`${count.bad} failed`)
  if (count.stale > 0) parts.push(`${count.stale} stale`)
  if (count.fresh > 0) parts.push(`${count.fresh} fresh`)
  return parts.join(' · ')
}

// Where every prompt went unmeasured the time is not known, which is not the
// same as none: a dash, as --session has it.
const isUntimed = (waited: PaneWaited): boolean => {
  const kinds = Object.values(waited.kinds)
  return kinds.every(k => k.asked === 0) && kinds.some(k => k.unmeasured > 0)
}

const waitedFigure = (waited: PaneWaited): string => (isUntimed(waited) ? '-' : fmt(waited.waitedSecs))

function waitedTile(waited: PaneWaited): Figure {
  const color = isUntimed(waited) ? undefined : waited.waitedSecs > 0 ? WARN : OK
  return { figure: waitedFigure(waited), label: 'Claude waited', color }
}

/**
 * What Claude waited on the person for: a row per kind that was asked, and
 * under the approvals what they were for. Empty when nothing was. No bars:
 * these are plain sums, and may come to more than the figure on the rule.
 */
function waiting(waited: PaneWaited, w: number): Row[] {
  const kinds = (['question', 'plan', 'approval'] as const)
    .map(name => ({ name, ...waited.kinds[name] }))
    .filter(k => k.asked + k.denied + k.unmeasured > 0)
  if (kinds.length === 0) return []
  const top = waited.labels.slice(0, 5)
  const [timeW, gap] = w >= 50 ? [10, 4] : [8, 2]
  // A label stands three cells further in than the name of its kind.
  const nameW = Math.max(8, Math.min(30, w - 33, Math.max(0, ...top.map(l => cells(toolName(l.label))))))
  // Counts too long for their row go on under themselves, each kept whole: a
  // count cut off says nothing.
  const line = (key: string, lead: string, name: string, size: number, time: string, counts: string[]): Row[] => {
    const head = `${lead}${padEnd(fit(name, size), size)}`
    const under = cells(head) + timeW + gap
    const parts: string[] = []
    for (const count of counts) {
      const joined = `${parts[parts.length - 1] ?? ''}, ${count}`
      if (parts.length > 0 && cells(joined) < w - under) parts[parts.length - 1] = joined
      else parts.push(count)
    }
    return parts.map((part, i) => ({
      key: i === 0 ? key : `${key}-${i}`,
      segments: clip(
        [...(i === 0 ? [{ text: head }, { text: padStart(time, timeW), bold: true }, { text: ' '.repeat(gap) }] : [{ text: ' '.repeat(under) }]), { text: `${part}${i < parts.length - 1 ? ',' : ''}`, dim: true }],
        w,
      ),
    }))
  }
  const rows: Row[] = [heading('waiting', 'Waiting on you', `${waitedFigure(waited)} Claude waited`, w), under('waiting')]
  for (const k of kinds) {
    const notes: string[] = []
    if (k.asked > 0) notes.push(`${k.asked} asked`)
    if (k.denied > 0) notes.push(`${k.denied} denied`)
    if (k.unmeasured > 0) notes.push(`${k.unmeasured} not measured`)
    rows.push(...line(`waiting-${k.name}`, '', `${k.name}s`, nameW + 3, k.asked > 0 ? fmt(k.secs) : '-', notes))
    if (k.name !== 'approval') continue
    top.forEach((l, i) => rows.push(...line(`waiting-label-${i}`, '   ', toolName(l.label), nameW, fmt(l.secs), [plural(l.asked, 'time')])))
    if (waited.labels.length > top.length) rows.push(dimText('waiting-more', `   +${waited.labels.length - top.length} more`))
  }
  rows.push(...apart('waiting-end'))
  return rows
}

const KIND_HUE: Record<string, Tone | undefined> = { stopped: WARN, checks: WARN, raised: ACCENT, slow: undefined }

/** The headline figures as one line, as many as fit, for a room too short to spend four rows on a frame. */
function figuresLine(all: Figure[], columns: number): Row {
  let shown = all
  const need = (list: Figure[]) => list.reduce((sum, t) => sum + cells(`${t.figure} ${t.label}`), 0) + 3 * (list.length - 1)
  while (shown.length > 1 && need(shown) > columns) shown = shown.slice(0, -1)
  const segments: Segment[] = []
  shown.forEach((t, i) => {
    if (i > 0) segments.push({ text: ' · ', dim: true })
    segments.push({ text: t.figure, color: t.color, bold: true }, { text: ` ${t.label}` })
  })
  return { key: 'figures', segments: clip(segments, columns) }
}

function overview(data: PaneData, view: PaneView, w: number, clock: Clock, isCompact: boolean, isRoomy: boolean): Body {
  const body: Body = { rows: [], targets: [] }
  const pick = (target: Target | null) => body.targets.push(target) - 1 === view.marker
  const working = workingSeconds(data)
  const stopped = data.calls.filter(c => c.outcome === 'limit').length
  const failed = data.calls.filter(c => c.outcome === 'fail').length
  // A short room has one line for the figures.
  const figures: Figure[] = [
    { figure: fmt(data.elapsed), label: 'session' },
    { figure: String(data.turns.length), label: 'turns' },
    { figure: fmt(data.waiting), label: 'you waited' },
    { figure: fmt(data.away), label: 'away' },
    { figure: String(data.calls.length), label: 'slow calls' },
    { figure: String(stopped), label: 'stopped', color: stopped > 0 ? WARN : OK },
    { figure: String(failed), label: 'failed', color: failed > 0 ? BAD : OK },
    // The other direction from 'you waited': the person kept Claude waiting.
    // Last, so it is the first to go when room is short: 'Waiting on you' repeats it.
    ...(data.claudeWaited === null ? [] : [waitedTile(data.claudeWaited)]),
  ]
  body.rows.push(...(isCompact ? [figuresLine(figures, w)] : tiles(data, w + 2 * reachOf(isRoomy), isRoomy)), ...apart('tiles'))

  body.rows.push(heading('went', 'Where the time went', working > 0 ? `${fmt(working)} working` : '', w), under('went'))
  if (working <= 0) body.rows.push(dimText('went-none', 'No turn has finished yet.'))
  else {
    const beside = besideSeconds(data.calls)
    // Calls that ran side by side can add up to more than the turns: the shares are of the bar.
    const whole = Math.max(working * 1000, composition(data.calls).reduce((sum, c) => sum + c.ms, 0))
    const parts = slices(composition(data.calls), whole)
    body.rows.push({ key: 'went-bar', segments: stacked(parts.map(p => ({ value: p.ms, color: p.color })), w) }, blank('gap-went-bar'))
    const said = legend('went-legend', parts, whole, w, isCompact)
    body.rows.push(...(isCompact ? columnsOf(said, w) : said))
    if (beside > 0 && !isCompact) body.rows.push(blank('gap-went-beside'), dimText('went-beside', fit(`Subagents ran ${fmt(beside)} of calls alongside this.`, w)))
  }
  body.rows.push(...apart('went-end'))

  const over = overUsual(data)
  body.rows.push(heading('over', 'Over their usual', over.length > 0 ? plural(over.length, 'call') : '', w), under('over'))
  if (over.length === 0) body.rows.push(dimText('over-none', 'No call ran well over its usual time.'))
  else {
    const top = over.slice(0, 5)
    const nameW = Math.min(30, Math.max(...top.map(o => cells(callName(o.call)))))
    const most = Math.max(...top.map(o => o.ratio))
    // The bar gives way to the words either side of it.
    const barW = Math.max(4, Math.min(14, w - nameW - 46))
    top.forEach((o, i) => {
      const left: Segment[] = [
        { text: padEnd(fit(callName(o.call), nameW), nameW) },
        { text: padStart(fmt(o.call.ms / 1000), 10), bold: true },
        { text: '    ' },
        ...bar(o.ratio / most, barW, WARN),
        { text: `    ${o.ratio.toFixed(1)}× usual ${fmt(o.usual)}`, color: WARN },
      ]
      const turn = o.turn === undefined ? '' : `turn ${o.turn}`
      const isMarked = pick(o.turn === undefined ? null : { turn: o.turn })
      body.rows.push(marked(`over-${i}`, isMarked, spread('', left, [{ text: turn, dim: true }], w).segments, w, i))
    })
  }
  body.rows.push(...apart('over-end'))

  const byTurn = callsByTurn(data)
  const longest = [...data.turns].sort((a, b) => b.secs - a.secs).slice(0, 5)
  body.rows.push(heading('longest', 'Longest turns', data.turns.length > 0 ? plural(data.turns.length, 'turn') : '', w), under('longest'))
  if (longest.length === 0) body.rows.push(dimText('longest-none', 'No turns recorded yet.'))
  else {
    const most = Math.max(1, ...longest.map(t => t.secs))
    longest.forEach((t, i) => {
      const listed = ownSeconds(byTurn.get(t.n) ?? [])
      const left: Segment[] = [
        { text: padEnd(`#${t.n}`, 7) },
        { text: clock(t.start), dim: true },
        { text: padStart(fmt(t.secs), 11), bold: true },
        { text: '    ' },
        ...bar(t.secs / most, Math.max(4, Math.min(24, w - 48)), t.how === 'running' ? ACCENT : SECOND),
      ]
      const note = t.how === 'running' ? 'running' : listed > 0 ? `${fmt(listed)} in calls` : ''
      body.rows.push(marked(`longest-${t.n}`, pick({ turn: t.n }), spread('', left, [{ text: note, dim: true }], w).segments, w, i))
    })
  }
  body.rows.push(...apart('longest-end'))

  // Below the rows the marker stands on: above them it would push the first
  // out of a short room, and the page would open scrolled past its figures.
  if (data.claudeWaited !== null) body.rows.push(...waiting(data.claudeWaited, w))

  body.rows.push(heading('checks', 'Checks', checksSummary(data.checks), w), under('checks'))
  if (data.checks.length === 0) body.rows.push(dimText('checks-none', 'No check has run yet: a command with test, lint, check or build in it.'))
  else {
    const newest = [...data.checks].sort((a, b) => b.at - a.at).slice(0, 4)
    const nameW = Math.min(30, Math.max(...newest.map(c => cells(c.key))))
    newest.forEach((c, i) => body.rows.push({ key: `checks-${i}`, segments: clip(checkRow(c, data.now, nameW), w) }))
  }
  body.rows.push(...apart('checks-end'))

  body.rows.push(heading('told', 'Told Claude', data.told.length > 0 ? plural(data.told.length, 'note') : '', w), under('told'))
  if (data.told.length === 0) body.rows.push(dimText('told-none', 'Nothing yet this session.'))
  else {
    const lead = 5 + 4 + 11
    ;[...data.told]
      .sort((a, b) => b.at - a.at)
      .slice(0, 3)
      .forEach((n, i) => {
        // Two lines of a long note, under one another; the Told Claude tab has it whole.
        const all = wrap(n.text, Math.max(12, w - lead))
        const lines = all.length > 2 ? [all[0]!, fit(all.slice(1).join(' '), Math.max(12, w - lead))] : all
        lines.forEach((line, j) =>
          body.rows.push({
            key: `told-${i}-${j}`,
            segments: clip(j === 0 ? [{ text: `${clock(n.at)}    `, dim: true }, { text: padEnd(n.kind, 11), color: KIND_HUE[n.kind] }, { text: line }] : [{ text: ' '.repeat(lead) }, { text: line }], w),
          }),
        )
      })
  }
  return body
}

// ----------------------------------------------------------------- turns --

/** The turns in the order the list shows them. */
export function turnOrder(data: PaneData, isByTime: boolean): PaneTurn[] {
  return isByTime ? [...data.turns].sort((a, b) => b.secs - a.secs) : data.turns
}

/** A list's window around the marker: where it starts, and how many rows it shows. */
function windowOf(length: number, marker: number, room: number): { start: number; shown: number } {
  const shown = Math.max(1, Math.min(length, room))
  const start = Math.max(0, Math.min(length - shown, marker - Math.floor(shown / 2)))
  return { start, shown }
}

const more = (key: string, n: number, arrow: string): Row => dimText(key, `${arrow} ${n} more`)

function callFlags(call: PaneCall, usual: Map<string, number>): Segment[] {
  if (call.outcome === 'limit') return [{ text: `    ${SIGNS.look} stopped at its limit`, color: WARN }]
  if (call.outcome === 'fail') return [{ text: `    ${SIGNS.wrong} failed`, color: BAD }]
  const u = call.key === null ? undefined : usual.get(call.key)
  if (u === undefined || u < 1) return []
  const ratio = call.ms / 1000 / u
  return ratio >= OVER_USUAL ? [{ text: `    ▲ ${ratio.toFixed(1)}× usual ${fmt(u)}`, color: WARN }] : [{ text: `    usually ${fmt(u)}`, dim: true }]
}

function turnDetail(turn: PaneTurn, calls: PaneCall[], usual: Map<string, number>, w: number, clock: Clock): Row[] {
  const until = turn.how === 'running' ? 'now' : clock(turn.start + turn.secs)
  const rows: Row[] = [titled('detail', `#${turn.n} · ${clock(turn.start)} → ${until}`, HOW_WORDS[turn.how], w), under('detail')]
  const listed = ownSeconds(calls)
  const beside = besideSeconds(calls)
  const own = calls.filter(c => !c.isSubagent).length
  const rest = turn.secs - listed
  const figures = (key: string, time: number, words: string, isBold = false) =>
    rows.push({ key, segments: clip([{ text: padEnd(fmt(time), 11), bold: isBold, dim: !isBold }, { text: words, dim: true }], w) })
  figures('detail-figures', turn.secs, 'in all', true)
  if (own > 0) figures('detail-listed', listed, `in ${plural(own, 'listed call')}`)
  if (beside > 0) figures('detail-beside', beside, `in ${plural(calls.length - own, 'call')} of subagents, alongside`)
  if (calls.length === 0) {
    rows.push(blank('gap-detail-none'), dimText('detail-none', 'No call of five seconds or more in this turn.'))
    return rows
  }
  const parts = slices(composition(calls), Math.max(turn.secs, listed) * 1000)
  const hue = new Map(parts.map(p => [p.name, p.color]))
  rows.push(blank('gap-detail-figures'), { key: 'detail-bar', segments: stacked(parts.map(p => ({ value: p.ms, color: p.color })), w) }, blank('gap-detail-bar'))
  // In the order they ran: a call's start is its end less its length.
  const ran = [...calls].sort((a, b) => a.at - a.ms / 1000 - (b.at - b.ms / 1000))
  ran.forEach((call, i) => {
    const name = callName(call)
    const color = hue.get(name)
    // The name gives way to what is said about the call.
    const flags = callFlags(call, usual)
    const nameW = Math.max(8, w - 25 - width(flags))
    rows.push({
      key: `detail-call-${i}`,
      segments: clip(
        [
          { text: clock(Math.floor(call.at - call.ms / 1000), true), dim: true },
          { text: padStart(fmt(call.ms / 1000), 10), bold: true },
          { text: '    ' },
          color === undefined || color === OTHER_HUE ? { text: '·  ', dim: true } : { text: '■  ', color },
          { text: fit(name, nameW) },
          ...flags,
        ],
        w,
      ),
    })
  })
  // Calls that ran side by side add up to more than the turn; a running turn's remainder is still moving.
  if (rest >= 1 && turn.how !== 'running') {
    rows.push(blank('gap-detail-rest'))
    // Wrapped under its own text where the detail is narrow: it is the one place
    // that says what the remainder holds.
    // Under the calls' own columns, or close to the edge where those leave no room for words.
    const [before, size] = w >= 40 ? [8, 10] : [0, 6]
    const lead = before + size + (w >= 40 ? 7 : 5)
    wrap('thinking, writing, waiting on you, calls under 5s', Math.max(8, w - lead)).forEach((part, i) => {
      const mark = w >= 40 ? '    ░  ' : '  ░  '
      const segments = i === 0 ? [{ text: ' '.repeat(before) }, { text: padStart(fmt(rest), size), dim: true }, { text: `${mark}${part}`, dim: true }] : [{ text: `${' '.repeat(lead)}${part}`, dim: true }]
      rows.push({ key: i === 0 ? 'detail-rest' : `detail-rest-${i}`, segments: clip(segments, w) })
    })
  }
  return rows
}

function turnFlags(turn: PaneTurn, calls: PaneCall[], usual: Map<string, number>): Segment[] {
  if (turn.how === 'running') return [{ text: 'running', color: ACCENT }]
  if (turn.how === 'interrupted') return [{ text: 'interrupted', color: WARN }]
  if (turn.how === 'error') return [{ text: 'error', color: BAD }]
  const over = calls.filter(c => c.outcome === 'ok' && c.key !== null && (usual.get(c.key) ?? 0) >= 1 && c.ms / 1000 / (usual.get(c.key) ?? 1) >= OVER_USUAL).length
  const stopped = calls.filter(c => c.outcome === 'limit').length
  const failed = calls.filter(c => c.outcome === 'fail').length
  const out: Segment[] = []
  if (over + stopped > 0) out.push({ text: `${SIGNS.look}${over + stopped} `, color: WARN })
  if (failed > 0) out.push({ text: `${SIGNS.wrong}${failed} `, color: BAD })
  return out
}

/**
 * A list and the marked row's detail in a panel: side by side where there is
 * room, the panel ending at the pane's margin, else one above the other.
 */
function split(list: Row[], detailOf: (w: number) => Row[], listW: number, w: number, isWide: boolean, isRoomy: boolean): Row[] {
  const size = isWide ? w - listW - COLUMN_GAP + reachOf(isRoomy) : w + 2 * reachOf(isRoomy)
  const rows = detailOf(panelRoom(size, isRoomy))
  const detail = panel('detail', isRoomy ? rows : tight(rows), size, isRoomy)
  return isWide ? beside(list, detail, listW, COLUMN_GAP) : [...list, ...apart('split'), ...detail]
}

function turns(data: PaneData, view: PaneView, w: number, room: number, clock: Clock, isRoomy: boolean): Body {
  const order = turnOrder(data, view.isByTime)
  if (order.length === 0) {
    return { rows: [heading('turns', 'Turns', '', w), under('turns'), dimText('turns-none', 'No turns recorded yet in this session.')], targets: [] }
  }
  const isWide = w >= 100
  const listW = isWide ? Math.min(60, Math.floor(w * 0.46)) : w
  const byTurn = callsByTurn(data)
  const usual = usualOf(data)
  const most = Math.max(1, ...order.map(t => t.secs))
  const barW = Math.max(0, listW - 50)
  const list: Row[] = [
    heading('turns', 'Turns', `${order.length} · ${view.isByTime ? 'longest first' : 'as they happened'}`, listW),
    under('turns'),
    heads('turns-head', `${padEnd('#', 7)}${padEnd('start', 5)}${padStart('took', 10)}${' '.repeat(barW >= 4 ? barW + 4 : 0)}${padStart('in calls', 12)}   flags`),
  ]
  // A stacked pane gives the list about half its rows; side by side it has them all.
  const listRoom = Math.max(3, (isWide ? room : Math.floor(room / 2)) - 5)
  const marker = Math.min(view.marker, order.length - 1)
  const win = windowOf(order.length, marker, listRoom)
  if (win.start > 0) list.push(more('turns-above', win.start, '↑'))
  order.slice(win.start, win.start + win.shown).forEach((t, i) => {
    const calls = byTurn.get(t.n) ?? []
    const listed = ownSeconds(calls)
    list.push(
      marked(
        `turn-${t.n}`,
        win.start + i === marker,
        [
          { text: padEnd(`#${t.n}`, 7) },
          { text: padEnd(clock(t.start), 5), dim: true },
          { text: padStart(fmt(t.secs), 10), bold: true },
          ...(barW >= 4 ? [{ text: '    ' }, ...bar(t.secs / most, barW, t.how === 'running' ? ACCENT : SECOND)] : []),
          { text: padStart(listed > 0 ? fmt(listed) : '', 12), dim: true },
          { text: '   ' },
          ...turnFlags(t, calls, usual),
        ],
        listW,
        i,
      ),
    )
  })
  const below = order.length - win.start - win.shown
  if (below > 0) list.push(more('turns-below', below, '↓'))
  const chosen = order[marker]
  const detailOf = (room: number) => (chosen === undefined ? [] : turnDetail(chosen, byTurn.get(chosen.n) ?? [], usual, room, clock))
  return { rows: split(list, detailOf, listW, w, isWide, isRoomy), targets: order.map(() => null) }
}

// -------------------------------------------------------------- commands --

function commandOrder(data: PaneData, isByTime: boolean): PaneCommand[] {
  if (!isByTime) return data.commands
  const spent = new Map<string, number>()
  for (const c of data.calls) if (c.key !== null) spent.set(c.key, (spent.get(c.key) ?? 0) + c.ms)
  return [...data.commands].sort((a, b) => (spent.get(b.key) ?? 0) - (spent.get(a.key) ?? 0) || b.medianMs - a.medianMs)
}

function commandDetail(data: PaneData, command: PaneCommand, w: number, clock: Clock): Row[] {
  const rows: Row[] = [titled('detail', command.key, '', w), under('detail')]
  const line = (key: string, segments: Segment[]) => rows.push({ key, segments: clip(segments, w) })
  if (command.runs >= 3) line('cmd-usual', [{ text: `usually ${span(command.medianMs)}`, bold: true }, { text: `    over ${plural(command.runs, 'finished run')}`, dim: true }])
  else if (command.runs > 0) line('cmd-usual', [{ text: `${plural(command.runs, 'finished run')}`, bold: true }, { text: '    too few for a usual time', dim: true }])
  else line('cmd-usual', [{ text: 'never seen to finish', bold: true }])
  if (command.runs > 0) line('cmd-range', [{ text: `longest ${span(command.maxMs)}    last ${span(command.lastMs)}`, dim: true }])
  if (command.stopped + command.failed > 0) rows.push(blank('gap-cmd-flags'))
  if (command.stopped > 0) line('cmd-stopped', [{ text: `${SIGNS.look} stopped at its limit ${plural(command.stopped, 'time')}, last at ${fmt(command.limitMs / 1000)}`, color: WARN }])
  if (command.failed > 0) line('cmd-failed', [{ text: `${SIGNS.wrong} ${plural(command.failed, 'run')} failed`, color: BAD }])
  rows.push(blank('gap-cmd'), heading('cmd-session', 'This session', '', w), under('cmd-session'))
  const mine = data.calls.filter(c => c.key === command.key)
  if (mine.length === 0) rows.push(dimText('cmd-none', 'Not run for five seconds or more in this session.'))
  const byTurn = callsByTurn(data)
  const usual = usualOf(data)
  mine.forEach((call, i) => {
    const turn = [...byTurn.entries()].find(([, calls]) => calls.includes(call))?.[0]
    line(`cmd-call-${i}`, [
      { text: clock(Math.floor(call.at - call.ms / 1000), true), dim: true },
      { text: padStart(fmt(call.ms / 1000), 10), bold: true },
      { text: turn === undefined ? '' : `    turn ${turn}`, dim: true },
      ...callFlags(call, usual),
    ])
  })
  return rows
}

// The approvals of this project, under the commands: the time in a label's
// row is the person's, not the command's.
function approvals(data: PaneData, w: number): Row[] {
  if (data.approvals.length === 0) return []
  const top = data.approvals.slice(0, 10)
  // Room beside the figures for the header's words and for what was denied:
  // the columns close up before either is cut.
  const [colW, gap] = w >= 50 ? [9, 4] : [8, 2]
  const nameW = Math.max(9, Math.min(30, w - 7 - 2 * colW - gap - 9, Math.max(...top.map(a => cells(toolName(a.label))))))
  // Said as the Commands rule says its order; bash sends them in that order.
  const note = `${data.approvals.length} · most waiting first`
  const rows: Row[] = [
    ...apart('approvals-above'),
    heading('approvals', 'Approvals', note, w),
    under('approvals'),
    heads('approvals-head', fit(`${padEnd('asked for', nameW)}${padStart('asked', 7)}${padStart('typical', colW)}${padStart('longest', colW)}`, w)),
  ]
  top.forEach((a, i) =>
    rows.push({
      key: `approval-${i}`,
      segments: clip(
        [
          { text: padEnd(fit(toolName(a.label), nameW), nameW) },
          { text: padStart(String(a.asked), 7), dim: true },
          { text: padStart(span(a.typicalMs), colW), bold: true },
          { text: padStart(span(a.longestMs), colW), dim: true },
          ...(a.denied > 0 ? [{ text: `${' '.repeat(gap)}${a.denied} denied`, color: WARN } satisfies Segment] : []),
        ],
        w,
      ),
    }),
  )
  if (data.approvals.length > top.length) rows.push(dimText('approvals-more', `+${data.approvals.length - top.length} more`))
  return rows
}

function commands(data: PaneData, view: PaneView, w: number, room: number, clock: Clock, isRoomy: boolean): Body {
  const order = commandOrder(data, view.isByTime)
  const head = heading('commands', 'Commands', data.project === null ? '' : `${order.length} remembered in ${data.project}`, w)
  if (order.length === 0) {
    const why = data.project === null ? 'This directory is not in a project, so nothing is remembered here.' : 'Nothing remembered for this project yet.'
    return { rows: [head, under('commands'), dimText('commands-none', why), ...approvals(data, w)], targets: [] }
  }
  const isWide = w >= 100
  const listW = isWide ? Math.min(64, Math.floor(w * 0.5)) : w
  const nameW = Math.max(10, Math.min(30, listW - 34))
  // The name, three figures, a gap either side of the bar, and room for both flags.
  const barW = Math.max(0, listW - nameW - 38)
  const most = Math.max(1, ...order.map(c => c.medianMs))
  const list: Row[] = [
    heading('commands', 'Commands', `${order.length} · ${view.isByTime ? 'most time this session' : 'slowest first'}`, listW),
    under('commands'),
    heads('commands-head', `${padEnd('command', nameW)}${padStart('runs', 6)}${padStart('usual', 9)}${padStart('longest', 9)}${' '.repeat(barW >= 4 ? barW + 4 : 0)}   flags`),
  ]
  const listRoom = Math.max(3, (isWide ? room : Math.floor(room / 2)) - 5)
  const marker = Math.min(view.marker, order.length - 1)
  const win = windowOf(order.length, marker, listRoom)
  if (win.start > 0) list.push(more('commands-above', win.start, '↑'))
  order.slice(win.start, win.start + win.shown).forEach((c, i) => {
    const flags: Segment[] = []
    if (c.stopped > 0) flags.push({ text: `${SIGNS.look}${c.stopped} `, color: WARN })
    if (c.failed > 0) flags.push({ text: `${SIGNS.wrong}${c.failed} `, color: BAD })
    list.push(
      marked(
        `command-${win.start + i}`,
        win.start + i === marker,
        [
          { text: padEnd(fit(c.key, nameW), nameW) },
          { text: padStart(String(c.runs), 6), dim: true },
          { text: padStart(c.runs >= 3 ? span(c.medianMs) : '', 9), bold: true },
          { text: padStart(c.runs > 0 ? span(c.maxMs) : '', 9), dim: true },
          ...(barW >= 4 ? [{ text: '    ' }, ...bar(c.medianMs / most, barW, SECOND)] : []),
          { text: '   ' },
          ...flags,
        ],
        listW,
        i,
      ),
    )
  })
  const below = order.length - win.start - win.shown
  if (below > 0) list.push(more('commands-below', below, '↓'))
  const chosen = order[marker]
  const detailOf = (room: number) => (chosen === undefined ? [] : commandDetail(data, chosen, room, clock))
  return { rows: [...split(list, detailOf, listW, w, isWide, isRoomy), ...approvals(data, w)], targets: order.map(() => null) }
}

// ---------------------------------------------------------------- checks --

function checks(data: PaneData, view: PaneView, w: number): Body {
  const rows: Row[] = [heading('checks', 'Checks', checksSummary(data.checks), w), under('checks')]
  const newest = [...data.checks].sort((a, b) => b.at - a.at)
  if (newest.length === 0) rows.push(dimText('checks-none', 'No check has run in this session yet.'))
  else {
    const nameW = Math.min(36, Math.max(...newest.map(c => cells(c.key))))
    newest.forEach((c, i) => rows.push(marked(`check-${i}`, i === Math.min(view.marker, newest.length - 1), checkRow(c, data.now, nameW), w, i)))
  }
  rows.push(...apart('checks-note'))
  const note =
    'A check is a command with a word such as test, lint, check or build in it. "Changed since" counts the files in the work tree that are newer than the end of that run, whoever edited them.'
  wrap(note, Math.max(10, Math.min(MEASURE, w))).forEach((line, i) => rows.push(dimText(`checks-note-${i}`, line)))
  return { rows, targets: newest.map(() => null) }
}

// ------------------------------------------------------------------ told --

function told(data: PaneData, view: PaneView, w: number, room: number, clock: Clock): Body {
  const notes = [...data.told].sort((a, b) => b.at - a.at)
  const rows: Row[] = [heading('told', 'Told Claude', notes.length > 0 ? `${plural(notes.length, 'note')} · newest first` : '', w), under('told')]
  if (notes.length === 0) {
    rows.push(dimText('told-none', 'Nothing has been said to Claude about time in this session yet.'))
    return { rows, targets: [] }
  }
  const marker = Math.min(view.marker, notes.length - 1)
  const lead = 8 + 4 + 11
  const textW = Math.max(12, w - lead)
  // Notes are of uneven height: start a little above the marker and stop where the room ends.
  const start = Math.max(0, marker - 2)
  if (start > 0) rows.push(more('told-above', start, '↑'))
  let used = rows.length
  let shown = start
  for (let i = start; i < notes.length; i++) {
    const n = notes[i]!
    const lines = wrap(n.text, textW)
    if (i > marker && used + lines.length > room - 1) break
    lines.forEach((line, j) => {
      const segments: Segment[] =
        j === 0
          ? [{ text: clock(n.at, true), dim: true }, { text: '    ' }, { text: padEnd(n.kind, 11), color: KIND_HUE[n.kind], bold: true }, { text: line }]
          : [{ text: ' '.repeat(lead) }, { text: line }]
      rows.push(marked(`told-${i}-${j}`, j === 0 && i === marker, segments, w))
    })
    used += lines.length
    shown = i + 1
  }
  if (shown < notes.length) rows.push(more('told-below', notes.length - shown, '↓'))
  return { rows, targets: notes.map(() => null) }
}

// --------------------------------------------------------------- history --

const WEEKDAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']

/** `2026-11-15` as `Sun 15 Nov`; anything else as it came. */
export function dayLabel(date: string): string {
  const [y, m, d] = date.split('-').map(Number)
  if (y === undefined || m === undefined || d === undefined || !Number.isInteger(y) || !Number.isInteger(m) || !Number.isInteger(d)) return date
  const day = new Date(Date.UTC(y, m - 1, d)).getUTCDay()
  return `${WEEKDAYS[day] ?? ''} ${String(d).padStart(2, ' ')} ${MONTHS[m - 1] ?? ''}`
}

function history(data: PaneData, view: PaneView, w: number, room: number): Body {
  const all = days(data.history)
  const total = data.history.reduce((sum, s) => sum + s.secs, 0)
  const rows: Row[] = [heading('history', 'Past sessions', all.length > 0 ? `${plural(data.history.length, 'session')} · ${fmt(total)}` : '', w), under('history')]
  if (all.length === 0) {
    rows.push(dimText('history-none', 'No finished session recorded yet.'))
    return { rows, targets: [] }
  }
  const projects = new Map<string, { sessions: number; secs: number }>()
  for (const s of data.history) {
    if (s.project === null) continue
    const p = projects.get(s.project) ?? { sessions: 0, secs: 0 }
    p.sessions += 1
    p.secs += s.secs
    projects.set(s.project, p)
  }
  const topProjects = [...projects.entries()].sort((a, b) => b[1].secs - a[1].secs).slice(0, 6)
  const projectRows = topProjects.length === 0 ? 0 : topProjects.length + 4
  const marker = Math.min(view.marker, all.length - 1)
  const win = windowOf(all.length, marker, Math.max(3, room - 4 - projectRows))
  const most = Math.max(1, ...all.map(d => d.secs))
  const barW = Math.max(0, Math.min(28, w - 64))
  rows.push(heads('history-head', `${padEnd('day', 11)}${padStart('sessions', 10)}${padStart('time', 11)}${' '.repeat(barW >= 4 ? barW + 4 : 0)}${padStart('you waited', 19)}${padStart('turns', 9)}`))
  if (win.start > 0) rows.push(more('history-above', win.start, '↑'))
  all.slice(win.start, win.start + win.shown).forEach((d, i) => {
    const pct = d.secs > 0 ? `${Math.round((d.waited / d.secs) * 100)}%` : ''
    rows.push(
      marked(
        `day-${d.date}`,
        win.start + i === marker,
        [
          { text: padEnd(dayLabel(d.date), 11) },
          { text: padStart(String(d.sessions), 10), dim: true },
          { text: padStart(fmt(d.secs), 11), bold: true },
          ...(barW >= 4 ? [{ text: '    ' }, ...bar(d.secs / most, barW, SECOND)] : []),
          { text: padStart(fmt(d.waited), 13) },
          { text: padStart(pct, 6), dim: true },
          { text: padStart(String(d.turns), 9), dim: true },
        ],
        w,
        i,
      ),
    )
  })
  const below = all.length - win.start - win.shown
  if (below > 0) rows.push(more('history-below', below, '↓'))
  if (topProjects.length > 0) {
    rows.push(...apart('projects'), heading('projects', 'By project', '', w), under('projects-head'))
    const nameW = Math.min(30, Math.max(...topProjects.map(([name]) => cells(name))))
    const top = Math.max(1, ...topProjects.map(([, p]) => p.secs))
    topProjects.forEach(([name, p], i) =>
      rows.push({
        key: `project-${i}`,
        segments: clip(
          [
            { text: padEnd(fit(name, nameW), nameW) },
            { text: padStart(plural(p.sessions, 'session'), 14), dim: true },
            { text: padStart(fmt(p.secs), 11), bold: true },
            { text: '    ' },
            ...bar(p.secs / top, Math.max(4, Math.min(28, w - nameW - 30)), SECOND),
          ],
          w,
        ),
      }),
    )
  }
  return { rows, targets: all.map(() => null) }
}

// -------------------------------------------------------------- settings --

/** A setting's value as the list shows it: an empty one by the word that means it. */
function shownValue(setting: PaneSetting): Segment {
  if (setting.value === '') return { text: setting.empty ?? 'empty', dim: true }
  if (setting.kind === 'toggle') {
    const isOn = setting.value === 'on' || setting.value === 'true'
    return isOn ? { text: setting.value, color: OK, bold: true } : { text: setting.value, dim: true }
  }
  return { text: setting.value, color: ACCENT }
}

function settingDetail(data: PaneData, setting: PaneSetting, w: number): Row[] {
  const rows: Row[] = [heading('detail', setting.key, '', w), under('detail')]
  wrap(setting.describes === '' ? 'No description.' : `${setting.describes[0]?.toUpperCase() ?? ''}${setting.describes.slice(1)}.`, Math.max(10, Math.min(MEASURE, w))).forEach((line, i) =>
    rows.push({ key: `setting-says-${i}`, segments: [{ text: line }] }),
  )
  rows.push(blank('gap-setting'))
  const fact = (key: string, label: string, value: string, color?: Tone) =>
    wrap(value, Math.max(8, w - 12)).forEach((line, i) =>
      rows.push({ key: `${key}-${i}`, segments: clip([{ text: padEnd(i === 0 ? label : '', 12), dim: true }, { text: line, color }], w) }),
    )
  if (setting.values.length > 0) fact('setting-accepts', 'accepts', setting.values.map(v => (v === '' ? (setting.empty ?? 'empty') : v)).join(', '))
  else fact('setting-accepts', 'accepts', setting.empty === null ? 'a value you type' : `a value you type, or ${setting.empty}`)
  fact('setting-default', 'default', setting.def === '' ? (setting.empty ?? 'empty') : setting.def)
  fact('setting-flag', 'by hand', `setup.sh --only --${setting.flag}=VALUE`)
  if (setting.isPinned) {
    rows.push(blank('gap-setting-pinned'))
    wrap(`${SIGNS.look} ${data.projectConfig ?? 'A project config'} sets this, and a project's config wins: a change to your own does nothing in this project.`, Math.max(10, Math.min(MEASURE, w))).forEach((line, i) =>
      rows.push({ key: `setting-pinned-${i}`, segments: [{ text: line, color: WARN }] }),
    )
  }
  return rows
}

function settings(data: PaneData, view: PaneView, w: number, room: number, isRoomy: boolean): Body {
  const all = data.settings
  if (all.length === 0) {
    return { rows: [heading('settings', 'Settings', '', w), under('settings'), dimText('settings-none', 'The settings could not be read.')], targets: [] }
  }
  const isWide = w >= 100
  const listW = isWide ? Math.min(56, Math.floor(w * 0.5)) : w
  const marker = Math.min(view.marker, all.length - 1)
  const list: Row[] = [heading('settings', 'Settings', fit(data.configFile ?? '', Math.max(0, listW - 20)), listW)]
  // What the last change came to, where the eye already is.
  if (view.note !== null) {
    list.push(blank('gap-settings-note'))
    wrap(view.note, Math.max(10, listW)).forEach((line, i) => list.push({ key: `settings-note-${i}`, segments: [{ text: line, color: ACCENT }] }))
  }
  list.push(under('settings'))
  // Stacked, the detail under the list is about a dozen rows; the list has the rest.
  const listRoom = Math.max(3, (isWide ? room : Math.max(Math.floor(room / 2), room - 12)) - list.length - 2)
  const win = windowOf(all.length, marker, listRoom)
  if (win.start > 0) list.push(more('settings-above', win.start, '↑'))
  all.slice(win.start, win.start + win.shown).forEach((setting, i) => {
    const isMarked = win.start + i === marker
    const state: Segment[] = []
    if (setting.isPinned) state.push({ text: `   ${SIGNS.look} project`, color: WARN })
    else if (setting.value !== setting.def) state.push({ text: '   changed', dim: true })
    const valueW = Math.max(8, listW - 18 - 12)
    // The marked setting being typed shows a field where its value stands.
    const value: Segment =
      isMarked && view.editing === setting.key
        ? { text: ' '.repeat(valueW), field: { id: 'value', value: setting.value, placeholder: setting.empty ?? 'value' } }
        : { ...shownValue(setting), text: padEnd(fit(shownValue(setting).text, valueW), valueW) }
    list.push(marked(`setting-${setting.key}`, isMarked, [{ text: padEnd(setting.key, 18) }, value, ...state], listW, i))
  })
  const below = all.length - win.start - win.shown
  if (below > 0) list.push(more('settings-below', below, '↓'))
  const chosen = all[marker]
  const detailOf = (room: number) => (chosen === undefined ? [] : settingDetail(data, chosen, room))
  return { rows: split(list, detailOf, listW, w, isWide, isRoomy), targets: all.map(() => null) }
}

// ---------------------------------------------------------------- doctor --

function doctor(data: PaneData, w: number): Body {
  const shown = data.doctor.filter((line, i) => !(i === 0 && /doctor$/i.test(line.trim())))
  const verdict = [...shown].reverse().find(l => l.trim() !== '') ?? ''
  const isClean = verdict === 'No problems found.'
  const rows: Row[] = [heading('doctor', 'Doctor', isClean ? 'no problems found' : '', w)]
  if (shown.length === 0) rows.push(under('doctor'), dimText('doctor-none', 'The doctor did not report.'))
  shown.forEach((line, i) => {
    if (line.trim() === '') rows.push(blank(`gap-doctor-${i}`))
    else if (line === verdict) rows.push({ key: `doctor-${i}`, segments: clip([{ text: line, color: isClean ? OK : WARN, bold: true }], w) })
    else if (!line.startsWith(' ')) rows.push({ key: `doctor-${i}`, segments: clip([{ text: line, bold: true }], w) })
    // A finding: its label dim, what was found plain, as the doctor lays it out.
    else rows.push({ key: `doctor-${i}`, segments: clip([{ text: line.slice(0, 18), dim: true }, { text: line.slice(18) }], w) })
  })
  return { rows, targets: [] }
}

// ------------------------------------------------------------------ pane --

function bodyOf(data: PaneData, view: PaneView, w: number, room: number, clock: Clock, isCompact: boolean, isRoomy: boolean): Body {
  switch (view.tab) {
    case 'overview':
      return overview(data, view, w, clock, isCompact, isRoomy)
    case 'turns':
      return turns(data, view, w, room, clock, isRoomy)
    case 'commands':
      return commands(data, view, w, room, clock, isRoomy)
    case 'checks':
      return checks(data, view, w)
    case 'told':
      return told(data, view, w, room, clock)
    case 'history':
      return history(data, view, w, room)
    case 'settings':
      return settings(data, view, w, room, isRoomy)
    case 'doctor':
      return doctor(data, w)
  }
}

/** How many rows of a tab the marker can stand on: what the hooks clamp j and k to. */
export function markerCount(data: PaneData | null, view: PaneView, columns: number, height: number, clock: Clock): number {
  return paneLayout(data, view, columns, height, clock).count
}

// Below this many rows the pane is in the classic layout's seat above the
// prompt, or in a very short dock: every row has to earn its place.
const COMPACT_BELOW = 26
// From this many rows the title, the tabs, the page and the keys stand apart.
const APART_FROM = 16

/** The cells a ground reaches past the text on it: an edge, and the air beside it. */
const reachOf = (isRoomy: boolean): number => (isRoomy ? 3 : 2)

/**
 * The whole pane, in exactly the room it has: the title and the tabs, the
 * open tab's body with a margin either side, and the keys on the last row.
 *
 * A room of 60 columns by 32 rows or more is set roomy: air in the tiles and
 * the panels and a blank row under every title. A smaller one goes without,
 * and one of fewer than COMPACT_BELOW rows has the headline figures on one
 * line rather than in tiles. The blank row between two parts always stays.
 *
 * A body taller than its room is shown through a window, never left for the
 * surface to scroll: the keys would scroll away with it. The window starts
 * at the top and moves only as far as it takes to keep the marked row in
 * sight; past the last row the marker can stand on, j goes on moving the
 * window to the end of the body. So every row of
 * every tab is reachable with j and k alone, and `count` is how many steps
 * there are: the rows the marker can stand on, then the steps past them.
 */
export function paneLayout(data: PaneData | null, view: PaneView, columns: number, height: number, clock: Clock): Layout {
  const isRoomy = hasRoom(columns, height)
  const margin = isRoomy ? 2 : 1
  const reach = reachOf(isRoomy)
  const outer = Math.max(1, columns - 2 * margin)
  const inner = Math.max(1, outer - 2 * reach)
  const pad = (row: Row): Row => {
    const side: Segment = { text: ' '.repeat(margin) }
    if (row.wide === true) return { key: row.key, segments: [side, ...clip(row.segments, outer)] }
    const bg = row.mark === true ? 'selected' : row.stripe === true ? 'stripe' : undefined
    const on = bg === undefined ? {} : { bg: bg as Tone }
    const lead: Segment[] = [{ text: row.mark === true ? '▎' : ' ', color: ACCENT, ...on }, { text: ' '.repeat(reach - 1), ...on }]
    // A lit or striped row's ground reaches the margin, unless a panel stands beside it.
    const end: Segment[] = bg !== undefined && row.bleed !== true ? [{ text: ' '.repeat(reach), ...on }] : []
    return { key: row.key, ...(row.mark === true ? { mark: true as const } : {}), segments: [side, ...lead, ...clip(row.segments, row.bleed === true ? inner + reach : inner), ...end] }
  }
  const isCompact = height < COMPACT_BELOW
  // A very short room gives up the blank rows round the tabs and the keys last of all.
  const isApart = height >= APART_FROM
  const gap = (key: string): Row[] => (isApart ? [blank(key)] : [])
  const head: Row[] = [titleRow(data, outer), ...gap('gap-title'), tabRow(view, outer), ...gap('gap-tabs')]
  const room = Math.max(3, height - head.length - 1 - (isApart ? 1 : 0))
  let body: Body = { rows: [dimText('loading', 'Reading this session…')], targets: [] }
  let at = 0
  if (data !== null) {
    body = bodyOf(data, view, inner, room, clock, isCompact, isRoomy)
    // Past the last row the marker can stand on: it stays there, and the steps beyond move the window.
    at = Math.min(view.marker, Math.max(0, body.targets.length - 1))
    if (at !== view.marker) body = bodyOf(data, { ...view, marker: at }, inner, room, clock, isCompact, isRoomy)
  }
  const all = isRoomy ? body.rows : isApart ? tight(body.rows) : dense(body.rows)
  const hasTargets = body.targets.length > 0
  const overflow = Math.max(0, all.length - room)
  // A marker left past the end of a page that now fits is simply on its last row.
  const beyond = overflow === 0 ? 0 : Math.max(0, view.marker - (hasTargets ? body.targets.length - 1 : 0))
  const markedRow = all.findIndex(r => r.mark === true)
  const base = markedRow < 0 ? 0 : Math.max(0, Math.min(overflow, markedRow - room + 1))
  const start = Math.min(overflow, base + beyond)
  const isLast = !hasTargets || at === body.targets.length - 1
  // On the last row the steps past it are known exactly; before it, one more than the rows is enough to get there.
  const count = overflow === 0 ? body.targets.length : isLast ? (hasTargets ? body.targets.length : 1) + (overflow - base) : body.targets.length + 1
  const open = beyond === 0 ? (body.targets[at] ?? undefined) : undefined
  const rows = [...head, ...all.slice(start, start + room)].map(pad)
  for (let i = rows.length; i < height - 1; i++) rows.push(blank(`fill-${i}`))
  rows.push(pad(keysRow(view, open, outer, start, Math.max(0, all.length - start - room))))
  return { rows, count, open }
}

/** Where a turn stands in the Turns tab's list, for opening it from the overview. */
export function markerOfTurn(data: PaneData, isByTime: boolean, turn: number): number {
  return Math.max(0, turnOrder(data, isByTime).findIndex(t => t.n === turn))
}

/**
 * Hour and minute, with seconds when asked, in the zone the plugin was
 * configured with, else the machine's. A zone the platform does not know
 * falls back to the machine's rather than failing the drawing.
 */
export function clockOf(tz: string | null | undefined): Clock {
  const make = (timeZone: string | undefined, second: boolean) =>
    new Intl.DateTimeFormat('en-GB', { hour: '2-digit', minute: '2-digit', ...(second ? { second: '2-digit' as const } : {}), hourCycle: 'h23', timeZone })
  let short: Intl.DateTimeFormat
  let long: Intl.DateTimeFormat
  try {
    short = make(tz || undefined, false)
    long = make(tz || undefined, true)
  } catch {
    short = make(undefined, false)
    long = make(undefined, true)
  }
  return (epoch, withSeconds = false) => (withSeconds ? long : short).format(new Date(epoch * 1000))
}

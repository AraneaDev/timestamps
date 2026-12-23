import { expect, test } from 'claude-code/testing'
import type { PaneTab, PaneView } from '../../types'
import { parsePane } from './pane-data.ts'
import { REPORT, REPORT_JSON } from './pane-fixture.ts'
import { clockOf, dayLabel, markerOfTurn, paneLayout, TABS, turnOrder } from './pane-views.ts'
import type { Layout } from './pane-views.ts'
import { cells } from './rows.ts'

const data = parsePane(REPORT_JSON)!
const clock = clockOf('UTC')
const at = (tab: PaneTab, marker = 0, isByTime = false, editing: string | null = null, note: string | null = null): PaneView => ({ tab, marker, isByTime, editing, note })
const lines = (layout: Layout) => layout.rows.map(r => r.segments.filter(s => s.hidden !== true).map(s => s.text).join('').replace(/\s+$/, ''))
const draw = (view: PaneView, columns = 100, height = 60) => lines(paneLayout(data, view, columns, height, clock))
const rowOf = (drawn: string[], needle: string) => drawn.find(l => l.includes(needle)) ?? ''
// A row with its runs of spaces, rule and bar each brought down to one mark: what it says, not how far apart.
const said = (line: string) => line.replace(/─{2,}/g, '─').replace(/[━·]{2,}/g, '━').replace(/ {2,}/g, ' ')

test('the header: the name and project, the status, reload, then the tabs on a rule', () => {
  const drawn = draw(at('overview'))
  expect(said(drawn[0] ?? '')).toBe(' timestamps app 50m00s · turn 3 running 3m20s live r: reload')
  expect(cells(drawn[0] ?? '')).toBe(97)
  expect(drawn[1]).toBe('')
  expect(drawn[2]).toBe('   Overview    Turns    Commands    Checks    Told Claude    History    Settings    Doctor')
  expect(drawn[3]).toBe(`   ${'─'.repeat(94)}`)
  expect(drawn[4]).toBe('')
})

test('every row keeps its margin and none runs past the pane', () => {
  for (const tab of TABS) {
    for (const columns of [200, 120, 100, 80, 50, 30]) {
      const layout = paneLayout(data, at(tab.id, 1), columns, 50, clock)
      for (const row of layout.rows) {
        const size = row.segments.reduce((sum, s) => sum + (s.hidden === true ? 0 : cells(s.text)), 0)
        expect([tab.id, columns, row.key, size <= columns]).toEqual([tab.id, columns, row.key, true])
        const first = row.segments.find(s => s.hidden !== true && s.text !== '')
        if (first !== undefined) expect([row.key, first.text.startsWith(' ')]).toEqual([row.key, true])
      }
    }
  }
})

test('everything starts in one column and ends in one column, and only the marker stands outside them', () => {
  for (const tab of TABS) {
    const drawn = draw(at(tab.id, 1), 120).filter(l => l !== '')
    for (const l of drawn) {
      expect([tab.id, l, /^( {3}| › )/.test(l)]).toEqual([tab.id, l, true])
      expect([tab.id, l, cells(l) <= 117]).toEqual([tab.id, l, true])
    }
    // The heading and the first thing under it stand in the same column.
    expect([tab.id, drawn.slice(3, 5).every(l => /^( {3}| › )\S/.test(l))]).toEqual([tab.id, true])
  }
})

test('a section is set apart by more space above its heading than under it, and by one row where room is short', () => {
  const above = (height: number) => {
    const drawn = draw(at('overview'), 100, height)
    const heading = drawn.findIndex(l => l.includes('◷  Where the time went'))
    return [drawn.slice(heading - 2, heading).filter(l => l === '').length, drawn[heading + 1]]
  }
  expect(above(80)).toEqual([2, ''])
  expect(above(40)).toEqual([1, ''])
})

test('the keys are on the last row of the room, and every tab keeps its digit at any width', () => {
  for (const columns of [120, 30]) {
    const layout = paneLayout(data, at('overview'), columns, 60, clock)
    expect(layout.rows.length).toBe(60)
    expect(layout.rows[59]?.key).toBe('keys')
    const keys = layout.rows.flatMap(r => r.segments.map(s => s.press?.hotkey)).filter(k => k !== undefined)
    for (const k of ['1', '2', '3', '4', '5', '6', '7', '8', 'j', 'k', 'r']) expect([columns, k, keys.includes(k)]).toEqual([columns, k, true])
  }
})

// The framed rows at the top of the overview, from the first corner to the last.
const cards = (columns: number, height = 60) => {
  const drawn = draw(at('overview'), columns, height)
  return drawn.slice(drawn.findIndex(l => l.includes('┌')), drawn.findIndex(l => l.includes('└')) + 1)
}
const LABELS = ['session', 'turns', 'you waited', 'away', 'slow calls', 'stopped', 'failed', 'Claude waited']

test('overview: the headline figures are cards, in one row where the pane is wide', () => {
  const [top, figures, labels, bottom, ...more] = cards(130)
  expect(more).toEqual([])
  expect([top, bottom].map(l => said(l ?? '').replace(/─+/g, '─'))).toEqual([' ┌─┬─┬─┬─┬─┬─┬─┬─┐', ' └─┴─┴─┴─┴─┴─┴─┴─┘'])
  expect(said(figures ?? '')).toBe(' │ 50m00s │ 3 │ 35m00s │ 10m00s │ 7 │ 1 │ 1 │ 7m11s │')
  expect(said(labels ?? '')).toBe(` │ ${LABELS.join(' │ ')} │`)
})

test('overview: the cards stand in rows of four in a docked pane, each figure over its label', () => {
  const drawn = cards(90)
  expect(drawn.map(said).map(l => l.replace(/─+/g, '─'))).toEqual([
    ' ┌─┬─┬─┬─┐',
    ' │ 50m00s │ 3 │ 35m00s │ 10m00s │',
    ' │ session │ turns │ you waited │ away │',
    ' ├─┼─┼─┼─┤',
    ' │ 7 │ 1 │ 1 │ 7m11s │',
    ' │ slow calls │ stopped │ failed │ Claude waited │',
    ' └─┴─┴─┴─┘',
  ])
  expect(drawn[1]?.indexOf('35m00s')).toBe(drawn[2]?.indexOf('you waited'))
  expect(drawn[4]?.indexOf('7m11s')).toBe(drawn[5]?.indexOf('Claude waited'))
})

test('overview: every card is there at any width, with room inside and its frame closed', () => {
  for (const columns of [200, 130, 109, 108, 90, 66, 60, 44]) {
    const drawn = cards(columns)
    for (const label of LABELS) expect([columns, label, drawn.filter(l => l.includes(` ${label} `)).length]).toEqual([columns, label, 1])
    expect([columns, drawn.map(cells)]).toEqual([columns, drawn.map(() => columns - 3)])
  }
})

test('overview: where the time went, as a bar the full width and a legend', () => {
  const drawn = draw(at('overview'))
  expect(said(rowOf(drawn, 'Where the time went'))).toBe(' ◷ Where the time went ─ 35m00s working')
  expect(cells(rowOf(drawn, 'Where the time went'))).toBe(97)
  const barRow = drawn[drawn.findIndex(l => l.includes('Where the time went')) + 2] ?? ''
  expect(cells(barRow)).toBe(97)
  expect(/^ {3}█+░+$/.test(barRow)).toBe(true)
  // Set apart from the bar, a row for each part, the times and the shares in columns.
  const from = drawn.indexOf(barRow)
  expect(drawn.slice(from + 1, from + 10)).toEqual([
    '',
    '   ■  bash tests/run.sh             3m11s      9%',
    '   ■  bash tools/check-docs.sh      2m47s      8%',
    '   ■  WebFetch                         9s     <1%',
    '   ■  make                             7s     <1%',
    '   ■  other listed calls               5s     <1%',
    '   ░  the rest                     28m40s     82%',
    '',
    '   Subagents ran 30s of calls alongside this.',
  ])
})

test('overview: no two parts of the bar have the same colour', () => {
  // 'permission' and 'remember' are drawn as 'suggestion' is in most themes.
  const alike = (c: string | undefined) => (c === 'permission' || c === 'remember' ? 'suggestion' : c)
  const colors = paneLayout(data, at('overview'), 100, 60, clock).rows.filter(r => r.key.startsWith('went-legend')).map(r => alike(r.segments[1]?.color))
  expect(new Set(colors).size).toBe(colors.length)
})

// The report with other calls: `at` within the second turn unless said.
const withCalls = (calls: object[]) => parsePane(JSON.stringify({ ...REPORT, calls: calls.map(c => ({ at: 1_700_000_900, tool: 'Bash', key: null, outcome: 'ok', subagent: false, ...c })) }))!

test('a subagent runs beside the turn: its calls are in no share and no total of it', () => {
  const busy = withCalls([{ ms: 5_000_000, subagent: true }, { ms: 210_000, key: 'make' }])
  const drawn = lines(paneLayout(busy, at('overview'), 100, 60, clock))
  expect(said(rowOf(drawn, '■  make'))).toBe(' ■ make 3m30s 10%')
  expect(said(rowOf(drawn, 'the rest'))).toBe(' ░ the rest 31m30s 90%')
  expect(drawn.includes('   Subagents ran 1h23m of calls alongside this.')).toBe(true)
  expect(said(rowOf(drawn, '#2     22:16'))).toBe(' › #2 22:16 30m00s ━ 3m30s in calls')
  expect(said(rowOf(lines(paneLayout(busy, at('turns', 1), 90, 60, clock)), '› #2'))).toBe(' › #2 22:16 30m00s ━ 3m30s')
})

test('calls that ran side by side past the length of the turns are shares of the bar, never over the whole', () => {
  const drawn = lines(paneLayout(withCalls([{ ms: 3_000_000, key: 'make' }, { ms: 1_000_000, key: 'ls' }]), at('overview'), 100, 60, clock))
  expect([said(rowOf(drawn, '■  make')), said(rowOf(drawn, '■  ls'))]).toEqual([' ■ make 50m00s 75%', ' ■ ls 16m40s 25%'])
  expect(drawn.some(l => l.includes('the rest'))).toBe(false)
})

test('an MCP tool goes by its own name', () => {
  const drawn = lines(paneLayout(withCalls([{ ms: 60_000, tool: 'mcp__plugin_context-mode_context-mode__ctx_execute' }]), at('overview'), 100, 60, clock))
  expect(said(rowOf(drawn, 'ctx_execute'))).toBe(' ■ ctx_execute 1m00s 3%')
})

test('overview: over their usual, longest turns, checks and what Claude was told', () => {
  const drawn = draw(at('overview'))
  expect(said(rowOf(drawn, '2.5× usual'))).toBe(' › bash tools/check-docs.sh 2m47s ━ 2.5× usual 1m07s turn 2')
  expect(said(rowOf(drawn, '#2     22:16'))).toBe(' #2 22:16 30m00s ━ 6m07s in calls')
  expect(rowOf(drawn, '#3     23:00').endsWith('running')).toBe(true)
  expect(said(rowOf(drawn, '✓  Checks'))).toBe(' ✓ Checks ─ 1 failed · 1 stale · 1 fresh')
  expect(rowOf(drawn, '✗  npm test')).toBe('   ✗  npm test             failed 8m20s ago · not run since')
  expect(rowOf(drawn, '!  bash tests/run.sh')).toBe('   !  bash tests/run.sh    passed 16m40s ago · 3 files changed since')
  expect(rowOf(drawn, '✓  shellcheck')).toBe('   ✓  shellcheck           passed 1m40s ago · nothing changed since')
  expect(rowOf(drawn, 'stopped    That')).toBe('   22:28    stopped    That Bash call was stopped at its 2m00s limit (finishes in ~1m05s when it')
  expect(drawn[drawn.findIndex(l => l.includes('stopped    That')) + 1]).toBe(`${' '.repeat(23)}does).`)
})

test('overview: the marker walks the rows that open a turn, and o says which', () => {
  const first = paneLayout(data, at('overview', 0), 100, 70, clock)
  expect([first.count, first.open]).toEqual([4, { turn: 2 }])
  expect(lines(first).filter(l => l.startsWith(' › ')).length).toBe(1)
  expect(paneLayout(data, at('overview', 2), 100, 70, clock).open).toEqual({ turn: 3 })
  expect(said(rowOf(lines(first), 'j: ↓'))).toBe(' j: ↓ k: ↑ o: open turn 1-8: tabs')
  // A marker past the end stands on the last row rather than on none.
  const past = paneLayout(data, at('overview', 99), 100, 70, clock)
  expect(lines(past).filter(l => l.startsWith(' › ')).length).toBe(1)
  expect(past.open).toEqual({ turn: 1 })
})

test('turns, stacked: the list, then the marked turn with its calls in the order they ran', () => {
  const drawn = draw(at('turns', 1), 90)
  expect(said(rowOf(drawn, '≡  Turns'))).toBe(' ≡ Turns ─ 3 · as they happened')
  expect(said(rowOf(drawn, '› #2'))).toBe(' › #2 22:16 30m00s ━ 6m07s ▲1 ■1 ✗1')
  expect(rowOf(drawn, '#3     23:00').endsWith('running')).toBe(true)
  expect(said(rowOf(drawn, '◆  #2'))).toBe(' ◆ #2 · 22:16 → 22:46 ─ ended normally')
  // The figures, the bar, the calls and the remainder, each a blank row apart.
  const from = drawn.findIndex(l => l.includes('◆  #2'))
  const detail = drawn.slice(from + 1, from + 16)
  expect(/^ {3}█+░+$/.test(detail[5] ?? '')).toBe(true)
  expect(detail.filter((_, i) => i !== 5)).toEqual([
    '',
    '   30m00s     in all',
    '   6m07s      in 4 listed calls',
    '   30s        in 1 call of subagents, alongside',
    '',
    '',
    '   22:18:49     1m11s    ■  bash tests/run.sh    usually 1m05s',
    '   22:22:13     2m47s    ■  bash tools/check-docs.sh    ▲ 2.5× usual 1m07s',
    '   22:26:19     2m00s    ■  bash tests/run.sh    ■ stopped at its limit',
    '   22:29:51        9s    ■  WebFetch    ✗ failed',
    '   22:31:10       30s    ·  Bash, several commands (subagent)',
    '',
    '               23m53s    ░  thinking, writing, waiting on you, calls under 5s',
    '',
  ])
})

test('turns: what the remainder can be wraps in a narrow detail, and nothing of it is cut', () => {
  for (const columns of [102, 120, 50, 36]) {
    const rest = paneLayout(data, at('turns', 1), columns, 60, clock).rows.map(r => r.segments.map(s => s.text).join(''))
    const i = rest.findIndex(l => l.includes('░  thinking'))
    const said = [rest[i]?.split('░')[1] ?? '', ...rest.slice(i + 1, i + 6)].join(' ').replace(/ +/g, ' ').trim()
    expect([columns, said.startsWith('thinking, writing, waiting on you, calls under 5s')]).toEqual([columns, true])
  }
})

test('turns, wide: the detail sits beside the list', () => {
  const drawn = draw(at('turns', 1), 160)
  const row = rowOf(drawn, '≡  Turns')
  expect(row.includes('◆  #2 · 22:16 → 22:46')).toBe(true)
  expect(rowOf(drawn, '› #2').includes('30m00s')).toBe(true)
})

test('turns: longest first reorders the list, and a turn is found in either order', () => {
  expect(turnOrder(data, true).map(t => t.n)).toEqual([2, 3, 1])
  expect([markerOfTurn(data, false, 3), markerOfTurn(data, true, 3), markerOfTurn(data, true, 99)]).toEqual([2, 1, 0])
  expect(rowOf(draw(at('turns', 0, true), 90), '≡  Turns').includes('longest first')).toBe(true)
  expect(rowOf(draw(at('turns', 0, true), 90), 'j: ↓').includes('s: as they happened')).toBe(true)
})

test('turns: a list longer than its room is a window around the marker', () => {
  const many = parsePane(
    JSON.stringify({
      ...REPORT,
      session: { ...REPORT.session, turns: Array.from({ length: 40 }, (_, i) => ({ n: i + 1, start: 1_700_000_000 + i * 100, secs: 50, how: 'stop' })) },
      calls: [],
    }),
  )!
  const drawn = lines(paneLayout(many, at('turns', 20), 90, 40, clock))
  expect(drawn.some(l => /↑ \d+ more/.test(l))).toBe(true)
  expect(drawn.some(l => /↓ \d+ more/.test(l))).toBe(true)
  expect(drawn.some(l => l.startsWith(' › #21'))).toBe(true)
})

test('commands: the memory, the marked command and its runs this session', () => {
  const drawn = draw(at('commands', 1), 90)
  expect(rowOf(drawn, '◔  Commands').includes('4 · slowest first')).toBe(true)
  expect(said(rowOf(drawn, '› bash tests/run.sh'))).toBe(' › bash tests/run.sh 12 1m05s 2m16s ━ ■2 ✗1')
  expect(said(rowOf(drawn, '   ls  '))).toBe(' ls 4 <1s <1s ━')
  expect(rowOf(drawn, 'usually 1m05s')).toBe('   usually 1m05s    over 12 finished runs')
  expect(rowOf(drawn, 'stopped at its limit 2 times')).toBe('   ■ stopped at its limit 2 times, last at 2m00s')
  expect(rowOf(drawn, '1 run failed')).toBe('   ✗ 1 run failed')
  expect(drawn.filter(l => /^ {3}\d\d:\d\d:\d\d /.test(l))).toEqual(['   22:18:49     1m11s    turn 2    usually 1m05s', '   22:26:19     2m00s    turn 2    ■ stopped at its limit'])
  expect(rowOf(draw(at('commands', 0, true), 90), '◔  Commands').includes('most time this session')).toBe(true)
})

test('checks: each check, newest first, and what a check is', () => {
  const drawn = draw(at('checks'), 90)
  expect(drawn.filter(l => /^ [› ] [✓!✗]  .* ago/.test(l)).map(l => l.slice(3, 4))).toEqual(['✓', '✗', '!'])
  expect(drawn.some(l => l.includes('A check is a command with a word such as test'))).toBe(true)
})

test('told: newest first, long notes wrapped under themselves', () => {
  const drawn = draw(at('told'), 70)
  expect(rowOf(drawn, '⚑  Told Claude').includes('2 notes · newest first')).toBe(true)
  const from = drawn.findIndex(l => l.includes('22:28:20'))
  expect(drawn[from]).toBe(' › 22:28:20    stopped    That Bash call was stopped at its 2m00s')
  expect(drawn[from + 1]).toBe('                          limit (finishes in ~1m05s when it does).')
  expect(drawn[from + 2]).toBe('   22:25:00    slow       That Bash call took 2m47s (usually')
})

test('told: the longest kind of note still stands apart from its text', () => {
  const data = parsePane(JSON.stringify({ now: 1, project: null, session: null, calls: [], commands: [], told: [{ at: 1, kind: 'approvals', text: 'Asked for approval here.' }, { at: 0, kind: 'waited', text: 'That plan waited 20m00s.' }], history: [], settings: {} }))!
  expect(lines(paneLayout(data, at('told'), 90, 30, clock)).some(l => l.includes('approvals  Asked for'))).toBe(true)
  expect(lines(paneLayout(data, at('told'), 90, 30, clock)).some(l => l.includes('waited     That plan'))).toBe(true)
})

test('history: by day, newest first, then by project', () => {
  const drawn = draw(at('history'), 100)
  expect(rowOf(drawn, '▤  Past sessions').includes('3 sessions · 3h30m')).toBe(true)
  expect(said(rowOf(drawn, 'Tue 14 Nov'))).toBe(' › Tue 14 Nov 2 2h30m ━ 40m00s 27% 90')
  expect(rowOf(drawn, 'Mon 13 Nov').startsWith('   Mon 13 Nov')).toBe(true)
  expect(rowOf(drawn, '◫  By project') !== '').toBe(true)
  expect(said(rowOf(drawn, '2h00m'))).toBe(' app 1 session 2h00m ━')
  expect(dayLabel('2026-11-05')).toBe('Thu  5 Nov')
  expect(dayLabel('nonsense')).toBe('nonsense')
})

test('a session with nothing recorded says so on every tab', () => {
  const none = parsePane(JSON.stringify({ now: 1, project: null, session: null, calls: [], commands: [], told: [], history: [], settings: {} }))!
  const say = (tab: PaneTab) => lines(paneLayout(none, at(tab), 90, 30, clock)).join('\n')
  expect(say('overview').includes('no turns yet')).toBe(true)
  expect(say('turns').includes('No turns recorded yet in this session.')).toBe(true)
  expect(say('commands').includes('This directory is not in a project')).toBe(true)
  expect(say('checks').includes('No check has run in this session yet.')).toBe(true)
  expect(say('told').includes('Nothing has been said to Claude about time')).toBe(true)
  expect(say('history').includes('No finished session recorded yet.')).toBe(true)
})

test('before the report arrives the pane says it is reading', () => {
  const layout = paneLayout(null, at('overview'), 80, 20, clock)
  expect(lines(layout).some(l => l.includes('Reading this session…'))).toBe(true)
  expect(layout.count).toBe(0)
})

test('the clock is in the configured zone, with seconds when asked', () => {
  expect([clockOf('UTC')(1_700_000_000), clockOf('Asia/Tokyo')(1_700_000_000), clockOf('UTC')(1_700_000_000, true)]).toEqual(['22:13', '07:13', '22:13:20'])
  expect(/^\d\d:\d\d$/.test(clockOf('Not/AZone')(1_700_000_000))).toBe(true)
  expect(/^\d\d:\d\d$/.test(clockOf(null)(1_700_000_000))).toBe(true)
})

test('compact: a short room gets the title, the tabs, the body and the keys, with no blank rows', () => {
  const layout = paneLayout(data, at('overview'), 198, 11, clock)
  const drawn = lines(layout)
  expect(drawn.length).toBe(11)
  expect(said(drawn[0] ?? '')).toBe(' timestamps app 50m00s · turn 3 running 3m20s live r: reload')
  expect(drawn[1]).toBe('   Overview      Turns      Commands      Checks      Told Claude      History      Settings      Doctor')
  expect(drawn[2]).toBe('   50m00s session · 3 turns · 35m00s you waited · 10m00s away · 7 slow calls · 1 stopped · 1 failed · 7m11s Claude waited')
  expect(layout.rows[10]?.key).toBe('keys')
  expect(drawn.slice(2, 10).some(l => l === '')).toBe(false)
})

test('compact: the parts of the bar share rows, in columns, so the page still opens on its figures', () => {
  const drawn = lines(paneLayout(data, at('overview'), 120, 11, clock))
  expect(said(rowOf(drawn, '■  bash tests/run.sh'))).toBe(' ■ bash tests/run.sh 9% ■ bash tools/check-docs.sh 8% ■ WebFetch <1%')
  for (const columns of [198, 120, 80]) {
    expect([columns, lines(paneLayout(data, at('overview'), columns, 11, clock))[2]?.startsWith('   50m00s session')]).toEqual([columns, true])
  }
  expect(rowOf(drawn, '2.5× usual').startsWith(' › ')).toBe(true)
})

test('compact: a figure that does not fit is left out whole, from the end', () => {
  const figures = (columns: number) => paneLayout(data, at('overview'), columns, 11, clock).rows.find(r => r.key === 'figures')?.segments.map(s => s.text).join('')
  expect(figures(110)).toBe('   50m00s session · 3 turns · 35m00s you waited · 10m00s away · 7 slow calls · 1 stopped · 1 failed')
  expect(figures(80)).toBe('   50m00s session · 3 turns · 35m00s you waited · 10m00s away · 7 slow calls')
})

test('compact: j walks the rows, then goes on to the end of the page, and the keys say what is out of sight', () => {
  const seen = new Set<string>()
  const first = paneLayout(data, at('overview', 0), 198, 11, clock)
  expect(rowOf(lines(first), 'j: ↓').includes('more')).toBe(true)
  // It opens on the top of the page: the figures are the first thing in the room.
  expect(lines(first)[2]?.startsWith('   50m00s session')).toBe(true)
  expect(/↑ \d+ more/.test(rowOf(lines(first), 'j: ↓'))).toBe(false)
  let marker = 0
  let count = first.count
  let last = lines(first)
  // As the hooks do it: a step is allowed while it stays under the count of the last drawing.
  for (let guard = 0; guard < 200 && marker < count; guard++) {
    const layout = paneLayout(data, at('overview', marker), 198, 11, clock)
    last = lines(layout)
    expect(last.length).toBe(11)
    for (const l of last) seen.add(l)
    count = layout.count
    marker += 1
  }
  for (const title of ['Where the time went', 'Over their usual', 'Longest turns', 'Checks', 'Told Claude']) {
    expect([title, [...seen].some(l => l.includes(title))]).toEqual([title, true])
  }
  // The end of the page is the last note, and nothing is left below it.
  expect(last.some(l => l.includes('22:25    slow'))).toBe(true)
  expect(/↓ \d+ more/.test(rowOf(last, 'j: ↓'))).toBe(false)
  expect(/↑ \d+ more/.test(rowOf(last, 'j: ↓'))).toBe(true)
})

test('compact: past the last row that opens a turn, o opens nothing', () => {
  const layout = paneLayout(data, at('overview', 6), 198, 11, clock)
  expect(layout.open).toBe(undefined)
  expect(rowOf(lines(layout), 'j: ↓').includes('o: open turn')).toBe(false)
})

test('compact: every tab fits its room at every width, and a tab without rows to mark still scrolls', () => {
  for (const tab of TABS) {
    for (const [columns, height] of [[198, 11], [80, 9], [40, 8], [120, 25]] as const) {
      const layout = paneLayout(data, at(tab.id, 0), columns, height, clock)
      expect([tab.id, columns, layout.rows.length]).toEqual([tab.id, columns, height])
      expect([tab.id, layout.rows[height - 1]?.key]).toEqual([tab.id, 'keys'])
    }
  }
  const none = parsePane(JSON.stringify({ ...REPORT, session: { ...REPORT.session, checks: [] } }))!
  const short = paneLayout(none, at('checks', 0), 40, 8, clock)
  expect(short.count > 1).toBe(true)
  expect(lines(paneLayout(none, at('checks', short.count - 1), 40, 8, clock)).some(l => l.includes('whoever edited them.'))).toBe(true)
})

test('a full-height pane that is still too short for its page scrolls the same way', () => {
  const layout = paneLayout(data, at('overview', 0), 100, 30, clock)
  const drawn = lines(layout)
  expect(drawn.length).toBe(30)
  expect(drawn[5]?.includes('50m00s')).toBe(true)
  expect(/↓ \d+ more/.test(rowOf(drawn, 'j: ↓'))).toBe(true)
  expect(layout.count > 4).toBe(true)
})

test('a page that fits has exactly the rows the marker can stand on', () => {
  expect(paneLayout(data, at('overview', 0), 100, 70, clock).count).toBe(4)
  expect(rowOf(draw(at('overview'), 100, 70), 'j: ↓').includes('more')).toBe(false)
})

test('settings: each setting with its value, what is changed and what a project pins', () => {
  const drawn = draw(at('settings', 0), 90)
  expect(said(rowOf(drawn, '◇  Settings'))).toBe(' ◇ Settings ─ ~/.claude/claude-timestamp.conf')
  const rows = drawn.filter(l => /^ [› ] [A-Z_]+ /.test(l)).map(said)
  expect(rows).toEqual([
    ' › ENABLED on',
    ' TZ local',
    ' DISPLAY_FORMAT short changed',
    ' TIME_COLOR cyan changed',
    ' SLOW_AFTER 7 ⚑ project',
    ' TOOL_TIMING off',
  ])
})

test('settings: the marked setting says what it does, what it accepts and how to change it by hand', () => {
  const drawn = draw(at('settings', 3), 90)
  expect(said(rowOf(drawn, '◆  TIME_COLOR'))).toBe(' ◆ TIME_COLOR ─')
  expect(drawn.includes('   Colour of the time.')).toBe(true)
  expect(said(rowOf(drawn, 'accepts'))).toBe(' accepts inherit, none, dim, cyan')
  expect(said(rowOf(drawn, 'default'))).toBe(' default inherit')
  expect(said(rowOf(drawn, 'by hand'))).toBe(' by hand setup.sh --only --time-color=VALUE')
  expect(said(rowOf(draw(at('settings', 1), 90), 'accepts'))).toBe(' accepts a value you type, or local')
  expect(said(rowOf(draw(at('settings', 4), 90), 'accepts'))).toBe(' accepts a value you type')
})

test('settings: a setting the project pins says a change of your own does nothing here', () => {
  const drawn = draw(at('settings', 4), 90).join(' ')
  expect(drawn.includes('⚑ ~/work/app/.claude/claude-timestamp.conf sets this')).toBe(true)
  expect(draw(at('settings', 0), 90).join(' ').includes('sets this')).toBe(false)
})

test('settings: typing a value puts a field where the value stands, on the marked row only', () => {
  const layout = paneLayout(data, at('settings', 1, false, 'TZ'), 90, 60, clock)
  const fields = layout.rows.flatMap(r => r.segments.filter(s => s.field !== undefined).map(s => [r.key, s.field?.value, s.field?.placeholder]))
  expect(fields).toEqual([['setting-TZ', '', 'local']])
  // The marker moved on: the setting named is no longer the marked one, so nothing is being typed.
  expect(paneLayout(data, at('settings', 2, false, 'TZ'), 90, 60, clock).rows.some(r => r.segments.some(s => s.field !== undefined))).toBe(false)
})

test('settings: what the last change came to is said above the list, and the keys are named', () => {
  const drawn = draw(at('settings', 0, false, null, 'TOOL_TIMING is now on. It applies from the next message.'), 90)
  expect(drawn.includes('   TOOL_TIMING is now on. It applies from the next message.')).toBe(true)
  expect(said(rowOf(drawn, 'j: ↓'))).toBe(' j: ↓ k: ↑ e: change t: type a value d: default 1-8: tabs')
})

test('settings: wide, the detail sits beside the list', () => {
  const row = rowOf(draw(at('settings', 0), 160), '◇  Settings')
  expect(row.includes('◆  ENABLED')).toBe(true)
})

test('doctor: the findings as the doctor lays them out, and its verdict on the rule', () => {
  const drawn = draw(at('doctor'), 90)
  expect(said(rowOf(drawn, '◉  Doctor'))).toBe(' ◉ Doctor ─ no problems found')
  const from = drawn.findIndex(l => l.includes('◉  Doctor'))
  expect(drawn.slice(from + 1).filter(l => l !== '' && !l.includes('j: ↓'))).toEqual(['   Platform', '     uname           Linux', '   Dependencies', '     jq              jq-1.8.2', '   No problems found.'])
  const troubled = parsePane(JSON.stringify({ ...REPORT, doctor: ['Timestamps doctor', '', 'Dependencies', '  jq              not found', '', '1 problem found.'] }))!
  const bad = lines(paneLayout(troubled, at('doctor'), 90, 60, clock))
  expect(said(rowOf(bad, '◉  Doctor'))).toBe(' ◉ Doctor ─')
  expect(bad.includes('   1 problem found.')).toBe(true)
})

test('settings and doctor fit a short room, and scroll like every other tab', () => {
  for (const tab of ['settings', 'doctor'] as const) {
    const layout = paneLayout(data, at(tab), 120, 11, clock)
    expect([tab, layout.rows.length, layout.rows[10]?.key]).toEqual([tab, 11, 'keys'])
  }
  expect(paneLayout(data, at('doctor'), 120, 8, clock).count > 1).toBe(true)
})

test('the tab names close up, then shorten, before the row falls back to digits', () => {
  const tabs = (columns: number) => lines(paneLayout(data, at('overview'), columns, 60, clock))[2] ?? ''
  expect(tabs(120)).toBe('   Overview      Turns      Commands      Checks      Told Claude      History      Settings      Doctor')
  expect(tabs(100)).toBe('   Overview    Turns    Commands    Checks    Told Claude    History    Settings    Doctor')
  expect(tabs(90)).toBe('   Overview   Turns   Commands   Checks   Told Claude   History   Settings   Doctor')
  expect(tabs(80)).toBe('   Overview  Turns  Commands  Checks  Told Claude  History  Settings  Doctor')
  expect(tabs(74)).toBe('   Overview  Turns  Commands  Checks  Told  History  Settings  Doctor')
  expect(tabs(40)).toBe('   1   2   3   4   5   6   7   8')
})

// The report with another claude_waited, or other approvals.
const withWaited = (claude_waited: unknown) => parsePane(JSON.stringify({ ...REPORT, session: { ...REPORT.session, claude_waited } }))!
const withApprovals = (approvals: unknown, more: object = {}) => parsePane(JSON.stringify({ ...REPORT, ...more, approvals }))!
const block = (drawn: string[], title: string) => {
  const from = drawn.findIndex(l => l.includes(title))
  const rest = drawn.slice(from + 1)
  const to = rest.findIndex(l => /^ {3}[◷▲≡‖✓⚑◆◔]  \S.* {2}─/.test(l))
  return from < 0 ? [] : rest.slice(0, to < 0 ? rest.length : to).filter(l => l !== '' && !l.includes('j: ↓')).map(said)
}

test('overview: waiting on you, the kinds and the five labels with most time', () => {
  const drawn = draw(at('overview'))
  expect(said(rowOf(drawn, 'Waiting on you'))).toBe(' ‖ Waiting on you ─ 7m11s Claude waited')
  expect(block(drawn, 'Waiting on you')).toEqual([
    ' questions 2m05s 2 asked',
    ' plans 1m28s 1 asked',
    ' approvals 3m56s 10 asked, 1 denied, 1 not measured',
    ' git push 2m31s 3 times',
    ' npm install 44s 2 times',
    ' Edit 21s 2 times',
    ' docker compose up 12s 1 time',
    ' WebFetch 5s 1 time',
    ' +1 more',
  ])
  // No bar: the rows are plain sums and may come to more than the tile.
  expect(block(drawn, 'Waiting on you').some(l => /[━█░■]/.test(l))).toBe(false)
  expect(paneLayout(data, at('overview'), 100, 70, clock).count).toBe(4)
})

test('overview: a kind never asked has no row, and one only unmeasured has no time', () => {
  const none = { asked: 0, denied: 0, unmeasured: 0, secs: 0 }
  const waited = withWaited({ ...REPORT.session.claude_waited, waited_secs: 0, kinds: { question: none, plan: { ...none, unmeasured: 2 }, approval: none }, labels: [] })
  expect(block(lines(paneLayout(waited, at('overview'), 100, 60, clock)), 'Waiting on you')).toEqual([' plans - 2 not measured'])
})

test('overview: nothing asked is a zero tile and no block', () => {
  const none = { asked: 0, denied: 0, unmeasured: 0, secs: 0 }
  const quiet = withWaited({ ...REPORT.session.claude_waited, waited_secs: 0, kinds: { question: none, plan: none, approval: none }, labels: [] })
  const layout = paneLayout(quiet, at('overview'), 100, 60, clock)
  const figure = layout.rows.find(r => r.key === 'tiles-figures-4')?.segments.find(s => s.text.trim() === '0s')
  expect(figure?.color).toBe('success')
  expect(lines(layout).some(l => l.includes('Claude waited'))).toBe(true)
  expect(lines(layout).some(l => l.includes('Waiting on you'))).toBe(false)
})

test('overview: prompts that could not be measured are a dash, not zero', () => {
  const none = { asked: 0, denied: 0, unmeasured: 0, secs: 0 }
  const unmeasured = withWaited({ ...REPORT.session.claude_waited, waited_secs: 0, kinds: { question: none, plan: none, approval: { ...none, unmeasured: 2 } }, labels: [] })
  const layout = paneLayout(unmeasured, at('overview'), 100, 60, clock)
  const figures = layout.rows.find(r => r.key === 'tiles-figures-4')?.segments ?? []
  const figure = figures[figures.length - 2]
  expect([figure?.text.trim(), figure?.color]).toEqual(['-', undefined])
  expect(said(rowOf(lines(layout), 'Waiting on you'))).toBe(' ‖ Waiting on you ─ - Claude waited')
})

test('overview: waits not measured leave no tile and no block', () => {
  const drawn = lines(paneLayout(withWaited(null), at('overview'), 90, 60, clock))
  expect(said(rowOf(drawn, ' session '))).toBe(' │ session │ turns │ you waited │ away │')
  // Its place in the second row stays open, inside the frame.
  expect(said(rowOf(drawn, ' slow calls '))).toBe(' │ slow calls │ stopped │ failed │ │')
  expect(drawn.some(l => l.includes('Claude waited') || l.includes('Waiting on you'))).toBe(false)
})

test('commands: what was asked for approval, under the commands', () => {
  const drawn = draw(at('commands'), 90)
  expect(said(rowOf(drawn, '‖  Approvals'))).toBe(' ‖ Approvals ─ 4 · most waiting first')
  expect(block(drawn, '‖  Approvals')).toEqual([
    ' asked for asked typical longest',
    ' git push 14 38s 12m00s 1 denied',
    ' npm install 9 26s 2m21s',
    ' Edit 22 4s 1m01s 2 denied',
    ' docker compose up 3 12s 33s',
  ])
  expect(paneLayout(data, at('commands'), 90, 60, clock).count).toBe(4)
  expect(paneLayout(data, at('commands'), 160, 60, clock).count).toBe(4)
})

test('commands: no approvals, no block; approvals without a remembered command still show', () => {
  const block_ = (d: typeof data) => lines(paneLayout(d, at('commands'), 90, 60, clock)).some(l => l.includes('Approvals'))
  expect([block_(withApprovals([])), block_(withApprovals(REPORT.approvals, { commands: [] }))]).toEqual([false, true])
})

test('commands: ten approvals at most, the rest counted', () => {
  const many = Array.from({ length: 13 }, (_, i) => ({ ...REPORT.approvals[0], label: `cmd ${i}` }))
  const rows = block(lines(paneLayout(withApprovals(many), at('commands'), 90, 80, clock)), '‖  Approvals')
  expect([rows.length, rows[rows.length - 1]]).toEqual([12, ' +3 more'])
})

test('long labels stay inside the pane, with their time and count still shown', () => {
  const long = 'x'.repeat(60)
  const report = {
    ...REPORT,
    session: { ...REPORT.session, claude_waited: { ...REPORT.session.claude_waited, labels: [{ label: long, secs: 151, asked: 3 }] } },
    approvals: [{ ...REPORT.approvals[0], label: long }],
  }
  const longData = parsePane(JSON.stringify(report))!
  for (const columns of [200, 120, 100, 80, 50]) {
    for (const [tab, needle] of [['overview', '3 times'], ['commands', '12m00s']] as const) {
      const drawn = lines(paneLayout(longData, at(tab), columns, 80, clock))
      expect([tab, columns, drawn.every(l => cells(l) <= columns)]).toEqual([tab, columns, true])
      expect([tab, columns, drawn.some(l => l.includes('xxx') && l.includes(needle))]).toEqual([tab, columns, true])
    }
  }
})

test('narrow: what was denied or not measured is wrapped or given room, not cut', () => {
  expect(block(draw(at('overview'), 50), 'Waiting on you').slice(2, 4)).toEqual([' approvals 3m56s 10 asked, 1 denied,', ' 1 not measured'])
  expect(block(draw(at('commands'), 50), '‖  Approvals')[1]).toBe(' git push 14 38s 12m00s 1 denied')
})

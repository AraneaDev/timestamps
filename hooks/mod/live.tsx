// The live layer's hooks: a ticking clock among the footer's labels, and a
// slow tool's time under its call (Bash, terminal) or above the prompt. Display only: bash measures and
// records. What a drawing reads is in $.state, so a hot reload keeps it.
import { atom, read, update } from 'claude-code'
import type { EngineInterface, On, Timer } from 'claude-code'
import type { LiveCall, PaneData, PaneSetting, PaneTab, PaneView } from '../../types'
import { readBashState, readCommandsFile } from './bash-state.ts'
import type { BashState, Host } from './bash-state.ts'
import { cmdKey } from './cmdkey.ts'
import { formatDuration } from './format.ts'
import { chooseForPane } from './kit/colours'
import { NO_LOOK, readLook } from './kit/look'
import type { Look, LookPort } from './kit/look'
import { paint as paintOf } from './kit/paint'
import { parsePane } from './pane-data.ts'
import { clockOf, markerOfTurn, paneLayout, TABS } from './pane-views.ts'
import type { Target } from './pane-views.ts'
import type { Row, Segment } from './rows.ts'
import { usualSeconds } from './usual.ts'

export const running = atom({ plugin: 'timestamps', key: 'running' } as const, [] as LiveCall[])
export const turnStartedAt = atom({ plugin: 'timestamps', key: 'turnStartedAt' } as const, null as number | null)
export const lastTurnMs = atom({ plugin: 'timestamps', key: 'lastTurnMs' } as const, null as number | null)
// What the footer label says; null draws none.
export const clockText = atom({ plugin: 'timestamps', key: 'clockText' } as const, null as string | null)
export const sessionStartedAt = atom(
  { plugin: 'timestamps', key: 'sessionStartedAt' } as const,
  null as number | null,
)

// The /timestamps pane: null until the person first opens it, so a session
// that never does reads nothing for it.
export const pane = atom({ plugin: 'timestamps', key: 'pane' } as const, null as PaneData | null)
export const paneView = atom({ plugin: 'timestamps', key: 'paneView' } as const, { tab: 'overview', marker: 0, isByTime: false, editing: null, note: null } as PaneView)

// What decides the pane's colours, read when it opens.
export const look = atom({ plugin: 'timestamps', key: 'look' } as const, NO_LOOK as Look)

const PANE = 'timestamps'
const PANE_TITLE = 'Timestamps'
const PANE_COLUMNS = 128
// While a turn runs and the pane is open, it is read again this often.
const PANE_EVERY_TICKS = 5
const TICK_MS = 1000
const MIN_BAND_S = 10
const USUAL_FACTOR = 1.5
// Their whole duration is the person's own time: a question, a plan to approve.
const INTERACTIVE = new Set(['AskUserQuestion', 'ExitPlanMode'])

// The uid, asked once per module load: $UID is a shell variable bash does not
// export, so the hooks environment lacks it and id -u is a process start.
let uid: Promise<string | undefined> | undefined

async function lookUpUid($: EngineInterface): Promise<string | undefined> {
  const fromEnv = await $.env.get('UID')
  if (fromEnv) return fromEnv
  try {
    const ran = await $.process.run(['id', '-u'])
    return ran.exitCode === 0 ? ran.stdout.trim() : undefined
  } catch {
    return undefined
  }
}

function hostOf($: EngineInterface): Host {
  return {
    // $.env.get takes a literal name, so the variables a module reads can be
    // listed: one call per name.
    env: name => {
      switch (name) {
        case 'TMPDIR':
          return $.env.get('TMPDIR')
        case 'UID':
          return $.env.get('UID')
        case 'HOME':
          return $.env.get('HOME')
        case 'CLAUDE_TIMESTAMP_COMMANDS':
          return $.env.get('CLAUDE_TIMESTAMP_COMMANDS')
      }
    },
    sessionId: () => $.session.id(),
    read: path => $.fs.read(path),
    uid: () => (uid ??= lookUpUid($)),
  }
}

let ticker: Timer | undefined
// What bash staged, read once when the turn starts (its prompt hook has run
// by then) rather than on every tick.
let turnBash: BashState | undefined

async function bashState($: EngineInterface): Promise<BashState> {
  if (turnBash?.isOn && turnBash.sessionStartedAt !== undefined) return turnBash
  return (turnBash = await readBashState(hostOf($)))
}

// isCurrent is asked right before the label is written: a tick still
// drawing when its turn ends must not replace the figure the turn's
// completion wrote.
async function paint($: EngineInterface, isCurrent: () => boolean = () => true): Promise<void> {
  const bash = turnBash ?? (await bashState($))
  if (!bash.isOn) {
    if (isCurrent()) await update($, clockText, () => null)
    return
  }
  const now = await $.clock.now()
  const started = await read($, turnStartedAt)
  // A running turn counts whole seconds up; a finished one is rounded, as the
  // engine's own "Worked for" line rounds it.
  const held = started === null ? await read($, lastTurnMs) : null
  const turnMs = started !== null ? now - started : held === null ? null : Math.round(held / 1000) * 1000
  if (turnMs === null) {
    if (isCurrent()) await update($, clockText, () => null)
    return
  }
  const sessionStart = bash.sessionStartedAt ?? (await read($, sessionStartedAt))
  const session = sessionStart === null ? '' : ` · session ${formatDuration((now - sessionStart) / 1000)}`
  const text = `⏱ ${formatDuration(turnMs / 1000)}${session}`
  if (isCurrent()) await update($, clockText, () => text)
}

function startTicking($: EngineInterface): void {
  ticker?.cancel()
  let ticks = 0
  const mine: Timer = $.clock.every(TICK_MS, () => {
    paint($, () => ticker === mine).catch(() => undefined)
    ticks += 1
    if (ticks % PANE_EVERY_TICKS === 0) {
      isPaneOpen($)
        .then(isOpen => (isOpen ? loadPane($) : false))
        .catch(() => undefined)
    }
  })
  ticker = mine
}

function stopTicking(): void {
  ticker?.cancel()
  ticker = undefined
}

// Ask bash for everything the pane draws, and keep it. Bash measured and
// recorded all of it: this is one run of the plugin's own report, the same
// one a person can run. Returns whether there was an answer.
async function loadPane($: EngineInterface): Promise<boolean> {
  try {
    const sid = await $.session.id()
    const ran = await $.process.run(['bash', `${$.plugin.root}/hooks/scripts/setup.sh`, '--pane'], {
      env: { CLAUDE_CODE_SESSION_ID: sid },
      timeoutMs: 10_000,
    })
    const data = ran.exitCode === 0 ? parsePane(ran.stdout) : undefined
    if (data === undefined) return false
    await update($, pane, () => data)
    return true
  } catch {
    return false
  }
}

const isPaneOpen = async ($: EngineInterface): Promise<boolean> => (await $.ui.panes()).some(p => p.id === PANE)

// What the look is read from. An older Claude Code refuses a module that
// hands `$` itself to an imported function, so each call is spelled out here.
const lookPort = ($: EngineInterface): LookPort => ({
  config: { list: () => $.config.list() },
  env: {
    get: async (name: string) => {
      switch (name) {
        case 'COLORTERM':
          return $.env.get('COLORTERM')
        case 'TERM':
          return $.env.get('TERM')
        case 'WT_SESSION':
          return $.env.get('WT_SESSION')
        case 'TMUX':
          return $.env.get('TMUX')
        case 'CLAUDE_CODE_TMUX_TRUECOLOR':
          return $.env.get('CLAUDE_CODE_TMUX_TRUECOLOR')
        default:
          return undefined
      }
    },
  },
  session: { version: () => $.session.version() },
})

// Transparent: the pane lies on the terminal's own background, as the
// conversation beside it does. A build that does not take the colour gets
// the pane without it.
async function openPane($: EngineInterface): Promise<boolean> {
  const seen = await readLook(lookPort($))
  await update($, look, () => seen)
  const args = { id: PANE, title: PANE_TITLE }
  // Wide enough for a list and its detail side by side; the surface gives
  // what it has, and the layout stacks them when that is less.
  const opened = await $.ui.open({ ...args, backgroundColor: 'transparent', columns: PANE_COLUMNS }).catch(() => $.ui.open(args))
  return opened.isPlaced
}

// What the last drawing laid out: how far the marker can go, and what the
// marked row opens. Lost on a reload and set again by the next drawing.
let drawn: { count: number; open?: Target } = { count: 0 }

// The setting the marker stands on, on the Settings tab.
async function markedSetting($: EngineInterface): Promise<PaneSetting | undefined> {
  const data = await read($, pane)
  const view = await read($, paneView)
  if (data === null || view.tab !== 'settings' || data.settings.length === 0) return undefined
  return data.settings[Math.min(view.marker, data.settings.length - 1)]
}

// Change one setting, through the plugin's own setup.sh: it validates the
// value with the code the hooks read it with, and --only changes that one
// line of the person's config and no other. What it came to, or why it was
// refused, is kept for the tab to show.
async function writeSetting($: EngineInterface, setting: PaneSetting, value: string): Promise<void> {
  const said = value === '' ? (setting.empty ?? '') : value
  let note: string
  if (said === '') note = `${setting.key} needs a value.`
  else {
    try {
      const ran = await $.process.run(['bash', `${$.plugin.root}/hooks/scripts/setup.sh`, '--only', `--${setting.flag}=${said}`], { timeoutMs: 10_000 })
      if (ran.exitCode === 0) {
        note = `${setting.key} is now ${said}. It applies from the next message.`
        if (setting.isPinned) note += ' A project config sets it too, and wins here.'
      } else {
        const why = `${ran.stderr ?? ''}\n${ran.stdout}`.split('\n').find(l => l.trim() !== '')
        note = why ?? `${setting.key} was not changed.`
      }
    } catch (err) {
      note = `${setting.key} was not changed: ${String(err)}`
    }
  }
  await update($, paneView, v => ({ ...v, editing: null, note }))
  await loadPane($)
}

// A press, by the id of what was pressed: a tab, a key of the bar, reload.
async function pressed($: EngineInterface, id: string): Promise<void> {
  if (id === 'reload') {
    await loadPane($)
    return
  }
  if (id.startsWith('tab-') || id.startsWith('key-')) {
    const tab = TABS.find(t => t.id === id.slice(4))?.id
    if (tab !== undefined) await update($, paneView, v => ({ ...v, tab, marker: 0, editing: null, note: null }))
    return
  }
  if (id === 'order') {
    await update($, paneView, v => ({ ...v, isByTime: !v.isByTime, marker: 0 }))
    return
  }
  if (id === 'down' || id === 'up') {
    const last = Math.max(0, drawn.count - 1)
    await update($, paneView, v => ({ ...v, editing: null, marker: Math.max(0, Math.min(last, Math.min(v.marker, last) + (id === 'down' ? 1 : -1))) }))
    return
  }
  if (id === 'change' || id === 'type' || id === 'default') {
    const setting = await markedSetting($)
    if (setting === undefined) return
    if (id === 'default') return writeSetting($, setting, setting.def)
    // A value from a list moves to the next one; a value with no list is typed.
    if (id === 'change' && setting.values.length > 0) {
      const next = setting.values[(setting.values.indexOf(setting.value) + 1) % setting.values.length] ?? ''
      return writeSetting($, setting, next)
    }
    await update($, paneView, v => ({ ...v, editing: v.editing === setting.key ? null : setting.key }))
    return
  }
  if (id === 'open' && drawn.open !== undefined) {
    const data = await read($, pane)
    const turn = drawn.open.turn
    if (data !== null) await update($, paneView, v => ({ ...v, tab: 'turns' as PaneTab, marker: markerOfTurn(data, v.isByTime, turn) }))
  }
}

let redraw: Timer | undefined
// Looked up once per call, when it has run MIN_BAND_S; lost on reload, then
// looked up again. null means "looked, nothing usual".
const usualByCall = new Map<string, number | null>()
const cacheKey = (call: LiveCall) => `${call.id}@${call.startedAt}`

// The band's elapsed time moves with the clock, not with state, so while
// anything runs it is redrawn each second.
function syncRedraw($: EngineInterface, isRunning: boolean): void {
  if (isRunning && !redraw) {
    redraw = $.clock.every(TICK_MS, () => $.ui.invalidate('ui.render'))
  } else if (!isRunning && redraw) {
    redraw.cancel()
    redraw = undefined
  }
}

async function usualFor($: EngineInterface, call: LiveCall, project: string | undefined): Promise<number | undefined> {
  if (!call.key) return undefined
  const k = cacheKey(call)
  if (!usualByCall.has(k)) {
    usualByCall.set(k, usualSeconds(await readCommandsFile(hostOf($)), project, call.key) ?? null)
  }
  return usualByCall.get(k) ?? undefined
}

type Slow = { call: LiveCall; elapsed: number; usual?: number }

// The calls among these that are slow, longest first. Most redraws are of
// short calls, so they are answered before any file is read.
async function slowCalls($: EngineInterface, calls: readonly LiveCall[]): Promise<Slow[]> {
  const now = await $.clock.now()
  const candidates = calls.filter(c => !c.isAsked && now - c.startedAt >= MIN_BAND_S * 1000)
  if (candidates.length === 0) return []
  const bash = await bashState($)
  if (!bash.isOn) return []
  const slow: Slow[] = []
  for (const call of candidates) {
    const elapsed = (now - call.startedAt) / 1000
    const usual = bash.isCommandMemoryOn ? await usualFor($, call, bash.project) : undefined
    // A known usual time is the better measure, so it alone decides; the
    // slow-tool threshold is for calls with no history, in whole seconds as
    // bash's own note counts them.
    const isSlow =
      usual !== undefined
        ? elapsed > Math.max(USUAL_FACTOR * usual, MIN_BAND_S)
        : bash.slowToolAfter > 0 && Math.floor(elapsed) >= bash.slowToolAfter
    if (isSlow) slow.push({ call, elapsed, usual })
  }
  return slow.sort((a, b) => b.elapsed - a.elapsed)
}

// `1m10s`, and `usually ~40s` when the command has a usual time.
function describe(slow: Slow): string[] {
  const parts = [formatDuration(slow.elapsed)]
  // A median under a second floors to 0, which is no duration to quote.
  if (slow.usual === 0) parts.push('usually under 1s')
  else if (slow.usual !== undefined) parts.push(`usually ~${formatDuration(slow.usual)}`)
  return parts
}

export function registerLive(on: On): void {
  on('session.start', async ($, e, next) => {
    const now = await $.clock.now()
    await update($, sessionStartedAt, v => v ?? now)
    // A reload mid-turn: the turn and its calls are still in $.state, while
    // this environment's timers are new. Start them again.
    if ((await read($, turnStartedAt)) !== null) startTicking($)
    syncRedraw($, (await read($, running)).length > 0)
    // A surface that refuses the command still gets its session; the reason
    // goes to the debug log, where "why is there no /timestamps" gets asked.
    await $.command
      .register({
        name: 'timestamps',
        description: 'Where this session\'s time went: a dashboard, turn by turn',
        argumentHint: '[turns|commands|checks|told|history|settings|doctor]',
      })
      .catch(err => $.ui.log(`/timestamps was not registered: ${String(err)}`))
    return next(e)
  })

  // /timestamps opens the pane and closes it again; /timestamps turns (or any
  // tab's name, or the start of it) opens it on that tab.
  on('command.run', { command: 'timestamps' }, async ($, e) => {
    const wanted = e.args.trim().toLowerCase()
    const tab = wanted === '' ? undefined : TABS.find(t => t.id === wanted || t.full.toLowerCase().startsWith(wanted))
    if (wanted !== '' && tab === undefined) {
      return { text: `No tab called "${wanted}". The tabs are ${TABS.map(t => t.id).join(', ')}.` }
    }
    if (tab === undefined && (await isPaneOpen($))) {
      await $.ui.close({ id: PANE }).catch(() => undefined)
      return { text: 'Timestamps pane closed.' }
    }
    if (tab !== undefined) await update($, paneView, v => ({ ...v, tab: tab.id, marker: 0 }))
    if (!(await loadPane($))) return { text: 'Timestamps could not read this session. It needs jq; /timestamps:configure says what is missing.' }
    return {
      text: (await openPane($))
        ? 'Timestamps pane opened. ctrl+x tab gives it the keys.'
        : 'Timestamps pane is ready and shows once there is room for it.',
    }
  })

  on('ui.render', { component: 'Pane', requestId: PANE }, async ($, e) => {
    const ui = $.ui.resolve(e)
    const { Box, Button, Text } = ui
    // Every surface but mobile has a text field; there a value is changed from its list or by hand.
    const Input = 'Input' in ui ? ui.Input : undefined
    const data = await read($, pane)
    const view = await read($, paneView)
    const columns = Math.max(1, e.props.bodyColumns)
    const height = Math.max(8, e.props.scroll?.bodyRows ?? 24)
    const laid = paneLayout(data, view, columns, height, clockOf(data?.tz))
    drawn = { count: laid.count, open: laid.open }
    const seen = await read($, look)
    const set = chooseForPane({ theme: seen.theme, surface: e.surface, depth: seen.depth })
    // Quiet text on the lit row has a colour of its own, to stay readable there.
    const quiet = (s: Segment) => (s.bg === 'selected' ? 'quietSelected' : 'quiet')
    const style = (s: Segment) => ({
      // An older Claude Code refuses `mono`, and draws nothing over it.
      ...(e.surface !== 'terminal' && seen.canScroll ? { mono: true } : {}),
      ...paintOf({ text: s.text, tone: s.dim ? quiet(s) : s.color, fill: s.bg, bold: s.bold }, set),
    })
    // A press is a Button; one drawn out of sight is there for its hotkey
    // alone. Everything else is text, cut at the row's edge.
    const piece = (s: Segment, i: number) => {
      const field = s.field
      if (field !== undefined && Input !== undefined) {
        return (
          <Box key={`field-${field.id}`} width={Math.max(1, [...s.text].length)} flexShrink={0}>
            <Input
              key={field.id}
              value={field.value}
              placeholder={field.placeholder}
              submitLabel="set"
              autoFocus
              onSubmit={async (value: string) => {
                const setting = await markedSetting($)
                if (setting !== undefined) await writeSetting($, setting, value.trim())
              }}
            />
          </Box>
        )
      }
      const press = s.press
      if (press !== undefined && s.hidden === true) {
        return (
          <Box key={`hidden-${press.id}`} display="none">
            <Button key={press.id} plain label={press.label} {...(press.hotkey === undefined ? {} : { hotkey: press.hotkey })} onPress={() => pressed($, press.id)} />
          </Box>
        )
      }
      if (press !== undefined) {
        return (
          <Button key={press.id} plain {...(press.hotkey === undefined ? {} : { hotkey: press.hotkey })} onPress={() => pressed($, press.id)}>
            <Text wrap="truncate-end" {...style(s)}>
              {/* Claude Code writes the key itself, `r: ` before what the button holds. */}
              {press.hotkey !== undefined && s.text.startsWith(`${press.hotkey}: `) ? s.text.slice(press.hotkey.length + 2) : s.text}
            </Text>
          </Button>
        )
      }
      return (
        <Text key={`t${i}`} wrap="truncate-end" {...style(s)}>
          {s.text}
        </Text>
      )
    }
    const line = (row: Row) => {
      const shown = row.segments.filter(s => s.text !== '' || s.press !== undefined)
      // A blank row still takes its line: the space between sections is part of the page.
      const isBlank = shown.every(s => s.hidden === true)
      return (
        <Box key={row.key} flexDirection="row" width={columns} height={1} overflow="hidden">
          {isBlank ? [<Text key="blank"> </Text>, ...shown.map(piece)] : shown.map(piece)}
        </Box>
      )
    }
    return (
      <Box key="timestamps-pane" flexDirection="column">
        {laid.rows.map(line)}
      </Box>
    )
  })

  // A theme picked while the pane is open.
  on('config.set', { key: 'theme' }, async ($, e, next) => {
    const done = await next(e)
    const theme = done.value
    if (done.deny === undefined && typeof theme === 'string') await update($, look, was => ({ ...was, theme }))
    return done
  })

  // A /clear ends the conversation without a new session.start: the session
  // total starts again from here until bash stages the new conversation's.
  on('session.end', async ($, e, next) => {
    if (e.reason === 'clear') {
      const now = await $.clock.now()
      await update($, sessionStartedAt, () => now)
      turnBash = undefined
    }
    return next(e)
  }).catch(($, e, next) => next(e))

  on('turn.start', async ($, e, next) => {
    const now = await $.clock.now()
    // Only the main loop raises turn.start (a subagent's run raises none), so
    // each one is a new turn, even if the last one's completion was missed.
    await update($, turnStartedAt, () => now)
    turnBash = await readBashState(hostOf($))
    if (turnBash.isOn) {
      startTicking($)
      await paint($)
    } else {
      stopTicking()
      await update($, clockText, () => null)
    }
    return next(e)
  })

  on('turn.complete', async ($, e, next) => {
    if (e.agentId === undefined) {
      stopTicking()
      await update($, turnStartedAt, () => null)
      await update($, lastTurnMs, () => e.durationMs)
      // The main loop's calls are over when its turn is; one still listed was
      // left behind by a hook that never finished.
      const left = await update($, running, list => list.filter(c => c.agentId !== undefined))
      for (const k of [...usualByCall.keys()]) if (!left.some(c => cacheKey(c) === k)) usualByCall.delete(k)
      syncRedraw($, left.length > 0)
      await paint($)
      // An open pane gains the turn that just ended.
      if (await isPaneOpen($)) await loadPane($)
    }
    return next(e)
  }).catch(($, e, next) => next(e))

  on('tool.call', async ($, e, next) => {
    const input = e as { run_in_background?: unknown; command?: unknown }
    // A background call's duration is only its start-up, and an interactive
    // one's is the person's: neither is ever slow.
    if (e.tool === 'Bash' && input.run_in_background === true) return next(e)
    if (INTERACTIVE.has(String(e.tool))) return next(e)
    // The id is what removes the call again: without one it is not tracked.
    const id = e.tool_use_id
    if (id === undefined) return next(e)
    const key = e.tool === 'Bash' ? cmdKey(input.command) || undefined : undefined
    const startedAt = await $.clock.now()
    const call: LiveCall = { id, tool: String(e.tool), key, startedAt, agentId: e.agentId }
    await update($, running, list => [...list, call])
    syncRedraw($, true)
    try {
      return await next(e)
    } finally {
      const left = await update($, running, list => list.filter(c => c.id !== id))
      usualByCall.delete(cacheKey(call))
      syncRedraw($, left.length > 0)
    }
  }).catch(($, e, next) => next(e))

  // A call that waited on a permission dialog has the person's time in its
  // elapsed time, and no event says when they answered: the live layer leaves
  // it out. The dialog's hook names no call, so the newest unasked one of that
  // tool is the one. The auto-mode classifier raises no dialog, so its
  // approvals stay in.
  on('classic.PermissionRequest', async ($, e, next) => {
    const tool = e.tool_name
    await update($, running, list => {
      const at = list.findLastIndex(c => c.tool === tool && !c.isAsked)
      return at < 0 ? list : list.map((c, i) => (i === at ? { ...c, isAsked: true } : c))
    })
    return next(e)
  }).catch(($, e, next) => next(e))

  // The footer's dim labels, where the clock sits beside the engine's modes.
  on('ui.render', { component: 'SessionMode' }, async ($, e, next) => {
    const text = await read($, clockText)
    if (text === null) return next(e)
    return next({ ...e, props: { ...e.props, modes: [...e.props.modes, text] } })
  }).catch(($, e, next) => next(e))

  // The pill under a running Bash call: its own time, where the person looks.
  on('ui.render', { component: 'ToolProgress' }, async ($, e, next) => {
    const calls = await read($, running)
    const call = calls.find(c => c.id === e.props.tool_use_id)
    if (call === undefined) return next(e)
    const found = await slowCalls($, [call])
    const mine = found[0]
    if (mine === undefined) return next(e)
    const hint = e.props.hint
    const inner = hint.startsWith('(') && hint.endsWith(')') ? hint.slice(1, -1) : hint
    return next({ ...e, props: { ...e.props, hint: `(${describe(mine).join(' · ')} · ${inner})` } })
  }).catch(($, e, next) => next(e))

  // Everything else that runs slow: other tools, and Bash where no pill is
  // drawn (the terminal draws one, the desktop does not).
  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    if (e.props.hasSurvey) return next(e)
    const calls = await read($, running)
    const shown = e.surface === 'terminal' ? calls.filter(c => c.tool !== 'Bash') : calls
    const slow = await slowCalls($, shown)
    const top = slow[0]
    if (top === undefined) return next(e)
    const parts = [top.call.key ?? top.call.tool, ...describe(top)]
    if (slow.length > 1) parts.push(`+${slow.length - 1} more`)
    const { Text } = $.ui.resolve(e)
    return <Text dimColor>{parts.join(' · ')}</Text>
  }).catch(($, e, next) => next(e))
}

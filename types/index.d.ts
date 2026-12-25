export type LiveCall = {
  /** tool_use_id, or a minted id when the call has none */
  id: string
  tool: string
  /** the command-memory key, for a foreground Bash call */
  key?: string
  /** epoch ms */
  startedAt: number
  /** the subagent or teammate loop it runs in; absent on the main loop */
  agentId?: string
  /** it went to a permission prompt, so its elapsed time includes the person's */
  isAsked?: boolean
}

export type PaneOutcome = 'ok' | 'fail' | 'limit'

/** One turn of the session; every time is epoch seconds. */
export type PaneTurn = { n: number; start: number; secs: number; how: 'stop' | 'interrupted' | 'error' | 'running' }

/** A call that took five seconds or more, or was stopped at its limit. */
export type PaneCall = { at: number; ms: number; tool: string; key: string | null; outcome: PaneOutcome; isSubagent: boolean }

/** A check run this session; `changed` is null where it is not known. */
export type PaneCheck = { key: string; outcome: PaneOutcome; at: number; changed: number | null }

/** One command of this project's command memory. */
export type PaneCommand = {
  key: string
  runs: number
  medianMs: number
  lastMs: number
  failed: number
  stopped: number
  limitMs: number
  maxMs: number
}

/** A note the plugin sent the model. */
export type PaneNote = { at: number; kind: string; text: string }

/** A finished session from the history file. */
export type PaneSession = { when: string; secs: number; turns: number; waited: number; idle: number; project: string | null }

/** One setting, as the Settings tab shows and changes it. */
export type PaneSetting = {
  key: string
  /** the setup.sh flag that changes it, without its dashes */
  flag: string
  value: string
  def: string
  /** what it accepts, where that is a list; empty for a value to type */
  values: string[]
  describes: string
  kind: 'toggle' | 'choice' | 'text'
  /** the word that sets it empty on the command line (`local`, `inherit`); null when it cannot be empty */
  empty: string | null
  /** a project config sets it, and wins over the person's own here */
  isPinned: boolean
}

/** One kind of prompt in the main conversation. */
export type PaneWaitKind = { asked: number; denied: number; unmeasured: number; secs: number }

/**
 * How long Claude waited on the person in this session, as far as the pane
 * draws it. `waitedSecs` counts two prompts open at once one time, inside
 * turns only; the kinds and labels are plain sums, so they can come to more.
 */
export type PaneWaited = {
  waitedSecs: number
  kinds: { question: PaneWaitKind; plan: PaneWaitKind; approval: PaneWaitKind }
  /** what the approvals were for, most time first */
  labels: { label: string; secs: number; asked: number }[]
}

/** One label of this project's approvals across sessions. */
export type PaneApproval = { label: string; asked: number; denied: number; typicalMs: number; longestMs: number; last: number }

/** Everything the pane draws, as `setup.sh --pane` reported it (hooks/mod/pane-data.ts). */
export type PaneData = {
  /** epoch seconds the report was made */
  now: number
  project: string | null
  /** false where this session has no record yet: the memory and the history are still there */
  hasSession: boolean
  started: number | null
  elapsed: number
  waiting: number
  away: number
  turns: PaneTurn[]
  calls: PaneCall[]
  checks: PaneCheck[]
  commands: PaneCommand[]
  /** null where waits are not measured, or the setup.sh is older than that */
  claudeWaited: PaneWaited | null
  approvals: PaneApproval[]
  told: PaneNote[]
  history: PaneSession[]
  /** the zone clock times are shown in; null for the machine's own */
  tz: string | null
  settings: PaneSetting[]
  /** the person's config file, and the project config layered on it, if any */
  configFile: string | null
  projectConfig: string | null
  /** what setup.sh --doctor prints, line by line */
  doctor: string[]
}

export type PaneTab = 'overview' | 'turns' | 'commands' | 'checks' | 'told' | 'history' | 'settings' | 'doctor'

/**
 * Where the person is in the pane: the open tab, the marked row in it, the
 * order of its list, the setting whose value is being typed, and what the
 * last change to a setting came to.
 */
export type PaneView = { tab: PaneTab; marker: number; isByTime: boolean; editing: string | null; note: string | null }

/** What decides how the pane is drawn: Claude Code's theme, the terminal's colours, and whether a part of a pane can scroll. */
export type PaneLook = { theme: string | null; depth: 'full' | '256' | 'basic'; canScroll: boolean }

declare module 'claude-code' {
  interface PluginState {
    'timestamps': {
      running: LiveCall[]
      /** epoch ms of the open main turn; null between turns */
      turnStartedAt: number | null
      /** the last main turn's duration, ms; null before the first */
      lastTurnMs: number | null
      /** epoch ms, the mod's own fallback when bash's .start is unreadable */
      sessionStartedAt: number | null
      /** the footer label the clock draws; null draws none */
      clockText: string | null
      /** what the /timestamps pane draws; null until it is first opened */
      pane: PaneData | null
      /** the pane's open tab, marked row and list order */
      paneView: PaneView
      /** what decides the pane's colours, read when it opens */
      look: PaneLook
    }
  }
}

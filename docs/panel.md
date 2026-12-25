# The session panel

Type `/timestamps` to open or close the panel in Claude Code. It requires
a build that loads hooks modules. In Codex, use the [reports](reports.md).

## Investigate a slow turn

1. Press **Ctrl+X**, then **Tab** to focus the panel. On **Overview**, compare
   the time you waited for replies with the time you spent away.
2. Use `j` and `k` to select a long turn. Press `o` to inspect it in **Turns**.
3. Look for a call marked `▲`. In the example below, `sleep` took seven seconds.
   Its usual time was set to three seconds for this demonstration, so even
   a call shorter than a minute stands out.
4. Press `3` for **Commands** to compare earlier runs. A single slow run and
   a command that regularly hits its time limit call for different fixes.

<p align="center">
  <img src="../assets/pane.webp" alt="The Overview tab of the pane, with the time Claude waited and the Waiting on you block" width="760">
</p>

<p align="center">
  <img src="../assets/pane-turns.webp" alt="The Turns tab of the pane, with the marked turn's call beneath the list" width="760">
</p>

## Reading the call list

A call is listed when it took five seconds or more, or was stopped at its
limit. It is marked `▲` when it ran one and a half times its usual time or
more or was stopped at its limit, and `✕` when it failed. A chain of
commands has no single name, so it is listed as several commands, and an MCP tool
goes by its own name, without its server's. "The rest" is a turn's time less its
listed calls, so it includes thinking, writing, shorter calls and any time a
prompt waited on you. It is left out when calls ran side by side and add up to
more than the turn.

In the list of turns, `flags` counts those marks: `▲1` is one call that was
slow or stopped, `✕1` one that failed.

A call made by a subagent says so. Subagents run alongside the turn, so their
calls are in no share of the bar and not in a turn's `in calls`. Their time is
given on a line of its own.

## All eight tabs

| Tab | What it shows |
| --- | --- |
| Overview | The session at a glance: how long it has run, how many turns, how long you waited and were away, how many calls were slow, stopped or failed, and how long Claude waited on you; where the working time went, as one bar with the time and share of each part; the calls that ran well over their usual time; the longest turns; what Claude waited on you for; the checks; the last notes sent to Claude |
| Turns | Every turn with its start, its length and the time its listed calls took, and beside it the marked turn: its calls in the order they ran, each with its usual time, and what no call accounts for |
| Commands | This project's command memory: runs, usual time, longest run, how often a command was stopped or failed, and the marked command's runs in this session; under them, the approvals of this project |
| Checks | Each check run this session, how it ended and how many files have changed since |
| Told Claude | Every note the plugin sent Claude this session, newest first: slow and stopped calls, raised limits, stale checks, turn length, long waits for an answer, and what it said at session start |
| History | Finished sessions by day (time, how long you waited, turns) and by project when `PROJECTS` is on |
| Settings | Every setting with its value, which ones you changed, and which a project config pins; the marked one says what it does and what it accepts. Change it here, without a turn of the model |
| Doctor | What `setup.sh --doctor` finds: the platform, the dependencies, the configuration in force and whether anything is wrong |

## Waiting on you

On **Overview**, `Claude waited` is the time prompts of the main conversation
were open during your turns. It is on the last of the four tiles at the top. The `Waiting on you` block repeats it and lists questions, plans and
approvals, with what was denied (refused by you) or not measured, and the five commands or tools
with the most approval time. These rows are plain sums and can add up to more
than the figure above them. The block appears once something was asked, and a
`-` means every prompt went unmeasured.

On **Commands**, the `Approvals` block lists up to ten commands or tools of this
project by the total time their prompts waited, with how often each asked, the
typical and longest wait, and how many were denied. See
[what is not measured](reports.md#what-is-not-measured).

## Keyboard shortcuts

Press **Ctrl+X**, then **Tab** to move focus to the panel.

| Key | What it does |
| --- | --- |
| `1` to `8` | Open a tab |
| `j`, `k` | Move the marker down and up |
| `o` | On the overview, open the marked turn on the Turns tab |
| `s` | On Turns and Commands, change the order of the list |
| `r` | Read the session again |
| `e` | On Settings, change the marked setting: a switch flips, a choice moves to its next value, anything else opens a field to type in |
| `t` | On Settings, type a value for the marked setting, also where it has a list |
| `d` | On Settings, put the marked setting back to its default |

`/timestamps turns`, or any tab's name or the start of it, opens the pane on
that tab. The pane is read again when a turn ends, and every few seconds while
one runs. It is drawn on the terminal's own background, and in a narrow
terminal the list and its detail stack instead of sitting side by side.

In Claude Code's `dark` and `light` themes the pane has the colours the
AraneaDev panes share. In any other theme, and in a terminal with fewer
colours, it uses the colours of the theme itself.

In the fullscreen layout the pane is docked beside the conversation. In the
classic layout Claude Code seats it above the prompt, in the few rows that are
free there. A pane with less than 60 columns or 32 rows is set tighter, without the
blank rows under its titles. Below 26 rows the figures stand on one line and
the parts of the time bar side by side with their share alone, and below 16
the last blank rows go too.
Either way the pane is exactly as tall as its room, with the keys on its last
row. A page longer than its room is shown through a window that `j` and `k`
move: first through the rows the marker can stand on, then on to the end of
the page, and the keys row says how many rows are out of sight above and
below.

## Change a setting

<p align="center">
  <img src="../assets/pane-settings.webp" alt="The Settings tab of the pane: every setting with its value, and the marked one's description, accepted values and default" width="760">
</p>

A change on the Settings tab is written by `setup.sh --only`, which checks the
value the way the hooks read it and changes that setting's line in your config
and no other: the settings you never touched stay unwritten, so they go on
following the defaults. The tab says what the change came to, or why it was
refused, and it applies from the next message. A setting that a project config
pins is marked `⚑ project`: that file wins in its project, so a change to your
own does nothing there, and the tab says so rather than pretending.

## What gets recorded

The panel draws what the hooks recorded and records nothing itself: one run of
`setup.sh --pane`, which prints everything above as JSON and can be run by
hand. The slow calls and the notes come from two per-session lists the hooks
keep while `LIVE` is on and any of the settings that keep the tool hook awake
is (the notes, `COMMAND_MEMORY`, `CHECK_NOTE` or `TOOL_TIMING`); with all of
those off the pane still shows the turns. Notes about long waits and frequent
approvals are kept with those settings off too, as long as `LIVE` is on. Like the command memory, the list of
calls holds a short key per call, never the command line, and both lists are
cleared when the session ends. On **Overview**, `Waiting on you` comes from the
session's own list of waits, which is cleared then as well. The approvals on
**Commands** come from [the waits file](reports.md#the-waits-file), which is kept
between sessions.

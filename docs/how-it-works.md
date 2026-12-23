# How it works

Claude Code runs eight scripts across eleven hook events. The scripts keep
time locally. Only the [agent notes](agent-notes.md) enter the conversation,
and `INJECT_CONTEXT=false` switches them off.

## Claude Code hooks

| Hook | Job |
| --- | --- |
| `SessionStart` | Check `jq`, prune old state, point a new user at `/timestamps:configure`; tell Claude how long ago this project or conversation was last active, which commands often ask for approval here, and that the skill exists |
| `UserPromptSubmit` | Open the turn, close one that ended without an event, tell Claude the local time |
| `MessageDisplay` | Draw the marker on the first batch of each message |
| `Stop` / `StopFailure` / `Interrupt` | Close the turn and record what it cost. An `Interrupt` from a refused prompt also records that wait |
| `SessionEnd` | Report the summary, record the session, count prompts left open as not measured, trim the waits file, clear its state |
| `PreToolUse`, Bash calls only | Raise the call's time limit when the command memory says it would be stopped, and tell Claude. Changes that one argument and nothing else; never approves a call |
| `PermissionRequest` | Note when an approval, question or plan prompt opened. Prints nothing and never decides |
| `PostToolUse` / `PostToolUseFailure` | Tell Claude when a turn runs long or a call was slow, and after a commit which checks are out of date; with `TOOL_TIMING=on`, record what each call cost and when it ran; record how long the call's prompt waited, and tell Claude after a long wait |

The skill, `skills/time-awareness/SKILL.md`, is plain instructions that Claude
loads when a note arrives or a time question comes up. It adds nothing to a
session until then.

## Timing a turn

A turn is opened by the prompt that started it and closed by the event that
ended it, so what a turn cost is measured once rather than accumulated as its
messages arrive. An interrupted turn ends with `Interrupt`. Claude Code before
2.1.335 does not send it, and there the next prompt closes the turn using the
last message it drew.

`MessageDisplay` fires repeatedly as a message streams. Only the first batch is
stamped, and the rest return nothing at all, which Claude Code treats as "show
the original text". Returning the text unchanged would have meant a wasted
round trip on every batch of every message. The hook decides in the shell,
before `jq` or anything else forks, whether a batch needs stamping at all, so
a later batch costs nothing more than that one check.

Timing state lives in `$TMPDIR/claude-timestamp-<your uid>`, one small file per
session, cleared when the session ends and pruned after seven days. The
directory is created private to you, and one belonging to somebody else is
declined rather than written into.

## Timing a wait

`PermissionRequest` fires when a prompt opens, and the script writes a small
marker with the time, the kind of prompt and a short name for the call. No
event says when you answered. When the call finishes, `PostToolUse` or
`PostToolUseFailure` takes the duration Claude Code reports for the call off the
arrival time, which gives the moment it started, and the wait is what lies
between the marker and that moment. The two are matched on the agent, the tool
and a checksum of the part of the input that stays the same. A call that does
not match claims nothing.

A refused call never finishes. Refusing a prompt of the main conversation with
Esc or a plain "No" sends `Interrupt`, from Claude Code 2.1.335, and the wait
ends there. "No" with a typed explanation sends none. What cannot be timed is counted as not measured, and the
[reports page](reports.md#what-is-not-measured) lists the cases.

## The live layer

Claude Code builds that load hooks modules also run `hooks/mod/`, a TypeScript
module named in `hooks.json` beside the scripts. It measures and records
nothing. It reads what the scripts staged for the session (whether the plugin
and `LIVE` are on, the session's start, the slow-tool threshold, the project)
and the command memory, and draws from them: the `/timestamps` pane, which
lays out what `setup.sh --pane` reports about the session and the settings on
eight tabs, and,
while a turn is still running, a
clock among the dim labels in the footer, and, once a tool passes its usual
time, that time in the line under the call (a Bash call in the terminal) or in
a line above the prompt (any other tool, and the desktop). A call that waited
on a permission dialog, or that asks you a question, is left out: its time is
partly yours, and while it runs nothing says when you answered. While the line above the
prompt shows, it takes the place of anything else a plugin draws there. If the
module fails, or the build has no modules, the plugin behaves exactly as
described above. Codex never loads it.

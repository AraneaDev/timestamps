# Reports and history

Ask Claude how long you've been at this, or how much of it was waiting, and it
answers in the chat, no command needed. The `time-awareness` skill runs one of
the two reports below and answers from its numbers: `--session` for the
session you are in, `--stats` for the ones already recorded.

## Choose a report

| Question | Command | Scope |
| --- | --- | --- |
| How long have I waited in this session? | `--session` | Active session, including breaks |
| Which turn took longest? | `--turns` | Individual turns in the active session |
| How long does this command usually take? | `--commands` | Recorded runs in this project |
| Which commands keep asking for approval, and how long did the answers take? | `--commands` | Prompts recorded in this project |
| Where did the turn time go? | `--session` | Turns of the active session |
| How long did I wait over the last seven days? | `--stats --since=7d` | Finished sessions in the last seven days |

The examples use the plugin root provided to Claude Code hooks. In a checkout
of Timestamps, run `bash hooks/scripts/setup.sh` from the repository root
with the same options. The live `--session` and `--turns` commands look up
`CLAUDE_CODE_SESSION_ID`. If your shell lacks that variable, use `--stats`
after the session ends to check totals.

## Finished sessions

```bash
bash "$CLAUDE_PLUGIN_ROOT/hooks/scripts/setup.sh" --stats
```

<p align="center">
  <img src="../assets/stats.webp" alt="Totals across recorded sessions, with how long Claude waited by kind of prompt" width="660">
</p>

By default, the plugin appends each finished session to
`~/.claude/claude-timestamp-history.tsv`. It keeps the latest 200 sessions.
Change `HISTORY_LIMIT` to keep a different number.

The file holds timings only: five numbers and a date per session, plus the
optional columns below. The date is
in whatever timezone you pinned, the same one the markers use, so a session you
watched happen on the 22nd is recorded on the 22nd. No message text, no tool
arguments, and no paths. With `PROJECTS=on` each row also carries the project's
directory name, never the path above it, and with `TOOL_TIMING=on` a list of
which tools took how long. With `WAIT_TIMING=on`, the default, a session with a
measured wait also carries a ninth column: the seconds and the number of prompts
for each kind, approval, question and plan. An older version of the plugin
counts rows with nine columns as unreadable, which matters only if you
downgrade. Switch the record off entirely with `HISTORY=off`.

With those two settings on, the same file answers which project took the week
and which tool took the waiting:

```bash
bash "$CLAUDE_PLUGIN_ROOT/hooks/scripts/setup.sh" --stats --since=7d
bash "$CLAUDE_PLUGIN_ROOT/hooks/scripts/setup.sh" --stats --project=timestamps
```

`--stats` also shows `Claude waited`: how long Claude waited for you, split into
questions, plans and approvals, with the number of prompts answered or denied. A denied prompt is one you refused.
It adds up the sessions that recorded it, subagent prompts included, and follows
`--since` and `--project`.

## Current session and turns

`--stats` only sees sessions that have already ended. For the one still
running, `--session` reports how long this session has run, from inside
Claude Code:

```bash
bash "$CLAUDE_PLUGIN_ROOT/hooks/scripts/setup.sh" --session
```

`--turns` lists the session one turn at a time: when each started, how long it
took, and, with `TOOL_TIMING` on, which tool took most of it. Add `--json` to
`--session` or `--turns` for the same data in a form a script, or Claude, can
read.

```bash
bash "$CLAUDE_PLUGIN_ROOT/hooks/scripts/setup.sh" --turns
bash "$CLAUDE_PLUGIN_ROOT/hooks/scripts/setup.sh" --session --json
```

## Time Claude waited on you

In Claude Code, the plugin times how long each approval, question and plan
prompt stays open. In `--session`, `you waited` is the time you waited for
replies. The lines under `turn time` are the other direction:

| Line | What it counts |
| --- | --- |
| `turn time` | Closed turns plus the one still running, so it can differ from `you waited`, which covers closed turns |
| `tools running` | The time at least one call of the main conversation was running and no prompt was open. Needs `TOOL_TIMING=on` |
| `waited on you` | The time at least one prompt of the main conversation was open during a turn, also if a tool was running then |
| `questions`, `plans`, `approvals` | Each kind's prompts added up, with how many were asked, denied and not measured. Under `approvals`, the five commands or tools with the most time |
| `everything else` | The rest of the turn time: the model, hooks and auto-mode checks, and whatever is not shown apart |
| `subagent prompts` | Prompts raised inside subagents, outside the split |

<p align="center">
  <img src="../assets/session-report.webp" alt="The live report for a session, with turn time split into tools running, waiting on you and everything else" width="660">
</p>

The kind and command rows are plain sums, so prompts that overlapped can add up
to more than `waited on you`. Tool time from before you switched `TOOL_TIMING`
on lands under `everything else`. A line with nothing to show is left out, and
the breakdown appears once a prompt was recorded or `TOOL_TIMING` is on.
`--session --json` carries the same figures as `claude_waited`, which is `null`
with `WAIT_TIMING=off` and in Codex.

`--commands` adds an `approvals` table for the project: per command or tool, how
often it was asked and denied, the typical and longest wait, and when it last
asked, most time first. Prompts that were not measured are left out of it.
`--project=all` covers every project, and `--json` gives the table as
`approvals`.

### What is not measured

These are counted as not measured, without a time:

- a refused prompt inside a subagent, counted when the session ends;
- "No" with a typed explanation, after which Claude goes on in the same turn;
- any refusal before Claude Code 2.1.335;
- a prompt still open when its turn or the session ends;
- an older prompt still open when you refuse a newer one, or when the same call
  asks again;
- a prompt whose call reports no duration.

The opposite can happen too, though rarely. After "No" with a typed explanation,
if Claude runs the identical call later in the same turn and it does not ask,
the time in between is recorded as a wait.

Network prompts of sandboxed commands are not seen at all, and neither is
anything in Codex. Waits under one second are left out, counts included. On bash
older than 5, the macOS default, waits are accurate to about a second.

### The waits file

Waits are kept in `~/.claude/claude-timestamp-waits.tsv`, one tab-separated line
per prompt, for prompts raised inside a project:

| Column | What it holds |
| --- | --- |
| 1 | When the wait ended or was given up on, in seconds since 1970 |
| 2 | The project's name |
| 3 | `approval`, `question` or `plan` |
| 4 | The command's short name, as in the command memory, or `Bash (other)`; for any other tool, its name |
| 5 | The wait in milliseconds, or `-` when not measured |
| 6 | `answered`, `denied` or `unmeasured` |

It never holds question text, answers or full command lines. A short secret
typed as a bare argument can end up in a command's short name, as in the
[command memory](#command-memory). The project's name is stored here even with
`PROJECTS=off`.

When a session ends, lines older than 90 days are dropped and at most 5,000 are
kept, of which at most 1,000 not measured. Delete the file to forget them all:

```bash
rm ~/.claude/claude-timestamp-waits.tsv
```

The totals per kind of finished sessions stay in the history file,
`~/.claude/claude-timestamp-history.tsv`.

`WAIT_TIMING=off` stops the measuring. What was already recorded stays, and
`--commands` and `--stats` still show it; `--stats` reads it from the history
file.

## The pane

In Claude Code, open `/timestamps` for an interactive view. The
[panel guide](panel.md) covers the tabs, keyboard shortcuts and call list.

## Checks

`--session` also lists the checks run in the session, newest first: when each
ran, how it ended, and how many files in the work tree have changed since.
`--session --json` carries them as `checks`, with `changed` null where it is
not known.

## Command memory

`--commands` shows what the duration memory knows: how long each Bash command
usually takes in this project, from its last 20 runs, how many of them failed
and how many were stopped at their time limit. A stopped run is counted in its
own column and left out of the median, because it lasted as long as the limit
and not as long as the command. Commands are stored by
a short key, the program and at most two plain arguments (`npm test`,
`bash tests/run.sh`): never the full command line, quoted text, a flag, a URL,
a host, an absolute or home path, or anything `echo` and `printf` print. Long
token-shaped words are dropped too, but a short secret typed as a bare
argument can still end up in a key, so prefer an environment variable or a
file for those.

A call is remembered only when one command in it can have taken the time.
Setup and status reports around it are ignored (`cd`, `export`, `source`,
`echo`, `true`), and `timeout`, `nohup` and `stdbuf` are seen through, so
`cd app && timeout 300 npm test | tail -5` counts as `npm test`. A chain of
two commands, a loop, a multi-line script, `xargs` and `bash -c '...'` are not
remembered: one call has one duration, and the report would rather miss a
command than time the wrong one.

The file is `~/.claude/claude-timestamp-commands-v2.tsv`; `COMMAND_MEMORY=off`
stops recording, and deleting the file forgets everything. The memory kept by
earlier versions named the wrong command for chains and could not be
corrected, so it is not carried over; its file,
`~/.claude/claude-timestamp-commands.tsv`, is removed when a session ends.

```bash
bash "$CLAUDE_PLUGIN_ROOT/hooks/scripts/setup.sh" --commands
bash "$CLAUDE_PLUGIN_ROOT/hooks/scripts/setup.sh" --commands --project=all
```

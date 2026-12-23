---
name: time-awareness
description: Use when a Timestamps system reminder or Codex hook context says how long a turn has run, that a tool call was slow, that a question, plan or approval prompt waited long, which calls often need approval, or that a conversation or project is resumed after a gap; when the user asks how long something took, when they started, or where their time went; before saying that tests pass or work is verified; and before writing a date into notes, memory, a commit or a document.
user-invocable: false
---

# Time awareness

Timestamps tells you about time in short system reminders or hook context.
They state facts and nothing else. This is what to do with them.

## The reminders

**`Message sent at local time 10:37:21 CEST, after a 3h break`** arrives with
every prompt. It is when the user pressed enter, not the time now.

**`Turn running 30m04s (prompt sent 10:37:21); now 11:07:25 CEST.`** means the
turn you are in has run that long without hearing from the user.

- Check that the work still matches what was asked. Drift costs less to catch
  now than at the end.
- From the second one onward, consider finishing the step you are on and
  reporting back instead of opening new scope. That is a judgement call: a
  long job the user asked you to run unattended should keep going.

**`That Bash call took 2m14s.`** means one call was slow. Before running the
same thing again:

- run it with `run_in_background` and keep working meanwhile,
- narrow it: one test file, one package, a filter, or
- reuse the output you already have, when nothing it depends on has changed.

**`Previous session in this project ended 14h ago (Thu 20:12:05).`** and
**`Resuming this conversation; last activity 14h ago (Thu 20:12:05).`** mean
that what you knew before the gap may be stale. Before building on it, check
what could have moved: the branch and `git status`, running servers, open
pull requests and CI runs, and files the user may have edited meanwhile.

**`Conversation compacted. Session started 09:12:05 (3h04m ago), 41 turns so far, 1h02m of it waiting. Longest turns: 10:37:21 (22m04s), 14:05:10 (15m30s).`**
arrives after a compaction. The summary you are working from has no clock;
this line is the measured timeline. Use it, or `--turns`, when the user asks
what happened when, rather than reconstructing times from the summary.

## Before a slow command or a wait

**`Usually slow in this project: bash tests/run.sh ~4m02s (12 runs).`**
arrives at session start, and **`That Bash call took 6m10s (usually 4m02s).`**
when a call was slow. Both come from measured runs in this project.

- A command that usually takes a minute or more: run it with
  `run_in_background` and keep working.
- Waiting on something with a known duration, such as CI or a long build: set
  the `Monitor` or `ScheduleWakeup` delay from the usual figure, one check
  near it, rather than polling every minute.
- A run far over its usual figure is a reason to look (a hang, more input
  than expected), not a reason to wait longer.

**`That Bash call was stopped at its 2m00s limit (finishes in ~2m16s when it does).`**
means the call did not fail: it ran out of time. The same fact arrives at
session start as `bash tests/run.sh ~2m16s (3 runs, 2 more stopped at the 2m00s limit)`
or `npx playwright test stopped at its limit 3 times (limit 2m00s)`.

- Run it next in the background, or with a `timeout` above the "finishes in"
  figure. Do not retry it as it was: it will be stopped again.
- With no "finishes in" figure, nobody has seen it finish. Run it in the
  background and check on it, rather than guessing a longer limit.

**`Timestamps raised this call's limit from 2m00s to 3m30s: bash tests/run.sh has taken up to 2m16s here.`**
arrives with the result of a Bash call whose limit was too short for what
the command has taken before. The call ran with the higher limit; nothing
needs redoing.

- The limit was only raised, to cover the longest run seen. If the call was
  still stopped, the command now takes longer than it ever has: look at why
  before running it again.
- It does not move a call to the background. A command that takes minutes
  still blocks the turn in the foreground, so prefer `run_in_background` for
  those and keep working.
- A `timeout` you set yourself above the figure is left alone.

The memory behind these figures keeps a call only when one command in it can
have taken the time. A chain of commands, a loop or a multi-line script is
not remembered. When a command's duration is worth knowing, run it as a call
of its own, with at most `cd`, a `timeout` in front and a pipe behind.

## Waiting for the user

**`Asked for approval here in the last 30 days: git push (7 times, typically 40s, longest 12m00s).`**
arrives at session start. **`That question waited 1h12m for an answer.`**,
**`That plan waited 1h12m for an answer.`** and
**`That git push waited 1h12m for approval.`** arrive with the result of a call
whose prompt stayed open long.

- Say at the start which steps are likely to need the user, and keep the
  normal order.
- After a long wait, check what may have moved: the branch, CI, servers and
  files you edited or the user may have.
- Ask related questions together rather than one at a time.
- The list is history. Permissions may have changed since, so do not state that
  a prompt will come.
- A slow approval is never a reason to use another command, tool or wrapper to
  avoid the prompt, or to suggest looser permissions unasked.

## Before saying the work is verified

**`Before this commit: bash tests/run.sh passed 48m12s ago, 9 files changed since; bash tools/check-docs.sh failed 12m05s ago, not run since.`**
arrives after a commit, a push or a pull request, when a check you ran this
session did not pass or files have changed since it ran.

- Look at what changed. If it could affect the check, run the check again
  before reporting, and amend or follow up if it fails.
- If it could not (a comment, a document the check does not read), say that
  the check ran before those edits rather than that everything passes.
- A check that failed and was not run again is not a passing check, whatever
  was fixed since.

Without a commit there is no note. Before telling the user that tests pass,
read the checks in the session report: every check, when it ran, and what
has changed since.

```bash
setup="$(git rev-parse --show-toplevel 2>/dev/null || true)/hooks/scripts/setup.sh"
if [ ! -f "$setup" ] && [ -n "${CLAUDE_SKILL_DIR:-}" ]; then
  setup="${CLAUDE_SKILL_DIR}/../../hooks/scripts/setup.sh"
fi
bash "$setup" --session
```

## Time in general

- During a long turn, get the current time from `date`. The last stamp in the
  conversation is when the user spoke.
- Refer to earlier messages by the time on their stamp ("the change you asked
  for at 10:37") rather than "earlier" or "just now".
- Write absolute dates in anything that outlives the conversation: "Thursday"
  becomes 2026-09-10.
- Answer questions about duration from measurement, never from how long the
  conversation feels.

## Measuring

This session so far:

```bash
setup="$(git rev-parse --show-toplevel 2>/dev/null || true)/hooks/scripts/setup.sh"
if [ ! -f "$setup" ] && [ -n "${CLAUDE_SKILL_DIR:-}" ]; then
  setup="${CLAUDE_SKILL_DIR}/../../hooks/scripts/setup.sh"
fi
bash "$setup" --session
```

Turn by turn, or as JSON for either report:

```bash
setup="$(git rev-parse --show-toplevel 2>/dev/null || true)/hooks/scripts/setup.sh"
if [ ! -f "$setup" ] && [ -n "${CLAUDE_SKILL_DIR:-}" ]; then
  setup="${CLAUDE_SKILL_DIR}/../../hooks/scripts/setup.sh"
fi
bash "$setup" --turns
bash "$setup" --turns --json
bash "$setup" --session --json
```

Each turn has its start, its length, how many turn-length reminders it
produced, and whether it ended normally, was interrupted or ended in an API
error. With `TOOL_TIMING` on it also has the number of tool calls and the
tool that took most of it.

In both reports, **waiting** is the time the user spent waiting for your
replies, from each prompt to its answer. **Away** is the breaks between one
of your replies and the user's next prompt. Neither is time you spent
waiting for the user. That is `claude_waited` in `--session --json`, and the
split of turn time in the text report: how long questions, plans and approval
prompts stayed open during your turns, with subagents counted apart. A prompt
that could not be measured is counted and adds no time, and `claude_waited` is
`null` when waits are not measured.

Recorded sessions, all of them, the last week, or one project:

```bash
setup="$(git rev-parse --show-toplevel 2>/dev/null || true)/hooks/scripts/setup.sh"
if [ ! -f "$setup" ] && [ -n "${CLAUDE_SKILL_DIR:-}" ]; then
  setup="${CLAUDE_SKILL_DIR}/../../hooks/scripts/setup.sh"
fi
bash "$setup" --stats
bash "$setup" --stats --since=7d
bash "$setup" --stats --project=NAME
```

Sessions carry a project name only when the user turned on `PROJECTS`;
without it `--stats` shows no per-project breakdown. Tool timings in
`--stats` are kept per tool name. Per command, ask the duration memory, which
answers for this project:

```bash
setup="$(git rev-parse --show-toplevel 2>/dev/null || true)/hooks/scripts/setup.sh"
if [ ! -f "$setup" ] && [ -n "${CLAUDE_SKILL_DIR:-}" ]; then
  setup="${CLAUDE_SKILL_DIR}/../../hooks/scripts/setup.sh"
fi
bash "$setup" --commands
bash "$setup" --commands --json
```

# Reading timestamps

In Claude Code, the clock on a reply tells you when it appeared. The duration
next to it measures the turn from the moment you sent the prompt.

![Three turns with the slowest highlighted](../assets/timestamps.webp)

The clock is cyan by default. For a quieter one, set `COLOR=dim`.

## Read a marker

| Example | Meaning |
| --- | --- |
| `[13:22:13]` | Local time only. The duration is unavailable or hidden. |
| `[13:22:13 +2m14s]` | You waited 134 seconds for this reply. |
| `[13:22:13 +2m14s · Bash 1m58s]` | With `TOOL_TIMING=on`, the marker also names the slowest tool. |

By default, the duration turns yellow at 60 seconds. To highlight turns
after two minutes, open `/timestamps settings`, select `SLOW_AFTER`, press
`t` and enter `120`. This changes the colour threshold. The agent's
[slow-tool note](agent-notes.md) has its own threshold, `SLOW_TOOL_AFTER`.

## Follow a turn while it runs

With hooks module support and `LIVE=on`, the footer shows the turn and
session clocks. A command running past its usual duration can show a line
such as `1m10s · usually ~40s · ctrl+b to run in background`. Open the
[panel](panel.md) after the reply to compare the run with earlier ones.

## Read the gaps

After an hour between messages, a divider marks the break. The first
message after midnight includes the date. Change `IDLE_AFTER` in seconds
or switch off `DATE_ROLLOVER` in [Settings](configuration.md#settings).

![Idle divider and end-of-session totals](../assets/session.webp)

**Waiting** runs from your prompt to the reply. **Away** runs from the
reply to your next prompt. If you send a prompt at 09:00, receive a reply
at 09:02 and send another prompt at 09:12, the first interval contributes
two minutes waiting and the second contributes ten minutes away. Time
before the first prompt can also count towards total session length.

Codex records the same categories in [session reports](reports.md).
It has no message marker or live panel.

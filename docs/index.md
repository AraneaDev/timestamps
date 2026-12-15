---
layout: home
hero:
  name: Timestamps
  text: Where did the time go?
  tagline: See the time and duration of each reply in Claude Code. Track slow commands and review session totals in Claude Code and Codex.
  actions:
    - theme: brand
      text: Install
      link: /install
    - theme: alt
      text: Explore the panel
      link: /panel
---

![Example timestamp markers on Claude Code replies](../assets/markers.webp)

## Read one slow reply

`[13:22:13 +2m14s · Bash 1m58s]`

The reply appeared at **13:22:13**. You waited **134 seconds** for the turn. Bash was the slowest tool at **118 seconds**. The tool time is part of the turn, so adding it again would overstate the wait.

[Read the markers](./timestamps.md) or [enable tool timing](./configuration.md) to include the slowest tool on your replies. [Watch three turns in Claude Code](../assets/timestamps.webp).

## Was this command unusually slow?

![The Turns panel shows a selected turn and its tool timings](../assets/pane-turns.webp)

In Claude Code, open `/timestamps`. Press **Ctrl+X**, then **Tab** to focus the panel. Select the turn and press **O** to inspect it. Press **3** to compare earlier runs of the command.

In Codex, use the [reports](./reports.md) to compare finished sessions across projects. The [settings guide](./configuration.md) covers timezone, display format and slow-turn thresholds.

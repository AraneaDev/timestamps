# Timestamps

See when Claude Code replied and how long you waited. A turn that took
2 minutes and 14 seconds looks like `[13:22:13 +2m14s]`. Slow turns change
colour and long breaks get a divider.

[Documentation](https://araneadev.github.io/timestamps/) · [Reading timestamps](https://araneadev.github.io/timestamps/timestamps.html) · [Panel guide](https://araneadev.github.io/timestamps/panel.html) · [Settings](https://araneadev.github.io/timestamps/configuration.html)

<img src="assets/timestamps.webp" alt="Two quick replies and a slow turn highlighted with tool timing enabled" width="840">

## The session panel

Type `/timestamps` in Claude Code to see where the time went. Select a long
turn to inspect its tool calls, compare commands with earlier runs, or open
**Settings** to change the clock format. The panel requires Claude Code
with hooks module support.

<img src="assets/pane.webp" alt="The Overview tab showing waiting time, slow calls and the longest turns" width="760">

## Install

Both clients need `bash` and `jq`. Start a new session after installing.

### Claude Code

<!-- aranea-install:start -->
Install from the Aranea marketplace:

```sh
claude plugin marketplace add https://github.com/AraneaDev/aranea-marketplace
claude plugin install timestamps@aranea
```
<!-- aranea-install:end -->

### Codex

Codex receives timing notes and records session reports. The message
timestamps and panel are exclusive to Claude Code.

```bash
codex plugin marketplace add AraneaDev/timestamps
codex plugin add timestamps@aranea
```

Review and trust the hooks when Codex prompts you.

[Installation and upgrades](https://araneadev.github.io/timestamps/install.html) · [Reports](https://araneadev.github.io/timestamps/reports.html) · [Troubleshooting](https://araneadev.github.io/timestamps/troubleshooting.html)

[![Release](https://img.shields.io/github/v/release/AraneaDev/timestamps)](https://github.com/AraneaDev/timestamps/releases)
[![Tests](https://img.shields.io/badge/tests-1803%20passing-2b8a3e)](tests/run.sh)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](./LICENSE)

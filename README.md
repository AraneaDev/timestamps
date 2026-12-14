<div align="center">

# Timestamps

**See when Claude Code replied and how long you waited.**<br>
**Open the session panel to find the slowest turns and commands.**

[![Release](https://img.shields.io/github/v/release/AraneaDev/timestamps?label=release&include_prereleases)](https://github.com/AraneaDev/timestamps/releases)
[![Tool page](https://img.shields.io/badge/tool%20page-aranea.dev-0b7285)](https://aranea.dev/tools/timestamps)
[![CI](https://github.com/AraneaDev/timestamps/actions/workflows/ci.yml/badge.svg)](https://github.com/AraneaDev/timestamps/actions/workflows/ci.yml)
[![Tests](https://img.shields.io/badge/tests-1804%20passing-2b8a3e)](tests/run.sh)
[![License](https://img.shields.io/github/license/AraneaDev/timestamps?label=license&color=yellow)](./LICENSE)
[![Language](https://img.shields.io/github/languages/top/AraneaDev/timestamps)](https://github.com/AraneaDev/timestamps)
[![Last commit](https://img.shields.io/github/last-commit/AraneaDev/timestamps?label=last%20commit)](https://github.com/AraneaDev/timestamps/commits/main)
[![Platform](https://img.shields.io/badge/platform-Linux%20%7C%20macOS%20%7C%20Windows-364fc7)](https://araneadev.github.io/timestamps/troubleshooting.html#platform-notes)
[![Conventional Commits](https://img.shields.io/badge/commits-conventional-fe5196?logo=conventionalcommits&logoColor=white)](https://www.conventionalcommits.org/)
[![Status](https://img.shields.io/badge/status-released-2b8a3e)](#install)

<img src="assets/timestamps.webp" alt="Two quick replies and a slow turn highlighted with tool timing enabled" width="880">

<sub>In <code>[13:22:13 +2m14s]</code>, the reply arrived at 13:22:13 after a wait of 2 minutes and 14 seconds. Slow turns change colour. With <code>TOOL_TIMING=on</code>, the marker also names the slowest tool.</sub>

[Documentation](https://araneadev.github.io/timestamps/) · [Reading timestamps](https://araneadev.github.io/timestamps/timestamps.html) · [Panel guide](https://araneadev.github.io/timestamps/panel.html) · [Settings](https://araneadev.github.io/timestamps/configuration.html)

</div>

---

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

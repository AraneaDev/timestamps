<div align="center">

# Timestamps

<img src="docs/public/mark.svg" width="56" alt="">

**Find the command that kept you waiting.**

[Install](#install) · [Documentation](https://timestamps.aranea.dev/) · [Tool page](https://aranea.dev/tools/timestamps)

[![Release](https://img.shields.io/github/v/release/AraneaDev/timestamps?label=release)](https://github.com/AraneaDev/timestamps/releases)
[![Tool page](https://img.shields.io/badge/tool%20page-aranea.dev-0b7285)](https://aranea.dev/tools/timestamps)
[![CI](https://github.com/AraneaDev/timestamps/actions/workflows/ci.yml/badge.svg)](https://github.com/AraneaDev/timestamps/actions/workflows/ci.yml)
[![Tests](https://img.shields.io/badge/tests-2020%20passing-2b8a3e)](tests/run.sh)
[![License](https://img.shields.io/github/license/AraneaDev/timestamps?label=license&color=yellow)](./LICENSE)
[![Language](https://img.shields.io/github/languages/top/AraneaDev/timestamps)](https://github.com/AraneaDev/timestamps)
[![Last commit](https://img.shields.io/github/last-commit/AraneaDev/timestamps?label=last%20commit)](https://github.com/AraneaDev/timestamps/commits/main)
[![Platform](https://img.shields.io/badge/platform-Linux%20%7C%20macOS%20%7C%20Windows-364fc7)](https://timestamps.aranea.dev/troubleshooting.html#platform-notes)
[![Conventional Commits](https://img.shields.io/badge/commits-conventional-fe5196?logo=conventionalcommits&logoColor=white)](https://www.conventionalcommits.org/)
[![Status](https://img.shields.io/badge/status-released-2b8a3e)](#install)

</div>

Timestamps shows how long you waited for a reply and which commands took the most time. The Claude Code panel separates time spent waiting from time away between prompts. In Claude Code it also measures how long Claude waited for you to answer approvals, questions and plans, and which commands keep asking.

<picture>
  <source media="(prefers-color-scheme: light)" srcset="assets/pane-light.webp">
  <img src="assets/pane.webp" alt="Waiting time in both directions, slow calls and the longest turns" width="760">
</picture>

## Install

Both clients require bash and jq. Start a new session after installing.

### Claude Code

<!-- aranea-install:start -->
Install from the Aranea marketplace:

```sh
claude plugin marketplace add https://github.com/AraneaDev/aranea-marketplace
claude plugin install timestamps@aranea
```
<!-- aranea-install:end -->

### Codex

```sh
codex plugin marketplace add AraneaDev/timestamps
codex plugin add timestamps@aranea
```

Review the hooks when prompted. Codex receives timing notes and records reports. The panel and message timestamps require Claude Code.

## Upgrading from 0.x

Keep your current settings and session history. After updating, start a new session in each client so the new hooks load.

## Inspect a slow turn

In Claude Code, press Ctrl+X then Tab to select the panel. Choose a turn with `j` or `k` and press `o` to inspect its commands.

[Panel guide](https://timestamps.aranea.dev/panel.html) · [Reports](https://timestamps.aranea.dev/reports.html)

[License](LICENSE) · [Changelog](CHANGELOG.md)

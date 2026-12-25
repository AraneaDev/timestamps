<!-- aranea-top:start -->
<div align="center">

<h1><picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/public/banner-light.svg">
  <img src="docs/public/banner.svg" alt="Timestamps: Find the command that kept you waiting." width="100%">
</picture></h1>

[Install](#install) · [Documentation](https://timestamps.aranea.dev) · [Tool page](https://aranea.dev/tools/timestamps)

[![Release](https://img.shields.io/github/v/release/AraneaDev/timestamps?label=release&labelColor=191d26&color=00744a)](https://github.com/AraneaDev/timestamps/releases)
[![CI](https://img.shields.io/github/actions/workflow/status/AraneaDev/timestamps/ci.yml?branch=main&label=CI&labelColor=191d26)](https://github.com/AraneaDev/timestamps/actions/workflows/ci.yml)
[![Tested on Linux, macOS, Windows](https://img.shields.io/badge/tested%20on-Linux%20%7C%20macOS%20%7C%20Windows-5b3fe0?labelColor=191d26)](https://github.com/AraneaDev/timestamps/actions/workflows/ci.yml)
[![License](https://img.shields.io/github/license/AraneaDev/timestamps?label=license&labelColor=191d26&color=5b3fe0)](LICENSE)

</div>
<!-- aranea-top:end -->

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

<!-- aranea-end:start -->

---

[Documentation](https://timestamps.aranea.dev) · [Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [License](LICENSE)

See the other [Aranea tools](https://aranea.dev/tools).

<!-- aranea-end:end -->

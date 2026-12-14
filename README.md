<div align="center">

# Timestamps

<img src="docs/public/mark.svg" width="56" alt="">

**Find the command that kept you waiting.**

[Install](#install) · [Documentation](https://araneadev.github.io/timestamps/) · [Tool page](https://aranea.dev/tools/timestamps)

[![Release](https://img.shields.io/github/v/release/AraneaDev/timestamps?label=release&include_prereleases)](https://github.com/AraneaDev/timestamps/releases)
[![CI](https://github.com/AraneaDev/timestamps/actions/workflows/ci.yml/badge.svg)](https://github.com/AraneaDev/timestamps/actions/workflows/ci.yml)
[![Tests](https://img.shields.io/badge/tests-1804%20passing-2b8a3e)](tests/run.sh)

</div>

Timestamps shows how long you waited for a reply and which commands took the most time. The Claude Code panel separates time spent waiting from time away between prompts.

<img src="assets/pane.webp" alt="Waiting time, slow calls and the longest turns" width="760">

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

## Inspect a slow turn

In Claude Code, press Ctrl+X then Tab to select the panel. Choose a turn with `j` or `k` and press `o` to inspect its commands.

[Panel guide](https://araneadev.github.io/timestamps/panel.html) · [Reports](https://araneadev.github.io/timestamps/reports.html)

[License](LICENSE) · [Changelog](CHANGELOG.md)

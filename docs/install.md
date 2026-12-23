# Install

## Requirements

Both clients need `bash` and `jq`. If `jq` is missing, the plugin warns you
once and leaves the hooks inactive.

```text
macOS           brew install jq
Debian/Ubuntu   sudo apt-get install jq
Windows         winget install jqlang.jq
```

If you use Claude Code in WSL and the desktop app on Windows, those count as two
machines here and each needs its own copy. See [Windows: WSL and the desktop app
are separate installs](#windows-wsl-and-the-desktop-app-are-separate-installs).

## Claude Code

```bash
claude plugin marketplace add https://github.com/AraneaDev/aranea-marketplace
claude plugin install timestamps@aranea
```

Hooks are bound when a session starts, so start a new session before markers
appear. An already-running session will not pick the plugin up.

### Upgrading from `claude-timestamp`

Up to 0.0.37 the plugin was named `claude-timestamp`. Claude Code reserves
names starting with `claude-` for Anthropic's own plugins, so from 0.0.38 it
is `timestamps`. Remove the old one before installing the new one, or both
run and every marker is drawn twice:

```bash
claude plugin uninstall claude-timestamp@aranea
claude plugin marketplace update aranea
claude plugin install timestamps@aranea
```

Settings, history and command memory stay where they are and carry over. Use
`/timestamps:configure` for the picker. On builds with hooks module support,
`/timestamps` opens the [session panel](panel.md). In
Codex, the same with `codex plugin remove claude-timestamp@aranea` and
`codex plugin add timestamps@aranea`.

## Codex compatibility

The repository is its own Codex marketplace, named `aranea`, and carries the
Codex manifest in `.codex-plugin/plugin.json`. Installed in Codex, the plugin's
lifecycle hooks provide the prompt send time, slow-tool and heartbeat notes,
resumption and compaction context, the turn timeline, command memory and
end-of-session totals. See the official [Codex hooks
documentation](https://learn.chatgpt.com/docs/hooks).

### Install in Codex CLI

```bash
codex plugin marketplace add AraneaDev/timestamps
codex plugin add timestamps@aranea
```

Start a new session afterwards. Codex asks you to review and trust the plugin's
hooks before they run, in the startup prompt or in `/hooks`; that is a Codex
safety step, not a plugin setting, and until you trust them nothing is
recorded. In a Codex session, `/plugins` does the same install from a menu.

The Claude marketplace URL under [Claude Code](#claude-code) above is a Claude
Code feed; Codex reads its own format, which this repository provides.

Codex tool timing is measured from `PreToolUse` to `PostToolUse`, because its
payload does not include Claude Code's `duration_ms`. Those measurements have
whole-second precision and include the local hook lifecycle.

The `time-awareness` and `settings` skills are bundled for Codex. When using
the repository directly, Codex also reads the root [AGENTS.md](https://github.com/AraneaDev/timestamps/blob/main/AGENTS.md), and
the CLI can show or change settings with the same validated configuration:

```bash
bash "$(git rev-parse --show-toplevel)/hooks/scripts/setup.sh" --show
bash "$(git rev-parse --show-toplevel)/hooks/scripts/setup.sh" --tz=Europe/Amsterdam
```

The `/timestamps:configure` command remains the Claude Code interface. Both clients use
the same `~/.claude/claude-timestamp.conf` and history file, while active call
state stays isolated by session.

## Windows: WSL and the desktop app are separate installs

Claude Code in WSL and the desktop app on Windows do not share a home directory.
WSL has `~/.claude`, Windows has `C:\Users\<you>\.claude`. Install the plugin
on one side and the other side has nothing installed, and the same goes for `jq`
and for the settings you picked with `/timestamps:configure`. On macOS and Linux there is
one home directory, so one install covers everything.

Install both, on each side you actually use.

In WSL, on Debian or Ubuntu:

```bash
sudo apt-get install jq
claude plugin marketplace add https://github.com/AraneaDev/aranea-marketplace
claude plugin install timestamps@aranea
```

On Windows:

```powershell
winget install jqlang.jq
claude plugin marketplace add https://github.com/AraneaDev/aranea-marketplace
claude plugin install timestamps@aranea
```

The desktop app's plugin browser lists what your configured marketplaces
already offer and cannot add one, so the marketplace step is what makes the
plugin appear there at all. The commands above need the standalone CLI, which
is a separate installation from the desktop app. Without it, type the same two
steps as slash commands in a **Local** session in the Code tab, which needs
nothing else installed:

```text
/plugin marketplace add https://github.com/AraneaDev/aranea-marketplace
/plugin install timestamps@aranea
```

Restart the desktop app after installing `jq`. It reads Windows user and system
environment variables when it launches and never reads your PowerShell profile,
so a `PATH` that winget changed underneath a running app does not reach it.
Until it does, every hook exits without drawing anything.

Pick **Local** for the session environment. Plugins do not load in the desktop
app's WSL sessions, which is Anthropic's limitation rather than this plugin's.
`bash` itself comes from Git for Windows, which the Code tab already requires.

## Verify the install

Send a short prompt in a new session. In Claude Code, look for the local
time on the reply, then try `/timestamps turns`. In Codex, end the session and
check [finished sessions](reports.md#finished-sessions) with `--stats`.
The `codex exec` client records totals without printing them on exit.
If nothing is recorded, check [hook trust and dependencies](troubleshooting.md).

## Client support

Claude Code in the terminal, the IDE extensions and the **Code** tab of the
desktop app, and Codex. What works depends on the client, not on the model.
Checked against Claude Code and Codex CLI 0.154.0.

| Feature | Claude Code | Codex | Note |
| --- | :---: | :---: | --- |
| Timestamp marker on each message | ✓ | ✗ | Codex has no event for drawing on a message |
| Idle divider | ✓ | ✗ | Drawn by the same marker |
| Live turn clock in the footer | ✓ | ✗ | Needs a Claude Code build with hooks modules; `LIVE=off` hides it |
| `/timestamps` pane: a dashboard of where the session's time went | ✓ | ✗ | Needs a Claude Code build with hooks modules; `LIVE=off` removes its call detail |
| A slow tool's time, live, beside its usual time | ✓ | ✗ | Same; Codex has no module support |
| Prompt time sent to the agent | ✓ | ✓ | |
| Turn-length and slow-tool notes | ✓ | ✓ | Codex timings are whole seconds |
| Resumption note, for a project or a conversation | ✓ | ✓ | |
| Note after a compaction | ✓ | ✓ | |
| Command memory and the usually-slow note | ✓ | ✓ | |
| Time Claude waited on you for approvals, questions and plans | ✓ | ✗ | `WAIT_TIMING`; waits are not measured in Codex |
| Timing a refused prompt | ✓ | ✗ | Claude Code 2.1.335 or later, main conversation only, with Esc or a plain "No"; "No" with a typed explanation is not timed |
| A call stopped at its time limit told apart from a failed one | ✓ | ✗ | Read from Claude Code's own report of the call |
| A time limit raised before the call is stopped | ✓ | ✗ | `RAISE_LIMIT`; changes the call's `timeout` and nothing else |
| Stale and failed checks named after a commit | ✓ | ✓ | `CHECK_NOTE`; counts changed files in a Git work tree |
| Turn timeline, `--turns` | ✓ | ✓ | |
| A turn that ends in an API error recorded as `error` | ✓ | ✗ | Codex has no `StopFailure` event |
| Session summary at exit | ✓ | ✓ | Recorded in the history; `codex exec` does not display it |
| History and `--stats` | ✓ | ✓ | |
| `time-awareness` skill | ✓ | ✓ | |
| `/timestamps:configure` command | ✓ | ✗ | Codex uses the `settings` skill or `setup.sh` |

The **Chat** and **Cowork** tabs of the desktop app are not Claude Code and
have no hooks, so nothing here reaches them. Cloud sessions on the web read
hooks from the repository and from managed settings rather than from your
`~/.claude`, so a personal install does not apply there either.

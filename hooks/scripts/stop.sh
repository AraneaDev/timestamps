#!/usr/bin/env bash
# Stop, StopFailure and Interrupt hook -- closes the turn a prompt opened.
#
# This is the event that knows a turn ended. Before it was bound, the elapsed
# marker's own measurement was the closest thing available, so message-display
# accumulated waiting on every message and carried a correction to stop itself
# double-counting a figure that grows across a turn. That correction is gone:
# a turn is measured once, here, from end to end.
#
# The same script serves StopFailure, because a turn that ended in an error is
# still a turn the user waited through. So is one that was interrupted, which
# Claude Code announces from 2.1.335; on an older one the next prompt
# reconciles it instead.
#
# Refusing a prompt of the main conversation is an interrupt too, and the only
# event that says so: no call follows, so the wait is recorded here.
#
# Emits nothing: this hook only writes its own state and exits 0.
#
# Invoked as `bash <this script>` (see hooks.json), so it does not depend on
# the executable bit surviving clones, zips, or Windows checkouts.
set -euo pipefail

# No jq: leave the turn open rather than guessing at a session id. The next
# prompt reconciles it from the last message drawn.
command -v jq >/dev/null 2>&1 || exit 0

CT_LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib"
source "$CT_LIB/config.sh"
source "$CT_LIB/state.sh"
source "$CT_LIB/waits.sh"

# Read before jq runs: a refusal was answered when this event fired.
ct_epoch_ms_var
ended_ms="$_CT_NOW_MS"

input="$(cat)"
# The payload carries the directory the conversation is about, which is what
# decides whether a project has its own settings.
IFS=$'\x1f' read -r session_id cwd agent_id event reason <<< "$(printf '%s' "$input" \
  | jq -r '[(.session_id // ""), (.cwd // ""), (.agent_id // ""), (.hook_event_name // ""), (.reason // "" | if type == "string" then . else "" end)] | join("\u001f")')"
reason="${reason%$'\r'}"                      # jq.exe ends its line with one

# Defensive, not a fix for anything reproduced: Stop and SubagentStop come
# from one dispatcher that hooks.json binds separately by event name, so a
# subagent finishing should never reach a script bound only to Stop. Checking
# anyway makes that assumption explicit rather than implicit -- a subagent
# completing is not the end of the user's turn, and must not close one.
[ -n "$agent_id" ] && exit 0

ct_load_config "$cwd"

# The master switch. Everything below writes state, and off means none of it.
[ "$CT_ENABLED" = "on" ] || exit 0

# An interrupted turn, in Claude Code or Codex, did not end on its own, and
# the timeline says so. A turn that ended in an API error
# (StopFailure) did not finish either, and says that instead.
how="stop"
case "$event" in
  Interrupt)   how="interrupted" ;;
  StopFailure) how="error" ;;
esac
# This hook can finish after the next prompt has opened a turn, and that one was
# not interrupted. The prompt hook has closed the interrupted turn by then. A
# turn's start is in whole seconds, so an interrupt within its first second is
# left to the next prompt as well. Codex keeps closing whatever turn is open.
if [ "$event" = "Interrupt" ] && [ "${CT_CLIENT:-}" != codex ] && ct_state_file_var "$session_id"; then
  started="$(ct_read_counter "$_CT_STATE_FILE")"
  [ "$started" -lt "$(( ended_ms / 1000 ))" ] || exit 0
fi
# Before the close, which would call the same prompt unmeasured.
if [ "$event" = "Interrupt" ] && [ "$reason" = "permission_denied" ]; then
  ct_ask_settle "$session_id" main denied "$ended_ms"
fi
ct_turn_close "$session_id" "$(date +%s)" "$how"

exit 0

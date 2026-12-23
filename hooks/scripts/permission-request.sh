#!/usr/bin/env bash
# PermissionRequest hook -- notes when a prompt for the person opened.
#
# It fires as an approval, a question or a plan appears. The answer has no
# event of its own: post-tool-use.sh sees the call finish, takes off what the
# call itself took, and what is left since this moment is the wait. See
# lib/waits.sh for the matching.
#
# It never decides anything. A PermissionRequest hook may answer the prompt
# for the person, so this one prints nothing at all and always exits 0.
#
# Invoked as `bash <this script>` (see hooks.json), so it does not depend on
# the executable bit surviving clones, zips, or Windows checkouts.
set -euo pipefail

command -v jq >/dev/null 2>&1 || exit 0

CT_LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib"
source "$CT_LIB/config.sh"
source "$CT_LIB/state.sh"
source "$CT_LIB/waits.sh"

# Read before jq runs: the prompt is on screen already.
ct_epoch_ms_var
opened_ms="$_CT_NOW_MS"

# cwd comes last because it is the one field that could hold a newline, which
# ends the read.
IFS=$'\x1f' read -r session_id tool_name agent_id kind cmd_key basis cwd <<< "$(jq -r \
  "$CT_JQ_CMDKEY$CT_JQ_ASK"'
  [(.session_id // ""), (.tool_name // ""), (.agent_id // ""), ct_ask_kind,
   (if .tool_name == "Bash" then (.tool_input | if type == "object" then .command else "" end | ct_cmdkey) else "" end),
   ct_ask_basis, (.cwd // "" | if type == "string" then . else "" end)] | join("\u001f")' 2>/dev/null)"
[ -n "$session_id" ] && [ -n "$tool_name" ] || exit 0

# The prompt hook staged the answer, already "off" when the plugin is. A
# session whose first prompt predates this version has none.
ct_read_flag_var "$session_id" "waittiming"; timing="$_CT_FLAG"
if [ -z "$timing" ]; then
  ct_load_config "$cwd"
  timing="off"
  if [ "$CT_ENABLED" = "on" ] && [ "$CT_WAIT_TIMING" = "on" ]; then timing="on"; fi
fi
[ "$timing" = "on" ] || exit 0

ct_ask_fp_var "$agent_id" "$tool_name" "$basis"

# Only ever the key of a command, as in the command memory, or the tool's name
# reduced the way post-tool-use.sh reduces it.
if [ "$tool_name" = "Bash" ]; then
  label="${cmd_key:-Bash (other)}"
else
  label="$tool_name"
  case "$label" in *[![:alnum:]_-]*) label="unknown" ;; esac
fi

ct_ask_open "$session_id" "$_CT_FP" "$opened_ms" "$kind" "$label" "$agent_id"

exit 0

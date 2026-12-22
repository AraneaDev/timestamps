#!/usr/bin/env bash
# How long Claude waited for the person: approvals, questions and plans.
#
# permission-request.sh opens a marker when a prompt appears; post-tool-use.sh
# claims it when the call that raised it is done, and ct_ask_settle claims the
# ones no call comes back for. Claude Code gives a prompt no
# id, so the two are matched on a fingerprint of the agent, the tool and the
# part of the input that is the same at both ends. There is no looser match: a
# prompt that was refused has no call after it, and handing its marker to the
# next call that looks alike would report a wait nobody had.
#
#   <state>.ask-<fp>   an open prompt: opened_ms, kind, label, agent
#   <state>.waits      this session's waits: opened_ms, closed_ms, kind, label,
#                      outcome, and 1 when a subagent asked
#
# What was not measured is kept as "-" and counted, never estimated. Neither
# file holds a question, an answer, a command line or a path: the fingerprint
# is a checksum, the label a tool name or a command key.
#
# Source it after config.sh and state.sh. Sourcing has no side effects.

# On the payload of either event: what kind of prompt it is, and the part of
# its input that identifies it. A question's input gains the answers, a plan's
# comes back empty, and a Bash call's timeout may have been raised by this
# plugin's own PreToolUse hook, so each of those is reduced to what stays the
# same. tojson makes it one line, whatever a command holds; it does not sort
# keys, so ct_ask_sorted does.
# shellcheck disable=SC2016,SC2034  # jq source, not shell; read by the hooks that source this file
CT_JQ_ASK='def ct_ask_sorted:
  if type == "object" then . as $o | reduce (keys[]) as $k ({}; .[$k] = ($o[$k] | ct_ask_sorted))
  elif type == "array" then map(ct_ask_sorted)
  else . end;
def ct_ask_kind:
  if .tool_name == "AskUserQuestion" then "question"
  elif .tool_name == "ExitPlanMode" then "plan"
  else "approval" end;
def ct_ask_basis:
  (.tool_input | if type == "object" then . else {} end) as $ti
  | if .tool_name == "Bash" then $ti.command | tojson
    elif .tool_name == "AskUserQuestion" then [$ti.questions[]?.question?] | tojson
    elif .tool_name == "ExitPlanMode" then ""
    else $ti | ct_ask_sorted | tojson end;'

# The current time in milliseconds into _CT_NOW_MS.
#
# EPOCHREALTIME (bash 5) is microseconds behind the locale's own decimal
# separator, so every non-digit goes rather than a dot. Older bash has whole
# seconds only.
ct_epoch_ms_var() {
  local t="${EPOCHREALTIME:-}"
  t="${t//[!0-9]/}"
  if [ "${#t}" -ge 16 ]; then
    _CT_NOW_MS="${t%???}"
  else
    ct_epoch_var
    # shellcheck disable=SC2153  # _CT_NOW is assigned by ct_epoch_var (lib/state.sh)
    _CT_NOW_MS="${_CT_NOW}000"
  fi
}

# The fingerprint of a prompt into _CT_FP, empty when it cannot be made.
#   $1 agent id, empty in the main conversation   $2 tool   $3 basis
ct_ask_fp_var() {
  local sum="" len=""
  _CT_FP=""
  IFS=' ' read -r sum len _ <<< "$(printf '%s\037%s\037%s' "${1:-}" "${2:-}" "${3:-}" | cksum 2>/dev/null)" || :
  case "$sum$len" in ''|*[!0-9]*) return 0 ;; esac
  _CT_FP="${sum}-${len}"
  return 0
}

# Is a prompt open in any session? Half of post-tool-use.sh's gate, so it is
# a glob first, like ct_timing_wanted, and forks only when that finds one.
#
# A marker older than three days belongs to a session that died with its prompt
# open. Without the limit it would keep every other session's calls paying for
# jq until ct_prune_state comes by. Three days, so that a prompt left open over
# a weekend still counts.
ct_ask_any() {
  local f
  ct_state_dir_var
  for f in "$_CT_STATE_DIR"/*.ask-*; do
    # A parallel hook may have claimed this one since the glob was expanded.
    [ -e "$f" ] || continue
    [ -n "$(find "$_CT_STATE_DIR" -maxdepth 1 -name '*.ask-*' -mmin -4320 2>/dev/null)" ]
    return
  done
  return 1
}

# Is a prompt open in this session? No forks.
ct_ask_pending() {
  local f
  ct_state_file_var "${1:-}" || return 1
  for f in "$_CT_STATE_FILE".ask-*; do
    [ -e "$f" ] && return 0
  done
  return 1
}

# Record that a prompt opened.
#   $1 session   $2 fingerprint   $3 now in ms   $4 kind   $5 label
#   $6 agent id, empty in the main conversation
#
# The same prompt still open means the first was never settled. Which of the
# two a later call answers is certain, the newest, so the older one ends here
# as unmeasured.
ct_ask_open() {
  local sid="${1:-}" fp="${2:-}" now_ms="${3:-}" kind="${4:-approval}" label="${5:--}" agent="${6:-}"
  [ -n "$fp" ] || return 0
  case "$now_ms" in ''|*[!0-9]*) return 0 ;; esac
  ct_state_ready || return 0
  ct_state_file_var "$sid" || return 0
  [ ! -e "${_CT_STATE_FILE}.ask-${fp}" ] || ct_ask_close "$sid" "$fp" "" answered
  agent="${agent//[!A-Za-z0-9_-]/}"
  printf '%s\t%s\t%s\t%s\n' "$now_ms" "$kind" "$label" "${agent:--}" \
    2>/dev/null > "${_CT_STATE_FILE}.ask-${fp}" || :
  return 0
}

# Claim a prompt's marker and record the wait.
#   $1 session   $2 fingerprint   $3 when the answer came, in ms; empty when
#   that is not known   $4 answered|denied
#
# Assigns _CT_WAITED_MS, _CT_WAITED_KIND and _CT_WAITED_LABEL. All are empty
# when there was nothing to claim or the wait was under a second, which is no
# wait and is not recorded. Without an end time the outcome is unmeasured,
# whatever $4 says, and _CT_WAITED_MS is "-".
#
# The marker is moved to a private name before it is read: calls run in
# parallel, and only one hook can win the move. That name must not match
# *.ask-*, or the gate would take it for an open prompt.
ct_ask_close() {
  local sid="${1:-}" fp="${2:-}" end_ms="${3:-}" outcome="${4:-answered}"
  local base mine opened="" kind="" label="" agent="" waited sub=0 epoch project
  _CT_WAITED_MS=""; _CT_WAITED_KIND=""; _CT_WAITED_LABEL=""
  [ -n "$fp" ] || return 0
  ct_state_file_var "$sid" || return 0
  base="$_CT_STATE_FILE"
  [ -e "${base}.ask-${fp}" ] || return 0
  ct_state_ready || return 0
  mine="${base}.claimed-${fp}.$$"
  mv "${base}.ask-${fp}" "$mine" 2>/dev/null || return 0
  IFS=$'\t' read -r opened kind label agent < "$mine" 2>/dev/null || :
  rm -f "$mine" 2>/dev/null || :
  case "$opened" in ''|*[!0-9]*) return 0 ;; esac
  [ -n "$agent" ] || return 0

  case "$end_ms" in
    ''|*[!0-9]*)
      end_ms="-"; waited="-"; outcome="unmeasured"
      ct_epoch_var; epoch="$_CT_NOW"
      ;;
    *)
      # A clock set back between the two puts the end before the opening.
      waited=$(( end_ms - opened ))
      [ "$waited" -ge 1000 ] || return 0
      epoch=$(( end_ms / 1000 ))
      ;;
  esac
  [ "$agent" = "-" ] || sub=1

  # One short append each, for the reason the tool log's is one.
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$opened" "$end_ms" "$kind" "$label" "$outcome" "$sub" \
    2>/dev/null >> "${base}.waits" || :
  # Outside any project there is nothing a later session could look up.
  ct_read_flag_var "$sid" "project"; project="$_CT_FLAG"
  case "$project" in
    ''|-) ;;
    *)
      ct_waits_path_var
      printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$epoch" "$project" "$kind" "$label" "$waited" "$outcome" \
        2>/dev/null >> "$_CT_WAITS_PATH" || :
      ;;
  esac
  # shellcheck disable=SC2034  # the callers' result
  _CT_WAITED_MS="$waited" _CT_WAITED_KIND="$kind" _CT_WAITED_LABEL="$label"
  return 0
}

# Close the open prompts that no call is going to close.
#   $1 session   $2 main|all   $3 denied|unmeasured
#   $4 when it was refused, in ms; empty otherwise
#
# A refused call has no after-event, and its marker left open would be claimed
# by the same call run later without a prompt. "main" leaves a subagent's
# prompt alone, which can stay open after the main conversation's turn ended.
#
# "denied" is for the newest prompt only, and the others are unmeasured. A
# refusal answers the prompt on screen, the one opened last; an older marker may
# be a call already approved and still running, whose time until now is not a
# wait.
#
# Each one goes through ct_ask_close, so a call finishing at the same moment is
# recorded once. With measuring switched off the marker is only removed.
ct_ask_settle() {
  local sid="${1:-}" scope="${2:-main}" outcome="${3:-unmeasured}" end_ms="${4:-}"
  local base f opened agent refused="" newest=0 timing
  ct_state_file_var "$sid" || return 0
  base="$_CT_STATE_FILE"
  ct_read_flag_var "$sid" "waittiming"; timing="$_CT_FLAG"
  if [ "$outcome" = "denied" ]; then
    for f in "$base".ask-*; do
      opened=""; agent=""
      IFS=$'\t' read -r opened _ _ agent 2>/dev/null < "$f" || :
      case "$opened" in ''|*[!0-9]*) continue ;; esac
      [ "$scope" = "all" ] || [ "$agent" = "-" ] || continue
      if [ "$opened" -gt "$newest" ]; then newest="$opened"; refused="$f"; fi
    done
  fi
  for f in "$base".ask-*; do
    [ -e "$f" ] || continue
    if [ "$scope" != "all" ]; then
      agent=""
      IFS=$'\t' read -r _ _ _ agent 2>/dev/null < "$f" || :
      [ "$agent" = "-" ] || continue
    fi
    if [ "$timing" = "off" ]; then
      rm -f "$f" 2>/dev/null || :
    else
      if [ "$outcome" = "denied" ] && [ "$f" = "$refused" ]; then
        ct_ask_close "$sid" "${f##*.ask-}" "$end_ms" denied
      else
        ct_ask_close "$sid" "${f##*.ask-}" "" unmeasured
      fi
    fi
  done
  return 0
}

# Keep the waits file small: nothing older than 90 days and 5,000 lines at
# most, newest kept. Anything that is not a whole six-field line is dropped.
#   $1 the file   $2 now (epoch)
#
# Moved into place as ct_prune_commands does it, and for the same reasons.
ct_prune_waits() {
  local file="${1:-}" now="${2:-}" tmp
  [ -f "$file" ] || return 0
  case "$now" in ''|*[!0-9]*) return 0 ;; esac
  tmp="$file.$$"
  if awk -F '\t' -v cutoff="$(( now - 7776000 ))" '
      NF == 6 && $1 ~ /^[0-9]+$/ && $5 ~ /^([0-9]+|-)$/ && ($6 == "answered" || $6 == "denied" || $6 == "unmeasured") && $1 + 0 >= cutoff {
        line[++n] = $0
      }
      END { for (i = (n > 5000 ? n - 4999 : 1); i <= n; i++) print line[i] }' "$file" 2>/dev/null > "$tmp"; then
    mv "$tmp" "$file" 2>/dev/null || rm -f "$tmp" 2>/dev/null
  else
    rm -f "$tmp" 2>/dev/null
  fi
  return 0
}

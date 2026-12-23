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
#   <state>.spans      when each timed call of the main conversation ran:
#                      start_ms, end_ms. Written by post-tool-use.sh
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

# Where this session's turn time went, up to now.
#   $1 the state file   $2 now (epoch)
#
# Assigns _CT_SPLIT_TURN, _CT_SPLIT_TOOLS, _CT_SPLIT_WAIT and _CT_SPLIT_REST in
# whole seconds; the last three add up to the first. _CT_SPLIT_TOOLS is "-",
# and its time part of the rest, when no call was ever timed.
#
# A turn is a closed one from the timeline or the one still running. Everything
# else is clipped to the turns. A moment inside a main-conversation wait is
# waiting, whatever was running then; a moment inside a call and no wait is
# tools. So the parts cannot add up to more than the turns, and calls that ran
# side by side count once. The turns and the calls of a subagent are not here.
#
# Each interval becomes a +1 and a -1, and one pass over them in time order adds
# up what was open between each two.
ct_turn_split() {
  local base="${1:-}" now="${2:-0}" start=0 turn=0 waited=0 tools=0
  [ -e "${base}.closed" ] || start="$(ct_read_counter "$base")"
  read -r turn waited tools <<< "$(
    {
      if [ -r "${base}.turnlog" ]; then
        # _ct_turn_rows in setup.sh has its own copy of the rule for a whole line.
        awk -F '\t' 'NF == 9 && $2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/ && ($9 == "stop" || $9 == "interrupted" || $9 == "error") {
          printf "t %.0f %.0f\n", $2 * 1000, $3 * 1000 }' "${base}.turnlog"
      fi
      if [ "$start" -gt 0 ]; then printf 't %s000 %s000\n' "$start" "$now"; fi
      if [ -r "${base}.waits" ]; then
        awk -F '\t' 'NF == 6 && $1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ && ($5 == "answered" || $5 == "denied") && $6 == "0" {
          print "w", $1, $2 }' "${base}.waits"
      fi
      if [ -r "${base}.spans" ]; then
        awk -F '\t' 'NF == 2 && $1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ { print "s", $1, $2 }' "${base}.spans"
      fi
    } 2>/dev/null \
      | awk '$3 + 0 > $2 + 0 { print $2, $1, 1; print $3, $1, -1 }' \
      | LC_ALL=C sort -n \
      | awk 'open["t"] > 0 {
               d = $1 - prev; turn += d
               if (open["w"] > 0) w += d; else if (open["s"] > 0) s += d
             }
             { prev = $1; open[$2] += $3 }
             END { printf "%d %d %d\n", turn / 1000, w / 1000, s / 1000 }'
  )" || :
  _CT_SPLIT_TURN="${turn:-0}"
  _CT_SPLIT_WAIT="${waited:-0}"
  _CT_SPLIT_TOOLS="-"
  [ ! -r "${base}.spans" ] || _CT_SPLIT_TOOLS="${tools:-0}"
  _CT_SPLIT_REST=$(( _CT_SPLIT_TURN - _CT_SPLIT_WAIT - ${tools:-0} ))
  return 0
}

# The session's prompts added up, one row for each kind and asker:
#   kind, main|sub, asked, denied, unmeasured, total_ms, median_ms, max_ms
# asked counts the answered and the denied, and the three figures are theirs:
# what was not measured is only counted. The median of an even count is the
# mean of the middle two, rounded down.
#   $1 the state file
ct_wait_summary() {
  local file="${1:-}.waits" tab=$'\t'
  [ -r "$file" ] || return 0
  awk -F '\t' -v OFS='\t' '
    NF == 6 && ($3 == "question" || $3 == "plan" || $3 == "approval") && ($6 == "0" || $6 == "1") {
      who = $6 == "1" ? "sub" : "main"
      if ($5 == "unmeasured") print $3, who, $5, -1
      else if (($5 == "answered" || $5 == "denied") && $1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ && $2 + 0 >= $1 + 0)
        print $3, who, $5, sprintf("%.0f", $2 - $1)
    }' "$file" 2>/dev/null \
    | LC_ALL=C sort -t "$tab" -k1,1 -k2,2 -k4,4n \
    | awk -F '\t' -v OFS='\t' '
        function row(   median) {
          if (key == "") return
          median = 0
          if (n) median = int((ms[int((n + 1) / 2)] + ms[int(n / 2) + 1]) / 2)
          print kind, who, n + 0, denied + 0, unmeasured + 0, sprintf("%.0f", total), sprintf("%.0f", median), sprintf("%.0f", n ? ms[n] : 0)
        }
        $1 OFS $2 != key { row(); key = $1 OFS $2; kind = $1; who = $2; n = denied = unmeasured = total = 0 }
        $3 == "unmeasured" { unmeasured++; next }
        { ms[++n] = $4; total += $4; if ($3 == "denied") denied++ }
        END { row() }'
  return 0
}

# What the main conversation's approvals were for: label, total_ms, asked, most
# time first.
#   $1 the state file
ct_wait_labels() {
  local file="${1:-}.waits" tab=$'\t'
  [ -r "$file" ] || return 0
  awk -F '\t' -v OFS='\t' '
    NF == 6 && $1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ && $2 + 0 >= $1 + 0 && $3 == "approval" && ($5 == "answered" || $5 == "denied") && $6 == "0" {
      total[$4] += $2 - $1; asked[$4]++ }
    END { for (l in total) print l, sprintf("%.0f", total[l]), asked[l] }' "$file" 2>/dev/null \
    | LC_ALL=C sort -t "$tab" -k2,2nr -k1,1
  return 0
}

# The session's measured waits for its history row, as
# kind:seconds:count,... in a fixed order, a kind without any left out.
# Subagents count too: the history says how long Claude waited in total, not how
# a turn was split.
#   $1 the state file
ct_wait_digest() {
  local file="${1:-}.waits"
  [ -r "$file" ] || return 0
  awk -F '\t' '
    NF == 6 && $1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ && $2 + 0 >= $1 + 0 && ($5 == "answered" || $5 == "denied") {
      total[$3] += $2 - $1; asked[$3]++ }
    END {
      split("approval question plan", kind, " ")
      for (i = 1; i <= 3; i++) {
        k = kind[i]
        if (!asked[k]) continue
        printf "%s%s:%.0f:%d", sep, k, int(total[k] / 1000), asked[k]; sep = ","
      }
    }' "$file" 2>/dev/null
  return 0
}

# What the recorded approvals add up to per label, most time first:
#   [project,] label, asked, denied, median_ms, max_ms, last_epoch
# Only answered and denied prompts count, so a label with nothing measured is
# not listed. The median of an even count is the mean of the middle two,
# rounded down.
#   $1 the waits file   $2 project   $3 "all" for every project, with its name
#   $4 count only prompts from this epoch on
ct_wait_stats() {
  local file="${1:-}" project="${2:-}" mode="${3:-}" since="${4:-0}" tab=$'\t' cut=3
  [ -r "$file" ] || return 0
  if [ "$mode" = "all" ]; then
    cut=2
  else
    mode=""
    [ -n "$project" ] || return 0
  fi
  # The project goes through ENVIRON: -v would read a backslash in a name as
  # an escape.
  CT_WANT="$project" awk -F '\t' -v OFS='\t' -v mode="$mode" -v since="$since" '
    NF == 6 && $1 ~ /^[0-9]+$/ && $1 + 0 >= since + 0 && $3 == "approval" && $5 ~ /^[0-9]+$/ && ($6 == "answered" || $6 == "denied") \
      && (mode == "all" || $2 "" == ENVIRON["CT_WANT"]) {
      print (mode == "all" ? $2 : "-"), $4, $5, $1, $6
    }' "$file" 2>/dev/null \
    | LC_ALL=C sort -t "$tab" -k1,1 -k2,2 -k3,3n \
    | awk -F '\t' -v OFS='\t' '
        function row() {
          if (n == 0) return
          printf "%.0f\t%s\t%s\t%d\t%d\t%.0f\t%.0f\t%.0f\n", total, project, label, n, denied,
            int((ms[int((n + 1) / 2)] + ms[int(n / 2) + 1]) / 2), ms[n], last
        }
        $1 OFS $2 != key { row(); key = $1 OFS $2; project = $1; label = $2; n = denied = total = last = 0 }
        { ms[++n] = $3 + 0; total += $3; if ($5 == "denied") denied++; if ($4 + 0 > last) last = $4 + 0 }
        END { row() }' \
    | LC_ALL=C sort -t "$tab" -k1,1nr -k2,2 -k3,3 \
    | cut -f "${cut}-"
  return 0
}

# What usually waits for an answer here: the labels asked for approval at
# least three times in the last 30 days in this project, the three asked most,
# a tie by the most recent. "Bash (other)" and "unknown" are left out: they
# name no command and no tool.
# Prints the note, or nothing.
#   $1 the waits file   $2 project   $3 now (epoch)
ct_approval_note() {
  local file="${1:-}" project="${2:-}" now="${3:-}" tab=$'\t' label asked med max list="" n=0
  [ -r "$file" ] || return 0
  [ "$project" != "-" ] || return 0
  case "$now" in ''|*[!0-9]*) return 0 ;; esac
  while IFS=$'\t' read -r label asked _ med max _; do
    [ "$n" -lt 3 ] || break
    # Bash does sums on these: more than 15 digits would overflow them.
    case "$med" in ''|*[!0-9]*|????????????????*) continue ;; esac
    case "$max" in ''|*[!0-9]*|????????????????*) continue ;; esac
    ct_label_var "$label"; label="$_CT_LABEL"
    list="${list:+$list, }$label ($asked times, typically $(ct_format_duration $(( med / 1000 ))), longest $(ct_format_duration $(( max / 1000 ))))"
    n=$(( n + 1 ))
  done < <(ct_wait_stats "$file" "$project" "" "$(( now - 2592000 ))" \
    | awk -F '\t' '$1 != "" && $1 != "Bash (other)" && $1 != "unknown" && $2 + 0 >= 3' \
    | LC_ALL=C sort -t "$tab" -k2,2nr -k6,6nr -k1,1)
  if [ -n "$list" ]; then
    printf 'Asked for approval here in the last 30 days: %s.' "$list"
  fi
  return 0
}

# That a call waited long for the person, so that what was true when the
# prompt opened gets checked again. Assigns _CT_NOTE, empty for nothing to say.
#   $1 kind   $2 label   $3 ms waited, "-" for unmeasured   $4 seconds from
#   which to say it, 0 is off   $5 the tool: it tells a command's label from a
#   tool's name
ct_long_wait_note_var() {
  local kind="${1:-}" label="${2:-}" ms="${3:-}" after="${4:-}" tool="${5:-}" took
  _CT_NOTE=""
  case "$ms"    in ''|*[!0-9]*) return 0 ;; esac
  case "$after" in ''|*[!0-9]*) return 0 ;; esac
  # "10#": a leading zero would otherwise read as octal.
  ms=$((10#$ms))
  after=$((10#$after))
  [ "$after" -gt 0 ] || return 0
  [ $((ms / 1000)) -ge "$after" ] || return 0
  took="$(ct_format_duration $((ms / 1000)))" || return 0
  case "$kind" in
    question|plan)
      printf -v _CT_NOTE 'That %s waited %s for an answer.' "$kind" "$took"
      ;;
    approval)
      ct_label_var "$label"; label="$_CT_LABEL"
      if [ "$label" = "unknown" ]; then
        label="call"
      elif [ "$label" = "Bash (other)" ]; then
        label="Bash call"
      elif [ -n "$tool" ] && [ "$tool" != "Bash" ]; then
        label="$label call"
      fi
      printf -v _CT_NOTE 'That %s waited %s for approval.' "$label" "$took"
      ;;
  esac
  return 0
}

# Keep the waits file small: nothing older than 90 days and 5,000 lines at
# most, newest kept. Of the unmeasured ones only the newest 1,000 stay: no report
# reads them from here, and they may not push out the measured. Anything
# that is not a whole six-field line is dropped.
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
        bare[n] = $6 == "unmeasured"
      }
      END {
        for (i = n; i >= 1 && kept < 5000; i--) if (!bare[i] || ++seen <= 1000) { keep[i] = 1; kept++ }
        for (i = 1; i <= n; i++) if (keep[i]) print line[i]
      }' "$file" 2>/dev/null > "$tmp"; then
    mv "$tmp" "$file" 2>/dev/null || rm -f "$tmp" 2>/dev/null
  else
    rm -f "$tmp" 2>/dev/null
  fi
  return 0
}

# shellcheck shell=bash
# The tests of the notes about waiting. Sourced by tests/run.sh where the other
# waiting tests end, and uses its helpers and its jq guard; it does not run on
# its own. A file of its own because shellcheck's memory use on tests/run.sh is
# at what a machine with 8 GB can give it.

echo
echo "notes: what Claude is told about waiting"

# Rows of the waits file. $1 how many, $2 age in seconds, $3 project,
# $4 kind, $5 label, $6 ms, $7 outcome
an_now="$(date +%s)"
an_rows() {
  awk -v n="$1" -v e="$(( an_now - $2 ))" -v p="$3" -v k="$4" -v l="$5" -v ms="$6" -v o="$7" \
    'BEGIN { for (i = 0; i < n; i++) printf "%d\t%s\t%s\t%s\t%s\t%s\n", e, p, k, l, ms, o }' >> "$WORK/an.tsv"
}
an_note() { ct_approval_note "$WORK/an.tsv" proj-w "$an_now"; }

: > "$WORK/an.tsv"
an_rows 2 100 proj-w approval "git push" 40000 answered
is "approval note: two prompts say nothing" "" "$(an_note)"
an_rows 1 100 proj-w approval "git push" 720000 denied
is "approval note: three are listed, a denied one among them" \
  "Asked for approval here in the last 30 days: git push (3 times, typically 40s, longest 12m00s)." "$(an_note)"
an_rows 3 2678400 proj-w approval "npm test" 40000 answered
an_rows 3 100 proj-w approval "make" - unmeasured
an_rows 9 100 proj-w approval "Bash (other)" 40000 answered
an_rows 9 100 proj-w question "AskUserQuestion" 40000 answered
an_rows 9 100 proj-w plan "ExitPlanMode" 40000 answered
an_rows 9 100 other approval "cargo build" 40000 answered
is "approval note: not old, unmeasured, unnamed, other kinds or other projects" \
  "Asked for approval here in the last 30 days: git push (3 times, typically 40s, longest 12m00s)." "$(an_note)"

: > "$WORK/an.tsv"
an_rows 3 500 proj-w approval "aaa" 5000 answered
an_rows 5 100 proj-w approval "Edit" 5000 answered
an_rows 4 100 proj-w approval "npm test" 5000 answered
an_rows 3 100 proj-w approval "git push" 5000 answered
is "approval note: the three asked most, a tie by the most recent" \
  "Asked for approval here in the last 30 days: Edit (5 times, typically 5s, longest 5s), npm test (4 times, typically 5s, longest 5s), git push (3 times, typically 5s, longest 5s)." \
  "$(an_note)"
is "approval note: no file, nothing" "" "$(ct_approval_note "$WORK/none.tsv" proj-w "$an_now")"
is "approval note: outside a project, nothing" "" "$(ct_approval_note "$WORK/an.tsv" - "$an_now")"

# Figures that are not whole numbers bash can hold are skipped, not printed.
: > "$WORK/an.tsv"
an_rows 9 100 proj-w approval "huge median" 99999999999999999999 answered
an_rows 8 100 proj-w approval "huge longest" 5000 answered
an_rows 1 100 proj-w approval "huge longest" 99999999999999999999 answered
an_rows 3 100 proj-w approval "git push" 40000 answered
is "approval note: a figure of more than 15 digits drops its row" \
  "Asked for approval here in the last 30 days: git push (3 times, typically 40s, longest 40s)." "$(an_note)"
# shellcheck disable=SC2317,SC2329  # the stand-in is called by ct_approval_note
is "approval note: nor is one that is not digits printed" \
  "Asked for approval here in the last 30 days: ok (3 times, typically 5s, longest 5s)." \
  "$(ct_wait_stats() { printf 'a\t3\t0\tnan\t5000\t1\nb\t3\t0\t5000\t-5\t1\nok\t3\t0\t5000\t5000\t1\n'; }; an_note)"

# A label is read from disk and goes straight to the model: no control
# characters, and no more than 60 of the rest.
lab60="$(printf '%060d' 0 | tr 0 a)"
: > "$WORK/an.tsv"
an_rows 3 100 proj-w approval 'git\033[31m\007 push' 40000 answered
is "approval note: control characters are dropped from a label" \
  "Asked for approval here in the last 30 days: git[31m push (3 times, typically 40s, longest 40s)." "$(an_note)"
: > "$WORK/an.tsv"
an_rows 3 100 proj-w approval "${lab60}TAIL" 40000 answered
is "approval note: a label is cut at 60 characters" \
  "Asked for approval here in the last 30 days: ${lab60} (3 times, typically 40s, longest 40s)." "$(an_note)"
# shellcheck disable=SC2317,SC2329  # the stand-in is called by ct_slow_commands_note
slow_note() {
  ( ct_command_stats() { printf '%s\t3\t100000\t100000\t0\t0\t0\t0\n' "$slow_label"; }
    ct_slow_commands_note "$WORK/an.tsv" proj-w 60 )
}
slow_label=$'make\033[2J\r all'
is "usually slow: control characters are dropped from a label" \
  "Usually slow in this project: make[2J all ~1m40s (3 runs)." "$(slow_note)"
slow_label="${lab60}TAIL"
is "usually slow: a label is cut at 60 characters" \
  "Usually slow in this project: ${lab60} ~1m40s (3 runs)." "$(slow_note)"

# The label of a tool whose name is not one names nothing, like "Bash (other)".
: > "$WORK/an.tsv"
an_rows 9 100 proj-w approval "unknown" 40000 answered
is "approval note: an unknown tool is not listed" "" "$(an_note)"

# $1 kind, $2 label, $3 ms, $4 threshold, $5 tool
lw() { ct_long_wait_note_var "$@"; printf '%s' "$_CT_NOTE"; }
is "long wait: 899 s says nothing" "" "$(lw question AskUserQuestion 899999 900)"
is "long wait: 900 s does" "That question waited 15m00s for an answer." "$(lw question AskUserQuestion 900000 900)"
is "long wait: a plan" "That plan waited 1h12m for an answer." "$(lw plan ExitPlanMode 4320000 900)"
is "long wait: a command" "That git push waited 1h12m for approval." "$(lw approval "git push" 4320000 900 Bash)"
is "long wait: an unnamed command" "That Bash call waited 1h12m for approval." "$(lw approval "Bash (other)" 4320000 900 Bash)"
is "long wait: an unknown tool" "That call waited 1h12m for approval." "$(lw approval unknown 4320000 900 'we ird')"
is "long wait: control characters are dropped from a label" "That git[31m push waited 1h12m for approval." \
  "$(lw approval $'git\033[31m\n push' 4320000 900 Bash)"
is "long wait: a label is cut at 60 characters" "That ${lab60} waited 1h12m for approval." \
  "$(lw approval "${lab60}TAIL" 4320000 900 Bash)"
is "long wait: another tool" "That Edit call waited 1h12m for approval." "$(lw approval Edit 4320000 900 Edit)"
is "long wait: a threshold of 0 is off" "" "$(lw approval Edit 4320000 0 Edit)"
is "long wait: unmeasured says nothing" "" "$(lw approval Edit - 900 Edit)"

# The hooks, end to end. $@ config lines
an_config() {
  rm -rf "$(ct_state_dir)"; ct_state_ready
  rm -f "$CLAUDE_TIMESTAMP_COMMANDS" "$CLAUDE_TIMESTAMP_WAITS"
  printf '%s\n' RESUME_NOTE=off "$@" > "$CLAUDE_TIMESTAMP_CONFIG"
}
an_start() {
  printf '{"session_id":"an","cwd":"%s","source":"startup"}' "$WORK/proj-w" \
    | bash "$SCRIPTS/session-start.sh" | jq -r '.hookSpecificOutput.additionalContext // ""'
}
an_told() { cut -f2,3 "$(ct_state_file "$1").told" 2>/dev/null; }
an_said="Asked for approval here in the last 30 days: git push (3 times, typically 40s, longest 40s)."
an_config
: > "$WORK/an.tsv"; an_rows 3 100 proj-w approval "git push" 40000 answered
cp "$WORK/an.tsv" "$CLAUDE_TIMESTAMP_WAITS"
an_out="$(an_start)"
contains "session start: says what needed approval" "$an_said Timestamps reports" "$an_out"
is "session start: and keeps it for the pane" "approvals	$an_said" "$(an_told an)"
lacks "session start: Codex is not told of Claude Code's approvals" "Asked for approval" \
  "$(CT_CLIENT=codex an_start)"
for an_off in APPROVAL_NOTE=off WAIT_TIMING=off INJECT_CONTEXT=false ENABLED=off; do
  an_config "$an_off"
  cp "$WORK/an.tsv" "$CLAUDE_TIMESTAMP_WAITS"
  lacks "session start: $an_off silences the approvals" "Asked for approval" "$(an_start)"
done
an_config HEARTBEAT_AFTER=0 SLOW_TOOL_AFTER=0 APPROVAL_NOTE=off
contains "session start: the pointer names the notes about waiting" \
  "Timestamps reports turn length, slow tool calls, usually slow commands, frequent approvals, long waits and resumed sessions in system reminders; the timestamps:time-awareness skill explains them and can query session history." \
  "$an_out"
contains "session start: the long wait alone still needs the pointer" "in system reminders" "$(an_start)"
an_config HEARTBEAT_AFTER=0 SLOW_TOOL_AFTER=0 LONG_WAIT_AFTER=0
contains "session start: so does the approval note alone" "in system reminders" "$(an_start)"
an_config HEARTBEAT_AFTER=0 SLOW_TOOL_AFTER=0 WAIT_TIMING=off
is "session start: without wait timing there is nothing to explain" \
  "The timestamps:time-awareness skill can query session history." "$(an_start)"

# A prompt open for $3 seconds, then its call. $1 tool, $2 input,
# $4 duration_ms, $5 extra fields. Prints what Claude is told.
an_wait() {
  aw_prompt aw
  # Not aw_ask: its assertion would land in what this prints.
  jq -cn --arg t "$1" --argjson i "$2" --argjson top "${5:-null}" --arg cwd "$WORK/proj-w" \
    '{session_id: "aw", cwd: $cwd, hook_event_name: "PermissionRequest", tool_name: $t, tool_input: $i} + ($top // {})' \
    | bash "$SCRIPTS/permission-request.sh"
  aw_back "$3"
  jq -cn --arg t "$1" --argjson i "$2" --argjson ms "${4:-0}" --argjson top "${5:-null}" --arg cwd "$WORK/proj-w" \
    '{session_id: "aw", cwd: $cwd, hook_event_name: "PostToolUse", tool_name: $t, tool_input: $i, duration_ms: $ms} + ($top // {})' \
    | bash "$SCRIPTS/post-tool-use.sh" | jq -r '.hookSpecificOutput.additionalContext // ""'
}
an_push='{"command":"git push origin main"}'
an_config
is "tool hook: a short wait says nothing" "" "$(an_wait Bash "$an_push" 800)"
is "tool hook: a long one does" "That git push origin waited 1h12m for approval." "$(an_wait Bash "$an_push" 4320)"
is "tool hook: and keeps it for the pane" "waited	That git push origin waited 1h12m for approval." "$(an_told aw)"
is "tool hook: a question" "That question waited 1h12m for an answer." \
  "$(an_wait AskUserQuestion '{"questions":[{"question":"q"}]}' 4320)"
is "tool hook: an unnamed command" "That Bash call waited 1h12m for approval." \
  "$(an_wait Bash '{"command":"sleep 1; git log"}' 4320)"
is "tool hook: another tool" "That Edit call waited 1h12m for approval." \
  "$(an_wait Edit '{"file_path":"/x","old_string":"a","new_string":"b"}' 4320)"
is "tool hook: a subagent hears of its own" "That git push origin waited 1h12m for approval." \
  "$(an_wait Bash "$an_push" 4320 0 '{"agent_id":"a1"}')"
an_config SUBAGENTS=off
is "tool hook: SUBAGENTS=off silences a subagent's" "" \
  "$(an_wait Bash "$an_push" 4320 0 '{"agent_id":"a1"}')"
an_config LONG_WAIT_AFTER=0
is "tool hook: LONG_WAIT_AFTER=0 never does" "" "$(an_wait Bash "$an_push" 4320)"
an_config SLOW_TOOL_AFTER=60
is "tool hook: one answer with the slow call" \
  "That Bash call took 2m00s. That git push origin waited 1h12m for approval." "$(an_wait Bash "$an_push" 4440 120000)"

# "No" with a typed explanation gives no Interrupt: Claude goes on in the same
# turn, so the next Stop is the first to say anything about the prompt.
an_push='{"command":"git push origin main"}'
aw_start
aw_ask Bash "$an_push"
aw_back 60
aw_done Bash '{"command":"npm test"}' 1000
is "wait refused with words: the next call leaves the turn open" "1||" "$(aw_open)|$(aw_turns)|$(aw_list)"
aw_event Stop
is "wait refused with words: Stop closes the turn" "stop " "$(aw_turns)"
is_near "wait refused with words: with its whole length" 90 "$(cut -f4 "$(ct_state_file aw).turnlog")"
is "wait refused with words: the prompt is unmeasured" "0|approval|git push origin|unmeasured|0" \
  "$(aw_open)|$(aw_list)"

# An Interrupt hook can finish after the next prompt has opened a turn, and that
# turn is not the one that was interrupted. BASH_ENV gives the hook a clock that
# stands still. $1 the time in ms, $2 the reason
in_at() {
  printf 'unset EPOCHREALTIME\nEPOCHREALTIME=%s.%s000\n' "${1%???}" "${1: -3}" > "$WORK/in-clock.sh"
  BASH_ENV="$WORK/in-clock.sh" aw_event Interrupt "$2"
}
aw_start
aw_prompt aw
aw_ask Bash "$an_push"
in_at "$(cat "$(ct_state_file aw)")999" permission_denied
is "late interrupt: the new turn and its prompt stay open" "interrupted |1|" "$(aw_turns)|$(aw_open)|$(aw_list)"
aw_older 300
aw_event Stop
is "late interrupt: the new turn's Stop closes it" "interrupted stop " "$(aw_turns)"
is_near "late interrupt: with its whole length" 300 "$(tail -n 1 "$(ct_state_file aw).turnlog" | cut -f4)"
aw_start
in_at "$(( $(cat "$(ct_state_file aw)") + 1 ))000" stop
is "late interrupt: one second into a turn is that turn's own" "interrupted " "$(aw_turns)"

# jq.exe ends its lines with a carriage return, which lands in the last field.
mkdir -p "$WORK/cr-bin"
# shellcheck disable=SC2016  # $0 is awk's, in the script being written
printf '#!/bin/sh\n"%s" "$@" | awk '"'"'{ printf "%%s\\r\\n", $0 }'"'"'\n' "$(command -v jq)" > "$WORK/cr-bin/jq"
chmod +x "$WORK/cr-bin/jq"
aw_start
aw_ask Bash "$an_push"
aw_back 60
PATH="$WORK/cr-bin:$PATH" aw_event Interrupt permission_denied
is "wait refused: a carriage return after the reason changes nothing" "approval|git push origin|denied|0" "$(aw_list)"

# A marker left behind would keep every session's calls reading their payload.
aw_start
aw_ask Bash "$an_push"
aw_back 60
printf 'ENABLED=off\n' > "$CLAUDE_TIMESTAMP_CONFIG"
aw_prompt aw
is "switched off: the next prompt removes the marker, unrecorded" "0||" "$(aw_open)|$(aw_list)|$(aw_tsv)"

# Measured rows 1 to 3 and 4500, the other 4,999 unmeasured.
awk -v now="$an_now" 'BEGIN { for (i = 1; i <= 5003; i++) {
  m = i <= 3 || i == 4500
  printf "%d\tp\tapproval\t%d\t%s\t%s\n", now, i, m ? 1000 : "-", m ? "answered" : "unmeasured" } }' > "$WORK/an.tsv"
ct_prune_waits "$WORK/an.tsv" "$an_now"
is "wait prune: the newest 1000 unmeasured, every measured one, in order" "1 2 3 4003 4500 5003 1004 rows" \
  "$(awk -F '\t' '$4 + 0 <= last { print "disorder" } { last = $4 + 0 }
    NR <= 4 || $5 != "-" && NR > 4 || $4 == 5003 { printf "%s ", $4 } END { print NR " rows" }' "$WORK/an.tsv")"

# This plugin binds no prompt event in Codex, so nothing is measured there and a
# report says so, rather than showing zeros. $1 the client the prompt hook runs for.
cx_waited() {
  fresh
  printf '{"session_id":"cx","cwd":"%s"}' "$WORK/proj-w" \
    | CT_CLIENT="$1" bash "$SCRIPTS/user-prompt-submit.sh" >/dev/null
  CLAUDE_CODE_SESSION_ID=cx bash "$SCRIPTS/setup.sh" --session --json | jq -r '.claude_waited | type'
}
is "codex: a session report has no waits, not zeros" "null" "$(cx_waited codex)"
is "codex: Claude Code still has them" "object" "$(cx_waited "")"

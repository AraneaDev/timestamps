#!/usr/bin/env bash
# Configuration tool for claude-timestamp.
#
# Two entry points, one code path:
#
#   setup.sh                     interactive wizard, previews each choice
#   setup.sh --tz=CET --elapsed=off   non-interactive write, no prompts
#
# The non-interactive form exists because the /timestamps:configure slash command cannot
# drive an interactive prompt -- Claude Code's Bash tool has no interactive
# stdin. So the command asks the questions conversationally and calls this
# script with flags. Same script, same validation, same config file.
#
# Any flag switches off the wizard. Unspecified settings keep their current
# value rather than reverting to defaults, so `--elapsed=off` changes exactly
# one thing.
set -euo pipefail

CT_LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib"
source "$CT_LIB/config.sh"
source "$CT_LIB/state.sh"
source "$CT_LIB/waits.sh"

# CLAUDE_TIMESTAMP_ZONEINFO exists so the test suite can point the wizard's
# zone search at a synthetic tree large enough to reproduce a SIGPIPE that a
# real machine's own zoneinfo may be too small to trigger; it is not a
# user-facing setting.
ZONEINFO="${CLAUDE_TIMESTAMP_ZONEINFO:-/usr/share/zoneinfo}"

# Report filters for --stats, set by --since and --project in main()'s parser.
# Empty means unfiltered. These configure a report rather than a persisted
# setting, so they live here rather than in CT_FLAG_TABLE.
#
# CT_STATS_SINCE_DAYS holds the day count from a relative --since=Nd until
# stats() can resolve it: the parser runs before ct_load_config, so CT_TZ is
# still empty there, and resolving the cutoff that early would render it in
# the machine's zone rather than the configured one. The absolute
# --since=YYYY-MM-DD form needs no such deferral -- it is a literal, so it
# goes straight into CT_STATS_SINCE.
CT_STATS_SINCE=""
CT_STATS_SINCE_DAYS=""
CT_STATS_PROJECT=""
# Set by --commands --project=all: list every project rather than one named
# "all", so a directory that really is called all stays reachable.
CT_COMMANDS_ALL=0

# Set by --json: --session, --turns and --commands print JSON instead of a table.
CT_JSON=0

usage() {
  cat <<'USAGE'
Timestamps setup

  setup.sh                    Interactive wizard.
  setup.sh [flags]            Write settings without prompting.
  setup.sh --show             Print the current configuration.
  setup.sh --doctor           Check that everything needed is present and working.
  setup.sh --stats            Summarise the sessions recorded so far.
  setup.sh --stats --since=7d  Only sessions from the last seven days.
  setup.sh --stats --since=2026-09-01
                              Only sessions on or after that date.
  setup.sh --stats --project=NAME
                              Only sessions recorded against that project.
  setup.sh --session          How long this session has run, from inside
                              Claude Code.
  setup.sh --turns            One line per turn of this session, from inside
                              Claude Code.
  setup.sh --commands         How long each Bash command usually takes in this
                              project. --project=NAME for another, or
                              --project=all for every project.
  setup.sh --only --KEY=VALUE Change just the settings named, each on its own
                              line of your config, and leave every other
                              line as it is. Without --only a write spells
                              out every setting.
  setup.sh --pane             Everything the /timestamps pane draws, as JSON:
                              this session, its slow calls and checks, what
                              Claude was told, the command memory and past
                              sessions. From inside Claude Code.

Flags
  --json                      With --session, --turns or --commands: print
                              JSON instead.
  --tz=ZONE                   IANA timezone (Europe/Amsterdam), or "local".
  --display=FORMAT            24h | short | 12h | iso | any strftime string.
  --context=FORMAT            Same values; used for the model-facing time.
                              | yellow | magenta | red.
  --marker=TEMPLATE           The marker's layout. %time %elapsed %tool %date
                              are the parts; a {...} group holds at least one
                              of them and disappears when every part inside it
                              is empty.
  --elapsed=on|off            Show how long the turn took.
  --slow-after=SECONDS        Name the slowest tool, through %tool in --marker,
                              once a turn takes this long
                              (0 disables).
  --idle-after=SECONDS        Mark a gap between messages this long (0 disables).
  --date-rollover=on|off      Show the date when a session crosses midnight.
  --summary=on|off            Report session totals when the session ends.
  --subagents=on|off          Stamp subagent messages too.
  --history=on|off            Record each finished session for --stats.
  --history-limit=N           How many sessions to keep (default 200).
  --projects=on|off           Record the project's directory name in each
                              history row. Off by default. Never a path.
  --tool-timing=on|off        Record what each tool call cost and report the
                              slowest in the session summary. Off by default.
                              It, --heartbeat-after, --slow-tool-after,
                              --command-memory and --check-note cost a few
                              milliseconds per tool call rather than per
                              message; off, 0, 0, off and off together bring
                              back the free path.
  --inject-context=true|false Tell Claude the time each prompt was sent. false
                              also silences the heartbeat, slow tool, slow
                              commands, approval, long wait, resumption and
                              time-awareness pointer notes.
  --heartbeat-after=SECONDS   Tell Claude how long a turn has run, every this
                              many seconds (0 disables).
  --slow-tool-after=SECONDS   Tell Claude when one tool call took this long
                              (0 disables).
  --resume-note=on|off        Tell Claude, when a session starts, how long ago
                              this conversation or project was last active.
  --command-memory=on|off     Remember how long each Bash command takes in each
                              project, and tell Claude which are usually slow.
  --raise-limit=on|off        Raise a Bash call's time limit before it runs,
                              when the command memory says it would be
                              stopped, and tell Claude. Needs --command-memory.
  --check-note=on|off         Tell Claude, after a commit, a push or a pull
                              request, which checks it ran this session
                              failed or have had files change since.
  --wait-timing=on|off        Measure how long approvals, questions and plans
                              wait for an answer, remember it and report it.
  --approval-note=on|off      Tell Claude, when a session starts, which commands
                              often ask for approval in this project. Needs
                              --wait-timing.
  --long-wait-after=SECONDS   Tell Claude when an answer took this many seconds
                              or more (0 disables). Needs --wait-timing.
  --live=on|off               Claude Code only: a ticking turn clock in the
                              footer, and a slow tool's time while it runs.
  --enabled=on|off            Master switch. off silences every hook without
                              uninstalling the plugin.
  --project                   Write to this project instead of your account,
                              at .claude/claude-timestamp.conf in the current
                              directory. Only the settings you name are
                              written, so the rest keep following your own
                              configuration.
  --config=PATH               Write somewhere other than the default file.
  -h, --help                  This text.

Formats
  24h    14:03:22        short  14:03
  12h    2:03 PM         iso    2026-08-19T14:03:22
USAGE
}

# --- the flag table ---------------------------------------------------------
#
# One row per setting, and the only place a flag's name, the key it writes, the
# variable it loads into, the validator it has to pass, its sentinel word and
# its empty-value policy are written down.
#
# This is what stops a setting being added without its validation. Every flag
# used to be parsed into a local of its own and then applied by a hand-written
# `if` that had to remember to call a validator -- and two of them, --display
# and --context, did not, which put an unvalidated value straight into the
# config file and let a newline in one write a second setting nobody named. The
# key list was also spelled out four more times: in main's locals, in
# write_project_config's twenty-one positional parameters, in the `set --` that
# re-paired them with their names on arrival, and in the `known` string beside
# it. Five copies of one list is five places to forget.
#
# The table is here rather than read out of schema.json because setup.sh must
# work on a machine with no jq -- that is the machine --doctor exists to
# diagnose. tools/check-docs.sh asserts every row against schema.json instead,
# so a row naming the wrong validator, or a schema key with no row, fails CI.
#
# The empty policy is what a flag given as `--x=` with nothing after it means:
#   ignore  not named at all, which is what every flag but the four below did
#   value   a real empty value; an empty MARKER is legal and renders no prefix
CT_FLAG_TABLE="
enabled         ENABLED         CT_ENABLED          ct_is_onoff             -        ignore
tz              TZ              CT_TZ               ct_is_valid_tz          local    ignore
display         DISPLAY_FORMAT  CT_DISPLAY_FORMAT   ct_is_valid_format      -        ignore
context         CONTEXT_FORMAT  CT_CONTEXT_FORMAT   ct_is_valid_format      -        ignore
marker          MARKER          CT_MARKER_TEMPLATE  ct_is_valid_marker      -        value
elapsed         ELAPSED         CT_ELAPSED          ct_is_onoff             -        ignore
slow-after      SLOW_AFTER      CT_SLOW_AFTER       ct_is_seconds           -        ignore
idle-after      IDLE_AFTER      CT_IDLE_AFTER       ct_is_seconds           -        ignore
date-rollover   DATE_ROLLOVER   CT_DATE_ROLLOVER    ct_is_onoff             -        ignore
summary         SUMMARY         CT_SUMMARY          ct_is_onoff             -        ignore
subagents       SUBAGENTS       CT_SUBAGENTS        ct_is_onoff             -        ignore
tool-timing     TOOL_TIMING     CT_TOOL_TIMING      ct_is_onoff             -        ignore
history         HISTORY         CT_HISTORY          ct_is_onoff             -        ignore
history-limit   HISTORY_LIMIT   CT_HISTORY_LIMIT    ct_is_history_limit     -        ignore
projects        PROJECTS        CT_PROJECTS         ct_is_onoff             -        ignore
inject-context  INJECT_CONTEXT  CT_INJECT_CONTEXT   ct_is_bool              -        ignore
heartbeat-after HEARTBEAT_AFTER CT_HEARTBEAT_AFTER  ct_is_seconds           -        ignore
slow-tool-after SLOW_TOOL_AFTER CT_SLOW_TOOL_AFTER  ct_is_seconds           -        ignore
resume-note     RESUME_NOTE     CT_RESUME_NOTE      ct_is_onoff             -        ignore
command-memory  COMMAND_MEMORY  CT_COMMAND_MEMORY   ct_is_onoff             -        ignore
raise-limit     RAISE_LIMIT     CT_RAISE_LIMIT      ct_is_onoff             -        ignore
check-note      CHECK_NOTE      CT_CHECK_NOTE       ct_is_onoff             -        ignore
wait-timing     WAIT_TIMING     CT_WAIT_TIMING      ct_is_onoff             -        ignore
approval-note   APPROVAL_NOTE   CT_APPROVAL_NOTE    ct_is_onoff             -        ignore
long-wait-after LONG_WAIT_AFTER CT_LONG_WAIT_AFTER  ct_is_seconds           -        ignore
live            LIVE            CT_LIVE             ct_is_onoff             -        ignore
"

# --- validation -------------------------------------------------------------
# Each validator prints nothing on success and an explanation on failure, so a
# bad flag from the slash command produces a message worth relaying.
#
# The message belongs to the validator rather than to the flag, so the wizard
# and the flag path say the same thing about the same value. $2 is what to call
# the setting in the message: a flag as the user typed it, or a key name.

_ct_say_invalid() {
  local validator="$1" label="$2" value="$3"
  case "$validator" in
    ct_is_onoff)
      echo "$label must be 'on' or 'off', got '$value'." >&2 ;;
    ct_is_bool)
      echo "$label must be 'true' or 'false', got '$value'." >&2 ;;
    ct_is_seconds)
      echo "$label must be a whole number of seconds, got '$value'." >&2
      # A number that fails is one that is too large, so say which rule it broke.
      case "$value" in ''|*[!0-9]*) ;; *) echo "The largest accepted value is 999999999." >&2 ;; esac ;;
    ct_is_history_limit)
      echo "$label must be a whole number of 1 or more, got '$value'." >&2
      echo "To keep no history at all, use --history=off." >&2 ;;
    ct_is_valid_format)
      echo "$label must be 24h, short, 12h, iso, or a strftime string containing %, got '$value'." >&2 ;;
    ct_is_valid_marker)
      echo "That marker template is not usable. The parts are %time, %elapsed, %tool and %date," >&2
      echo "a {...} group holds at least one of them and disappears when every part inside it is" >&2
      echo "empty, and braces must balance." >&2 ;;
    ct_is_valid_tz)
      echo "Timezone must be an IANA name like Europe/Amsterdam." >&2 ;;
    *)
      echo "$label does not accept '$value'." >&2 ;;
  esac
}

valid_tz() {
  local tz="$1"
  [ "$tz" = "local" ] && return 0
  [ -z "$tz" ] && return 0
  if ! ct_is_valid_tz "$tz"; then
    _ct_say_invalid ct_is_valid_tz timezone "$tz"
    return 1
  fi
  # Checked functionally rather than by looking for a zoneinfo file, because a
  # platform without the database (Git Bash on Windows) does not fail on an
  # unknown zone -- it silently renders UTC. Writing a pinned zone there would
  # produce a config that lies.
  # UTC and GMT need no database, so they stay configurable everywhere.
  case "$tz" in UTC|GMT) return 0 ;; esac
  if ! ct_tz_supported; then
    echo "This system has no timezone database, so a pinned zone would silently render as UTC." >&2
    echo "Use --tz=local to follow the machine's own clock instead." >&2
    return 1
  fi
  if [ -d "$ZONEINFO" ] && [ ! -f "$ZONEINFO/$tz" ]; then
    echo "Unknown timezone '$tz'. Expected an IANA name such as Europe/Amsterdam or Asia/Tokyo." >&2
    return 1
  fi
}

valid_marker() {
  ct_is_valid_marker "$1" && return 0
  _ct_say_invalid ct_is_valid_marker marker "$1"
  return 1
}

valid_seconds() {
  ct_is_seconds "$2" && return 0
  _ct_say_invalid ct_is_seconds "$1" "$2"
  return 1
}

# --- rendering --------------------------------------------------------------

# Draw the marker exactly as message-display.sh would, so a preview is not a
# separate implementation that can drift from the real thing.
preview() {
  local sample=134 p_time p_elapsed p_tool
  p_time="$(ct_now "$CT_DISPLAY_FORMAT")"
  p_elapsed=""
  if [ "$CT_ELAPSED" = "on" ]; then
    p_elapsed="$(ct_format_elapsed "$sample")"
  fi
  p_tool=""
  if [ "$CT_TOOL_TIMING" = "on" ]; then
    p_tool="Bash 1m58s"
  fi
  ct_render_marker "$CT_MARKER_TEMPLATE" "$p_time" "$p_elapsed" "$p_tool" ""
  printf '%s Sure, here is what I found.\n' "$CT_MARKER"
  # Every other line in this sample is real: the actual
  # format. This one is not -- with the plugin off, no hook draws it, so a
  # reader who only skims the marker should not walk away thinking it works.
  [ "$CT_ENABLED" = "on" ] || echo "(sample only -- ENABLED=$CT_ENABLED, so no hook actually draws this)"
}

# Width for a stats table's name column: the longest name about to be
# printed in it, floored at 20 and ceilinged at 40.
#
# 20 is the width the by-project and slowest-tools tables have always used,
# so a table of short names -- Bash, alpha, T1, what every existing fixture
# and the README's screenshots show -- keeps exactly the layout it has
# today. 40 exists because an MCP tool name has no length limit and this
# script has seen one 55 characters long; left unbounded, a single such name
# would drag the duration and call-count columns far enough right that a
# normal terminal wraps the line and the alignment the column exists for is
# lost for every row, not just the long one. At the indent these tables use
# (4 columns) plus a duration field and a "(N calls)" suffix, 40 keeps a row
# at the ceiling comfortably inside 80 columns while still being generous to
# real tool names -- most MCP names, including the 55-character one above,
# are longer than 20 but well under 40.
#
# A name past the ceiling is not truncated: two MCP tools from the same
# server can share a long prefix and differ only at the end, and cutting
# either one short would make them impossible to tell apart. It prints in
# full instead, so that one row's duration runs wide of the rest of the
# column rather than the name being shortened into ambiguity.
#
# LC_ALL=C makes awk's length() count bytes rather than characters, matching
# printf's own %-*s below, which pads by bytes too (see _ct_display_width
# above). Measuring in a different unit than printf pads in would misalign
# the column on the same multi-byte input that mismatch describes.
ct_stats_name_width() {
  local rows="$1" delim="$2" field="$3" floor=20 ceiling=40 max
  max="$(LC_ALL=C awk -F"$delim" -v f="$field" \
    '{ if (length($f) > m) m = length($f) } END { print m + 0 }' <<<"$rows")"
  [ "$max" -lt "$floor" ]   && max="$floor"
  [ "$max" -gt "$ceiling" ] && max="$ceiling"
  printf '%d' "$max"
}

# How long Claude waited, by kind, over the rows --stats selects that carry a
# wait digest; nothing at all when none does. Its guard is the one stats()
# applies to every pass, so no row counts here that the totals reject.
#   $1 the history file
_ct_stats_waited() {
  local rows kind secs n label
  rows="$(CT_STATS_SINCE="${CT_STATS_SINCE:-}" CT_STATS_PROJECT="${CT_STATS_PROJECT:-}" awk -F'\t' '
    BEGIN { since = ENVIRON["CT_STATS_SINCE"]; want = ENVIRON["CT_STATS_PROJECT"] }
    NF != 9 { next }
    $2 !~ /^[0-9]{1,15}$/ || $3 !~ /^[0-9]{1,15}$/ || $4 !~ /^[0-9]{1,15}$/ ||
    $5 !~ /^[0-9]{1,15}$/ || $6 !~ /^[0-9]{1,15}$/ { next }
    $1 ~ /[[:space:]]/ { next }
    since != "" && $1 "" < since "" { next }
    want  != "" && (($7 != "" ? $7 : "-") "" != want "") { next }
    {
      c = split($9, entries, ",")
      for (i = 1; i <= c; i++) {
        if (split(entries[i], part, ":") != 3) continue
        if (part[2] !~ /^[0-9]{1,15}$/ || part[3] !~ /^[0-9]{1,15}$/) continue
        secs[part[1]] += part[2]; asked[part[1]] += part[3]
      }
    }
    END {
      # Only the three kinds are read back, so a name that is none of them adds
      # nothing. Capped like the other accumulators, total included.
      cap = 90000000000000000
      split("question plan approval", kind, " ")
      for (i = 1; i <= 3; i++) {
        k = kind[i]
        if (!asked[k]) continue
        if (secs[k] > cap) secs[k] = cap
        if (asked[k] > cap) asked[k] = cap
        total += secs[k]
        line[++m] = sprintf("%s %.0f %.0f", k, secs[k], asked[k])
      }
      if (!m) exit 0
      if (total > cap) total = cap
      printf "total %.0f 0\n", total
      for (i = 1; i <= m; i++) print line[i]
    }' "$1")"
  [ -n "$rows" ] || return 0
  while read -r kind secs n; do
    if [ "$kind" = "total" ]; then
      echo "  Claude waited   $(ct_format_duration "$secs")"
    else
      label="${kind}s"
      printf '    %-13s %s  (%s asked)\n' "$label" "$(ct_format_duration "$secs")" "$n"
    fi
  done <<< "$rows"
  return 0
}

# What the recorded sessions add up to.
#
# The history holds timings only, so everything here is arithmetic on six
# numbers per session and its two digests. Durations are formatted in the shell
# rather than in awk because ct_format_duration already exists and should not be
# reimplemented.
stats() {
  ct_load_config

  # The relative --since form is stored as a day count rather than resolved
  # in the parser, because the parser runs before ct_load_config -- CT_TZ is
  # still empty there, so a cutoff computed at parse time would be rendered
  # in the machine's zone rather than the configured one. Resolved here,
  # right after the config (and therefore CT_TZ) is loaded.
  if [ -n "${CT_STATS_SINCE_DAYS:-}" ]; then
    CT_STATS_SINCE="$(ct_date_days_ago "$CT_STATS_SINCE_DAYS")" || {
      echo "This system's date cannot compute a cutoff. Use --since=YYYY-MM-DD." >&2
      return 2
    }
  fi

  local file
  file="$(ct_history_path)"
  if [ ! -r "$file" ] || [ ! -s "$file" ]; then
    echo "No sessions recorded yet."
    if [ "$CT_HISTORY" != "on" ]; then
      echo "History is switched off. Turn it on with --history=on."
    else
      echo "A session is recorded when it ends, so there will be one shortly."
      echo "Only sessions with at least one prompt are recorded."
    fi
    return 0
  fi

  local n total turns waited idle failed maxd maxwhen maxturns first last bad
  read -r n total turns waited idle failed maxd maxwhen maxturns first last bad <<EOF
$(CT_STATS_SINCE="${CT_STATS_SINCE:-}" CT_STATS_PROJECT="${CT_STATS_PROJECT:-}" awk -F'\t' '
  # Read through ENVIRON rather than -v: POSIX -v assignment runs escape-
  # sequence processing on its value, so a project named literally
  # "back\tslash" arrived here as "back<TAB>slash" -- silently matching
  # nothing, since the history stores the name unprocessed. ENVIRON performs
  # no such processing, so the filter sees exactly what the flag was given.
  # `since` is immune to this in practice, since it is validated down to
  # digits or a YYYY-MM-DD shape before it ever reaches awk, but it is read
  # the same way regardless, so the two cannot drift back apart later.
  BEGIN { since = ENVIRON["CT_STATS_SINCE"]; want = ENVIRON["CT_STATS_PROJECT"] }
  # Six to nine fields, the last three being optional columns a row carries
  # only when the setting that fills them was on. Widening the count alone
  # would weaken the check, so the timings are checked for being timings:
  # a partially written line usually still lands on some field count, and
  # only this catches that.
  NF < 6 || NF > 9 { bad++; next }
  # Bounded to 15 digits, not merely to digits. That still admits any real
  # duration -- 15 nines is over 31 million years of seconds -- while
  # keeping each individual value inside the exact-integer range of a
  # double (2^53 is 16 digits), so awk cannot silently round it, and inside
  # the 64-bit range of the shell downstream, where a longer run of digits
  # overflowed and turned every arithmetic expression that touched it into
  # a raw shell error. This bounds each value alone, not their sum: totals,
  # waited, idle, turns and failed below are accumulated across every
  # matching row, and a sum of many 15-digit values can still exceed the
  # 64-bit range of the shell even though every value that fed it
  # individually respected this bound. The END block below carries a
  # second bound for that accumulated case -- and so do the by-project and
  # slowest-tools passes further down, which accumulate the same kind of
  # per-row values into secs[] and calls[] of their own and are exposed to
  # exactly the same overflow.
  $2 !~ /^[0-9]{1,15}$/ || $3 !~ /^[0-9]{1,15}$/ || $4 !~ /^[0-9]{1,15}$/ ||
  $5 !~ /^[0-9]{1,15}$/ || $6 !~ /^[0-9]{1,15}$/ { bad++; next }
  # Field 1 (the date) is otherwise never validated, and it is emitted
  # through a bare %s into a space-separated line that a positional `read`
  # downstream consumes -- so a field 1 containing a space reads as extra
  # words, shifting every field after it left the same way an empty
  # maxwhen/first/last already does above, right down to the raw shell
  # error. Rejecting on whitespace specifically, not on a full ISO-8601
  # shape: ct_history_append always writes this field with `ct_now iso`,
  # so a stricter pattern would probably still be safe, but whitespace is
  # what actually breaks the reader, and the narrower rule cannot reject a
  # legitimate historical row written by an older or newer format.
  $1 ~ /[[:space:]]/ { bad++; next }
  # Filtered rows are skipped, not counted as unreadable: they were read
  # fine, they simply fall outside what was asked for.
  since != "" && $1 "" < since "" { next }
  want  != "" && ((NF >= 7 && $7 != "" ? $7 : "-") "" != want "") { next }
  {
    n++; total += $2; turns += $3; waited += $4; idle += $5; failed += $6
    # Seeded on the first row rather than only when a row beats the running
    # maximum. A history whose longest session is zero seconds never satisfies
    # the comparison, so maxwhen stayed unset, its %s below printed nothing,
    # and the line came back one field short -- shifting every field after it
    # left, so maxturns became a date, last became "0", and bad came back
    # empty, which put a raw shell error in front of the user.
    # Seeded on the row count rather than on maxwhen still being empty. A row
    # whose date field is empty leaves maxwhen empty, so that test stayed true
    # and every later row re-seeded the maximum: a history whose longest
    # session carried no date reported the final duration as the longest one.
    if (n == 1 || $2 + 0 > maxd + 0) { maxd = $2; maxwhen = $1; maxturns = $3 }
    if (n == 1) first = $1
    last = $1
  }
  END {
    if (n == 0) { printf "0 0 0 0 0 0 0 - 0 - - %d\n", bad + 0; exit }
    # A hand-edited row can carry six fields and still have an empty date, and
    # an empty %s here would print two spaces where the reader expects one.
    # read collapses those, shifting every field after it left, which is the
    # same wrong-totals-and-a-raw-shell-error the NF check above exists to
    # prevent. "-" is what the no-rows line above already prints in these three
    # positions, so the reader needs nothing new to understand it.
    if (maxwhen == "") maxwhen = "-"
    if (first == "") first = "-"
    if (last == "") last = "-"
    # The per-value bound above keeps any one duration inside the 64-bit
    # range of the shell; it says nothing about their sum. Enough rows each
    # individually at that bound overflow these accumulators once awk sums
    # them as doubles -- past 2^53 the sum itself is no longer exact, and
    # the rounded result handed to the shell can land outside its signed
    # 64-bit range entirely, reproducing the same raw shell error
    # ("integer expression expected") the per-value bound exists to
    # prevent. Clamped here to a value comfortably under the shell limit of
    # INT64_MAX (about 9.22e18), with headroom for "waiting" below, which
    # multiplies its total by 100 before dividing: the cap on waited times
    # 100 must itself still fit, so the cap is chosen an order of magnitude
    # below the raw 64-bit ceiling rather than right up against it. Every
    # real history is many orders of magnitude under this either way --
    # 9e16 seconds is billions of years of sessions -- so the clamp is
    # unreachable in practice; it exists so the shell downstream is
    # mathematically guaranteed never to see an integer it cannot hold,
    # rather than relying on that being true by coincidence of scale.
    cap = 90000000000000000
    if (total  > cap) total  = cap
    if (waited > cap) waited = cap
    if (idle   > cap) idle   = cap
    if (turns  > cap) turns  = cap
    if (failed > cap) failed = cap
    printf "%d %d %d %d %d %d %d %s %d %s %s %d\n",
      n, total, turns, waited, idle, failed, maxd, maxwhen, maxturns, first, last, bad + 0
  }' "$file")
EOF

  if [ "$n" -eq 0 ]; then
    if [ -n "${CT_STATS_PROJECT:-}${CT_STATS_SINCE:-}" ]; then
      # The filter is named even though nothing matched. --since=7d resolves to
      # a date the user never typed, and "nothing matched" without saying what
      # was asked for leaves them unable to tell a wrong filter from an empty
      # history.
      printf 'No sessions match'
      [ -n "${CT_STATS_PROJECT:-}" ] && printf ' in %s' "$CT_STATS_PROJECT"
      [ -n "${CT_STATS_SINCE:-}" ] && printf ' since %s' "$CT_STATS_SINCE"
      printf '.\n'
      # bad is computed regardless of whether a filter is in play -- the NF
      # and timing guard above runs over every row before since/want ever
      # apply. The unfiltered branch below already reports it; a filtered
      # miss must too, in the same wording, or a history with damaged rows
      # reads as merely unmatched rather than as damaged.
      [ "$bad" -gt 0 ] && echo "  $bad unreadable row(s) in $(ct_tilde "$file")."
      local known
      # The same row-validity guard the totals, by-project and slowest-tools
      # passes above share -- NF in range, each timing field a bounded run of
      # digits, no whitespace in the date -- so this hint can only ever name
      # a project that those passes would themselves count. Without it, a
      # damaged row's field 7 could be offered as a suggestion and then
      # refused when the reader tried it, since --project filters against
      # the very same guard.
      #
      # It also carries the same `since` clause as those three passes, for a
      # different reason: this hint exists to point a reader at a project
      # they can actually retry, and a suggestion --since already excludes is
      # a dead end -- refused the moment it is tried, with no way to tell
      # that from a plain typo. It deliberately does NOT carry `want`: a
      # project filter with no matches is exactly why this hint runs, so
      # filtering the hint on that same project would empty it out.
      known="$(CT_STATS_SINCE="${CT_STATS_SINCE:-}" awk -F'\t' '
        # Read through ENVIRON rather than -v; see the totals pass above for
        # why -v is unsafe for a filter value.
        BEGIN { since = ENVIRON["CT_STATS_SINCE"] }
        NF < 6 || NF > 9 { next }
        $2 !~ /^[0-9]{1,15}$/ || $3 !~ /^[0-9]{1,15}$/ || $4 !~ /^[0-9]{1,15}$/ ||
        $5 !~ /^[0-9]{1,15}$/ || $6 !~ /^[0-9]{1,15}$/ { next }
        $1 ~ /[[:space:]]/ { next }
        since != "" && $1 "" < since "" { next }
        NF >= 7 && $7 != "" && $7 != "-" { print $7 }
      ' "$file" | sort -u | tr '\n' ' ')"
      [ -n "$known" ] && echo "  projects recorded: $known"
      return 0
    fi
    echo "No readable sessions recorded."
    [ "$bad" -gt 0 ] && echo "  $bad unreadable row(s) in $(ct_tilde "$file")."
    return 0
  fi

  # "last N sessions" is right for an unfiltered view and wrong for a filtered
  # one: the rows are the ones that matched, not the most recent ones. The
  # filter is spelled out so a narrowed total is never read as an all-time one.
  printf 'Timestamps stats%*s' "$((28 - 15))" ""
  if [ -n "${CT_STATS_SINCE:-}${CT_STATS_PROJECT:-}" ]; then
    printf '%s session' "$n"
  else
    printf 'last %s session' "$n"
  fi
  [ "$n" -eq 1 ] || printf 's'
  [ -n "${CT_STATS_PROJECT:-}" ] && printf ' in %s' "$CT_STATS_PROJECT"
  [ -n "${CT_STATS_SINCE:-}" ] && printf ' since %s' "$CT_STATS_SINCE"
  printf '\n\n'

  echo "  sessions        $n"
  [ "$bad" -gt 0 ] && echo "  $bad unreadable row(s) skipped; the file may have been edited by hand"
  echo "  total time      $(ct_format_duration "$total")"
  if [ "$total" -gt 0 ]; then
    echo "  you waited      $(ct_format_duration "$waited")  ($(( waited * 100 / total ))% of it)"
  else
    echo "  you waited      $(ct_format_duration "$waited")"
  fi
  [ "$idle" -gt 0 ] && echo "  away            $(ct_format_duration "$idle")"
  echo "  turns           $turns"
  [ "$turns" -gt 0 ] && echo "  average wait    $(ct_format_duration "$(( waited / turns ))") per turn"
  [ "$failed" -gt 0 ] && echo "  failed tools    $failed"
  _ct_stats_waited "$file"
  echo
  echo "  longest         ${maxwhen%%T*}  $(ct_format_duration "$maxd") over $maxturns turns"
  echo "  recorded from   ${first%%T*} to ${last%%T*}"

  # By project. Emitted only when at least one row named one, so an
  # installation that never turned PROJECTS on sees the output it saw before
  # the column existed.
  local rows
  rows="$(CT_STATS_SINCE="${CT_STATS_SINCE:-}" CT_STATS_PROJECT="${CT_STATS_PROJECT:-}" awk -F'\t' '
    # Read through ENVIRON rather than -v; see the totals pass above for why
    # -v is unsafe for a filter value.
    BEGIN { since = ENVIRON["CT_STATS_SINCE"]; want = ENVIRON["CT_STATS_PROJECT"] }
    # The same validity test the totals above use, not a looser one. A row
    # rejected there and accepted here would put seconds into a per-project
    # figure that the total it sits under does not count, so the breakdown
    # would exceed the whole.
    NF < 6 || NF > 9 { next }
    # Same 15-digit bound as the totals pass, and for the same reason: a
    # value long enough to overflow the 64-bit arithmetic of the shell
    # downstream is damage, not a duration.
    $2 !~ /^[0-9]{1,15}$/ || $3 !~ /^[0-9]{1,15}$/ || $4 !~ /^[0-9]{1,15}$/ ||
    $5 !~ /^[0-9]{1,15}$/ || $6 !~ /^[0-9]{1,15}$/ { next }
    # Same whitespace-in-the-date-field guard as the totals pass, for the
    # same reason given there: a row rejected as damage by the totals must
    # not still count here, or the breakdown would exceed the whole.
    $1 ~ /[[:space:]]/ { next }
    since != "" && $1 "" < since "" { next }
    want  != "" && ((NF >= 7 && $7 != "" ? $7 : "-") "" != want "") { next }
    {
      # seen tracks whether any row named a real project, not merely whether
      # field 7 is present: a history where PROJECTS was never turned on, or
      # where TOOL_TIMING alone put a "-" placeholder in field 7 to hold its
      # place, must show no block at all -- (unnamed) only belongs to a mixed
      # history where at least one row names a project and another does not.
      named = (NF >= 7 && $7 != "" && $7 != "-")
      p = (NF >= 7 && $7 != "") ? $7 : "-"
      if (named) seen = 1
      secs[p] += $2; n[p]++
    }
    END {
      if (!seen) exit 0
      # Same accumulator-overflow bound as the totals pass above, applied per
      # project rather than once globally: secs[p] is summed across every row
      # naming project p, and enough rows at the per-value bound can carry
      # that projects sum past the 64-bit range of the shell downstream even
      # though no single value that fed it broke the per-value bound. Capped
      # per project, not on a grand total across projects, since the failure
      # this guards is a single accumulator overflowing on its own, not the
      # sum of all of them.
      cap = 90000000000000000
      for (p in secs) {
        if (secs[p] > cap) secs[p] = cap
        printf "%018d\t%s\t%d\n", secs[p], p, n[p]
      }
    }' "$file" | sort -rn)"
  if [ -n "$rows" ]; then
    echo
    echo "  by project"
    local p_secs p_name p_n label name_w tab
    tab="$(printf '\t')"
    name_w="$(ct_stats_name_width "$rows" "$tab" 2)"
    while IFS=$'\t' read -r p_secs p_name p_n; do
      [ -n "$p_name" ] || continue
      label="$p_name"
      [ "$label" = "-" ] && label="(unnamed)"
      printf '    %-*s %10s  %d session' "$name_w" "$label" \
        "$(ct_format_duration "$((10#$p_secs))")" "$p_n"
      [ "$p_n" -eq 1 ] || printf 's'
      printf '\n'
    done <<ROWS
$rows
ROWS
  fi

  # Slowest tools, summed across every recorded session. The per-session
  # summary answers "what made this session slow"; this answers "what has been
  # costing me", which is the question a hundred rows can answer and one
  # cannot.
  rows="$(CT_STATS_SINCE="${CT_STATS_SINCE:-}" CT_STATS_PROJECT="${CT_STATS_PROJECT:-}" awk -F'\t' '
    # Read through ENVIRON rather than -v; see the totals pass above for why
    # -v is unsafe for a filter value.
    BEGIN { since = ENVIRON["CT_STATS_SINCE"]; want = ENVIRON["CT_STATS_PROJECT"] }
    # The same shared validity guard as the other two passes, plus one more
    # rule this pass alone needs: field 8 must actually be present, since a
    # row can be valid by the shared guard and still carry no tool digest.
    NF < 6 || NF > 9 { next }
    # Same 15-digit bound as the totals pass, and for the same reason.
    $2 !~ /^[0-9]{1,15}$/ || $3 !~ /^[0-9]{1,15}$/ || $4 !~ /^[0-9]{1,15}$/ ||
    $5 !~ /^[0-9]{1,15}$/ || $6 !~ /^[0-9]{1,15}$/ { next }
    # Same whitespace-in-the-date-field guard as the totals pass, for the
    # same reason given there: a row rejected as damage by the totals must
    # not still count here.
    $1 ~ /[[:space:]]/ { next }
    since != "" && $1 "" < since "" { next }
    want  != "" && ((NF >= 7 && $7 != "" ? $7 : "-") "" != want "") { next }
    NF < 8 || $8 == "" { next }
    {
      c = split($8, entries, ",")
      for (i = 1; i <= c; i++) {
        if (split(entries[i], part, ":") != 3) continue
        # An empty name (a hand-edited ":0:1" entry) must not become a row.
        # The read loop below splits on \037 (unit separator), not tab, and
        # \037 is not one of the "IFS whitespace" characters, so `read`
        # preserves an empty field there instead of collapsing it into a
        # neighbour -- the collapse that would otherwise shift the call
        # count into the name and leave the count empty, failing an integer
        # test with a raw shell error. That means this skip is no longer
        # the thing standing between an empty name and that collapse; \037
        # already prevents it. This is defense in depth: it keeps an empty
        # name out of the emitted rows at all, the same way ct_tool_digest
        # in lib/config.sh already skips a malformed entry at the source.
        if (part[1] == "") continue
        # Same 15-digit bound as the timing fields of the row itself.
        if (part[2] !~ /^[0-9]{1,15}$/ || part[3] !~ /^[0-9]{1,15}$/) continue
        secs[part[1]] += part[2]; calls[part[1]] += part[3]
      }
    }
    # \037 (unit separator) rather than a tab: the read loop below uses
    # `read`, and tab is one of the "IFS whitespace" characters, which makes
    # `read` collapse adjacent delimiters and trim leading/trailing ones
    # regardless of what IFS is set to, so a field that really was empty
    # would silently shift into its neighbour. \037 is not whitespace to
    # `read`, so an empty field stays an empty field no matter what this
    # awk emits -- the entries loop above already keeps that from
    # happening, this just stops relying on it staying that way.
    END {
      # Same accumulator-overflow bound as the totals and by-project passes
      # above, applied per tool: secs[t] and calls[t] are each summed across
      # every occurrence of tool t, and enough occurrences at the per-value
      # bound can carry either sum past the 64-bit range of the shell
      # downstream even though no single value that fed it broke the
      # per-value bound. calls[t] gets the same cap as secs[t] for the same
      # reason, not because it feeds a multiplication like waited does above:
      # it reaches a plain `[ -eq ]` test in the shell, and an accumulator
      # that overflows there raises the identical raw "integer expression
      # expected" error.
      cap = 90000000000000000
      for (t in secs) {
        if (secs[t]  > cap) secs[t]  = cap
        if (calls[t] > cap) calls[t] = cap
        printf "%018d\037%s\037%d\n", secs[t], t, calls[t]
      }
    }
    ' "$file" | sort -rn | head -10)" || true
  # `|| true` above: on a history with many distinct tool names, `head -10`
  # closes the pipe once it has its ten lines, and `sort` -- which may still
  # have more to write -- gets SIGPIPE for it, even though every line `head`
  # needed had already been delivered. That makes the pipeline's exit status
  # nonzero for reasons that have nothing to do with the output being wrong.
  # `--stats` runs under this script's own errexit/pipefail, so without
  # `|| true`, a large enough history would abort the whole report right
  # here -- truncating it silently, with no error, before the slowest-tools
  # table the reader came for ever prints. The printed output is unaffected
  # either way. Same defect, same fix, as ct_tool_digest in lib/config.sh and
  # the on-screen aggregation in session-end.sh.
  if [ -n "$rows" ]; then
    echo
    echo "  slowest tools"
    local t_secs t_name t_calls name_w unit_sep
    unit_sep="$(printf '\037')"
    name_w="$(ct_stats_name_width "$rows" "$unit_sep" 2)"
    while IFS=$'\x1f' read -r t_secs t_name t_calls; do
      [ -n "$t_name" ] || continue
      printf '    %-*s %10s  (%d call' "$name_w" "$t_name" \
        "$(ct_format_duration "$((10#$t_secs))")" "$t_calls"
      [ "$t_calls" -eq 1 ] || printf 's'
      printf ')\n'
    done <<ROWS
$rows
ROWS
  fi

  return 0
}

# Resolve the session a report is run from, and the format, zone, tool timing
# and wait timing it staged. The staged answers win over the config found from the
# current directory, for the reason session_report gives. The caller declares
# `local CT_TZ="$CT_TZ"` first, so the zone set here does not outlive it.
# Returns 2 with a message on stderr when there is no session id, and 1 when
# the session has no record yet. That message goes to stdout for a person and
# to stderr under --json, whose stdout must stay a JSON document.
_ct_report_session() {
  _CT_R_SID="${CLAUDE_CODE_SESSION_ID:-}"
  ct_load_config
  if [ -z "$_CT_R_SID" ] || ! _CT_R_BASE="$(ct_state_file "$_CT_R_SID")"; then
    echo "No current session id. Run this from inside Claude Code, which sets CLAUDE_CODE_SESSION_ID." >&2
    return 2
  fi
  _CT_R_TIMING="$CT_TOOL_TIMING"
  _CT_R_WAITING="$CT_WAIT_TIMING"
  _CT_R_FMT="$CT_CONTEXT_FORMAT"
  if [ ! -r "$_CT_R_BASE" ]; then
    if [ "$CT_JSON" = "1" ]; then
      echo "No record of this session yet." >&2
    else
      echo "No record of this session yet. Timestamps starts counting at the first prompt, and records nothing while ENABLED=off."
    fi
    return 1
  fi
  ct_read_flag_var "$_CT_R_SID" tooltiming; _CT_R_TIMING="${_CT_FLAG:-$CT_TOOL_TIMING}"
  ct_read_flag_var "$_CT_R_SID" waittiming; _CT_R_WAITING="${_CT_FLAG:-$CT_WAIT_TIMING}"
  ct_read_flag_var "$_CT_R_SID" ctxfmt;     _CT_R_FMT="${_CT_FLAG:-$CT_CONTEXT_FORMAT}"
  if [ -e "${_CT_R_BASE}.tz" ]; then
    ct_read_flag_var "$_CT_R_SID" tz
    CT_TZ="$_CT_FLAG"
  fi
  return 0
}

# ct_turn_split as a report shows it. What the session is not measuring is not
# shown apart: its time goes back into the rest.
#   $1 the state file   $2 now   $3 tool timing   $4 wait timing
_ct_report_split() {
  ct_turn_split "$1" "$2"
  if [ "$3" != "on" ] && [ "$_CT_SPLIT_TOOLS" != "-" ]; then
    _CT_SPLIT_REST=$(( _CT_SPLIT_REST + _CT_SPLIT_TOOLS ))
    _CT_SPLIT_TOOLS="-"
  fi
  if [ "$4" != "on" ]; then
    _CT_SPLIT_REST=$(( _CT_SPLIT_REST + _CT_SPLIT_WAIT ))
    _CT_SPLIT_WAIT=0
  fi
  return 0
}

# A line per kind of prompt the main conversation saw, and under the approvals
# what they were for, the five with most time.
#
# These are plain sums of their own waits, so they can add up to more than
# "waited on you", which is a union clipped to turns: two prompts open at once
# count twice here and once there, and a wait outside every turn only here.
#   $1 ct_wait_summary's rows   $2 ct_wait_labels' rows   $3 the labels' width
_ct_print_waits() {
  local summary="$1" labels="$2" width="$3" kind row who asked denied unmeasured total median longest
  local value note label ms n shown=0 more=0
  for kind in question plan approval; do
    while IFS=$'\t' read -r row who asked denied unmeasured total median longest; do
      if [ "$row" != "$kind" ] || [ "$who" != "main" ]; then continue; fi
      value="-"; note=""
      if [ "$asked" -gt 0 ]; then
        value="$(ct_format_duration $(( total / 1000 )))"
        note="$asked asked"
      fi
      [ "$denied" -eq 0 ] || note="$note, $denied denied"
      [ "$unmeasured" -eq 0 ] || note="${note:+$note, }$unmeasured not measured"
      if [ "$asked" -gt 0 ]; then
        [ "$kind" != "approval" ] || note="$note, typical $(ct_format_duration $(( median / 1000 )))"
        note="$note, longest $(ct_format_duration $(( longest / 1000 )))"
      fi
      printf '      %-*s %6s  %s\n' "$(( width + 2 ))" "${kind}s" "$value" "$note"
      [ "$kind" = "approval" ] || continue
      shown=0
      while IFS=$'\t' read -r label ms n; do
        [ -n "$label" ] || continue
        shown=$(( shown + 1 ))
        if [ "$shown" -gt 5 ]; then more=$(( more + 1 )); continue; fi
        note="$n times"
        [ "$n" -ne 1 ] || note="1 time"
        printf '        %-*s %6s  %s\n' "$width" "$label" "$(ct_format_duration $(( ms / 1000 )))" "$note"
      done <<< "$labels"
      [ "$more" -eq 0 ] || printf '        +%s more\n' "$more"
    done <<< "$summary"
  done
  return 0
}

# Where the turn time went, for --session. Nothing at all when no prompt was
# recorded and tool timing is off: turn time alone says nothing "you waited"
# does not. A line without data is left out.
#   $1 the state file   $2 now   $3 tool timing   $4 wait timing
_ct_print_split() {
  local base="$1" now="$2" timing="$3" waiting="$4"
  local summary="" kind who asked denied unmeasured total median longest
  local main=0 main_asked=0 sub="" sub_ms=0 sub_unmeasured=0 value note rest
  local labels="" label ms n shown=0 width=12
  [ "$waiting" != "on" ] || summary="$(ct_wait_summary "$base")"
  [ "$timing" = "on" ] || [ -n "$summary" ] || return 0
  _ct_report_split "$base" "$now" "$timing" "$waiting"

  while IFS=$'\t' read -r kind who asked denied unmeasured total median longest; do
    case "$who" in
      main) main=1; main_asked=$(( main_asked + asked )) ;;
      sub)
        sub_ms=$(( sub_ms + total )); sub_unmeasured=$(( sub_unmeasured + unmeasured ))
        if [ "$asked" -gt 0 ]; then
          note="$asked $kind"
          [ "$asked" -eq 1 ] || note="${note}s"
          sub="${sub:+$sub, }$note"
        fi
        ;;
    esac
  done <<< "$summary"

  # One width for every name below, so that their times end in one column
  # whatever the approvals were for.
  [ -z "$summary" ] || labels="$(ct_wait_labels "$base")"
  while IFS=$'\t' read -r label ms n; do
    [ -n "$label" ] || continue
    shown=$(( shown + 1 ))
    if [ "$shown" -le 5 ] && [ "${#label}" -gt "$width" ]; then width=${#label}; fi
  done <<< "$labels"

  printf '  %-17s %s\n' "turn time" "$(ct_format_duration "$_CT_SPLIT_TURN")"
  [ "$_CT_SPLIT_TOOLS" = "-" ] \
    || printf '    %-*s %6s\n' "$(( width + 4 ))" "tools running" "$(ct_format_duration "$_CT_SPLIT_TOOLS")"

  if [ "$main" = "1" ]; then
    value="-"
    [ "$main_asked" -eq 0 ] || value="$(ct_format_duration "$_CT_SPLIT_WAIT")"
    printf '    %-*s %6s\n' "$(( width + 4 ))" "waited on you" "$value"
    _ct_print_waits "$summary" "$labels" "$width"
  fi

  rest="model, hooks, auto-mode checks"
  [ "$waiting" = "on" ] || rest="waiting on you, $rest"
  [ "$_CT_SPLIT_TOOLS" != "-" ] || rest="tools, $rest"
  printf '    %-*s %6s  %s\n' "$(( width + 4 ))" "everything else" "$(ct_format_duration "$_CT_SPLIT_REST")" "$rest"

  # Outside the split: a subagent's prompt can overlap a running call, or fall
  # after the turn that started it.
  note="$sub"
  [ -z "$note" ] || note="$note, $(ct_format_duration $(( sub_ms / 1000 )))"
  [ "$sub_unmeasured" -eq 0 ] || note="${note:+$note, }$sub_unmeasured not measured"
  [ -z "$note" ] || printf '  %-17s %s\n' "subagent prompts" "$note"
  return 0
}

# The same figures as one JSON object, null when waits are not being measured.
#   $1 the state file   $2 now   $3 tool timing   $4 wait timing
_ct_waited_json() {
  [ "$4" = "on" ] || { echo null; return 0; }
  _ct_report_split "$1" "$2" "$3" "$4"
  jq -n -c --argjson turn "$_CT_SPLIT_TURN" --arg tools "$_CT_SPLIT_TOOLS" \
     --argjson waited "$_CT_SPLIT_WAIT" --argjson rest "$_CT_SPLIT_REST" \
     --arg summary "$(ct_wait_summary "$1")" --arg labels "$(ct_wait_labels "$1")" '
    def rows: split("\n") | map(select(length > 0) | split("\t"));
    def secs: tonumber / 1000 | floor;
    ($summary | rows) as $rows
    | def kind($k):
        ([$rows[] | select(.[0] == $k and .[1] == "main")][0] // [$k, "main", "0", "0", "0", "0", "0", "0"]) as $r
        | ($r[2] | tonumber) as $asked
        | {asked: $asked, denied: ($r[3] | tonumber), unmeasured: ($r[4] | tonumber), secs: ($r[5] | secs),
           typical_secs: (if $asked > 0 then $r[6] | secs else null end),
           longest_secs: (if $asked > 0 then $r[7] | secs else null end)};
    [$rows[] | select(.[1] == "sub")] as $sub
    | {turn_secs: $turn, tools_secs: (if $tools == "-" then null else ($tools | tonumber) end),
       waited_secs: $waited, rest_secs: $rest,
       kinds: {question: kind("question"), plan: kind("plan"), approval: kind("approval")},
       labels: [$labels | rows[] | {label: .[0], secs: (.[1] | secs), asked: (.[2] | tonumber)}],
       subagents: {asked: ([$sub[] | .[2] | tonumber] | add // 0),
                   unmeasured: ([$sub[] | .[4] | tonumber] | add // 0),
                   secs: (([$sub[] | .[5] | tonumber] | add // 0) / 1000 | floor)}}'
}

# The live figures for the session this is run from. Claude Code puts the
# session id in the environment of every command its Bash tool runs, which is
# how the time-awareness skill answers "how long have we been at this" from
# measurement instead of from an impression of the conversation.
session_report() {
  local now turn_start tools rc base sid ctxfmt tooltiming
  local CT_TZ="${CT_TZ:-}"
  # No record yet (1) is a report of its own for a person, and an empty
  # document under --json.
  rc=0
  _ct_report_session || rc=$?
  case "$rc" in
    0) ;;
    1) [ "$CT_JSON" = "1" ] || return 0 ;;
    *) return "$rc" ;;
  esac
  base="$_CT_R_BASE"; sid="$_CT_R_SID"; ctxfmt="$_CT_R_FMT"; tooltiming="$_CT_R_TIMING"
  ct_session_totals "$sid"
  now="$(date +%s)"
  if [ "$CT_JSON" = "1" ]; then
    _ct_session_json "$base" "$now" "$tooltiming"
    return $?
  fi
  echo "Timestamps session"
  echo
  if [ "$_CT_START" -gt 0 ]; then
    echo "  started           $(ct_format_epoch "$_CT_START" "$ctxfmt") $(ct_zone)"
    echo "  elapsed           $(ct_format_duration $(( now - _CT_START )))"
  fi
  echo "  turns             $_CT_TURNS"
  echo "  you waited        $(ct_format_duration "$_CT_WAIT")"
  echo "  away              $(ct_format_duration "$_CT_IDLE")"
  _ct_print_split "$base" "$now" "$tooltiming" "$_CT_R_WAITING"
  if [ -e "${base}.closed" ]; then
    echo "  current turn      none open"
  else
    turn_start="$(ct_read_counter "$base")"
    # An empty or half-written turn file reads as 0, which would be a turn
    # "running" since 1970. ct_turn_open writes it without a lock, so a report
    # can land mid-write; say so instead of inventing a duration.
    if [ "$turn_start" -gt 0 ]; then
      echo "  current turn      running $(ct_format_duration $(( now - turn_start ))), since $(ct_format_epoch "$turn_start" "$ctxfmt")"
    else
      echo "  current turn      unknown"
    fi
  fi
  if [ "$tooltiming" = "on" ]; then
    tools="$(ct_slowest_tools "${base}.tools" 5)"
    echo "  slowest tools     ${tools:-none timed yet}"
  else
    echo "  tool timing       off; turn it on with /timestamps:configure to see which tools took longest"
  fi
  # Every check of the session, the fresh ones too: this is where to look
  # before saying the work is verified, with or without a commit.
  local at outcome n key label="checks"
  while IFS=$'\t' read -r at outcome n key; do
    ct_check_clause_var "$at" "$outcome" "$n" "$key" "$now"
    [ -n "$_CT_CHECK" ] || continue
    printf '  %-17s %s\n' "$label" "$_CT_CHECK"
    label=""
  done < <(ct_checks_rows "$base" "$PWD" | sort -t "$(printf '\t')" -k1,1nr)
  return 0
}

# The timeline as rows for jq: the turnlog's nine fields plus the start and
# end in local ISO 8601, and the open turn last. Lines that are not whole are
# skipped; a torn append must not become a turn.
# ct_turn_split in lib/waits.sh has its own copy of the rule for a whole line.
_ct_turn_rows() {
  local base="$1" now="$2" want_iso="${3:-1}" n start end secs tools tsecs slow hb how f whole
  local iso='%Y-%m-%dT%H:%M:%S%z' start_iso="-" end_iso="-"
  if [ -r "${base}.turnlog" ]; then
    while IFS=$'\t' read -r n start end secs tools tsecs slow hb how; do
      # Each number checked on its own: a joined check passes a line with an
      # empty field as long as the others are digits.
      whole=1
      for f in "$n" "$start" "$end" "$secs" "$hb"; do
        case "$f" in ''|*[!0-9]*) whole=0 ;; esac
      done
      [ "$whole" = "1" ] || continue
      case "$how" in stop|interrupted|error) ;; *) continue ;; esac
      # Only JSON prints the ISO times; the table would pay two `date`
      # processes per row for nothing.
      if [ "$want_iso" = "1" ]; then
        start_iso="$(ct_format_epoch "$start" "$iso")"
        end_iso="$(ct_format_epoch "$end" "$iso")"
      fi
      printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$n" "$start" "$end" "$secs" \
        "$tools" "$tsecs" "$slow" "$hb" "$how" "$start_iso" "$end_iso"
    done < "${base}.turnlog"
  fi
  if [ ! -e "${base}.closed" ]; then
    start="$(ct_read_counter "$base")"
    if [ "$start" -gt 0 ]; then
      # A clock stepped backwards can put the start in the future; a turn
      # cannot have run for less than nothing.
      secs=$(( now - start ))
      if [ "$secs" -lt 0 ]; then secs=0; fi
      start_iso="-"
      [ "$want_iso" = "1" ] && start_iso="$(ct_format_epoch "$start" "$iso")"
      printf '%s\t%s\t-\t%s\t-\t-\t-\t%s\topen\t%s\t-\n' "$(ct_read_counter "${base}.turns")" "$start" \
        "$secs" "$(ct_read_counter "${base}.hb")" "$start_iso"
    fi
  fi
  return 0
}

# The rows above as a JSON array.
_ct_turns_json() {
  _ct_turn_rows "$1" "$2" | jq -R -s '
    def num: if . == "" or . == "-" then null else tonumber end;
    [split("\n")[] | select(length > 0) | split("\t")
     | {n: (.[0] | tonumber), start: (.[1] | tonumber), end: (.[2] | num),
        secs: (.[3] | tonumber), tools: (.[4] | num), tool_secs: (.[5] | num),
        slowest: (if .[6] == "-" then null else (.[6] | split(":") | {tool: .[0], secs: (.[1] | tonumber)}) end),
        heartbeats: (.[7] | tonumber), how: .[8],
        start_local: .[9], end_local: (if .[10] == "-" then null else .[10] end)}]'
}

_ct_session_json() {
  local base="$1" now="$2" timing="$3" turns current="null" start secs slowest checks waited
  command -v jq >/dev/null 2>&1 || { echo "--json needs jq." >&2; return 2; }
  turns="$(_ct_turns_json "$base" "$now")" || turns='[]'
  if [ ! -e "${base}.closed" ]; then
    start="$(ct_read_counter "$base")"
    if [ "$start" -gt 0 ]; then
      secs=$(( now - start ))
      if [ "$secs" -lt 0 ]; then secs=0; fi
      current="{\"start\":$start,\"secs\":$secs}"
    fi
  fi
  slowest="null"
  if [ "$timing" = "on" ]; then
    slowest="$(ct_slowest_tools_tsv "${base}.tools" 5 | jq -R -s -c '
      [split("\n")[] | select(length > 0) | split("\t")
       | {tool: .[1], secs: (((.[0] | tonumber) * 10 + 0.5 | floor) / 10), calls: (.[2] | tonumber)}]')" || slowest="[]"
  fi
  # changed is null where it is unknown: outside a repository, or a work
  # tree too large to walk.
  checks="$(ct_checks_rows "$base" "$PWD" | sort -t "$(printf '\t')" -k1,1nr | jq -R -s -c '
    [split("\n")[] | select(length > 0) | split("\t")
     | {key: .[3], outcome: .[1], at: (.[0] | tonumber), changed: (if .[2] == "-" then null else (.[2] | tonumber) end)}]')" || checks="[]"
  waited="$(_ct_waited_json "$base" "$now" "$timing" "$_CT_R_WAITING")" || waited=null
  jq -n --argjson claude_waited "${waited:-null}" --argjson checks "${checks:-[]}" --argjson start "$_CT_START" --arg start_local "$(ct_format_epoch "$_CT_START" '%Y-%m-%dT%H:%M:%S%z' 2>/dev/null)" \
     --argjson now "$now" --argjson turn_count "$_CT_TURNS" --argjson waiting "$_CT_WAIT" \
     --argjson away "$_CT_IDLE" --argjson current "$current" --arg timing "$timing" \
     --argjson slowest "$slowest" --argjson turns "$turns" '
    {started: (if $start > 0 then $start else null end),
     started_local: (if $start > 0 then $start_local else null end),
     elapsed: (if $start > 0 then ([$now - $start, 0] | max) else 0 end),
     turn_count: $turn_count, waiting: $waiting, away: $away,
     current_turn: $current, tool_timing: ($timing == "on"),
     slowest_tools: $slowest,
     checks: $checks,
     claude_waited: $claude_waited,
     turns: $turns}'
}

# One row per turn of the session this is run from, the open one last.
turns_report() {
  local rc n start secs tools slow how took slowest now
  local CT_TZ="${CT_TZ:-}"
  # No record yet (1) is a report of its own for a person, and an empty
  # document under --json.
  rc=0
  _ct_report_session || rc=$?
  case "$rc" in
    0) ;;
    1) [ "$CT_JSON" = "1" ] || return 0 ;;
    *) return "$rc" ;;
  esac
  now="$(date +%s)"
  if [ "$CT_JSON" = "1" ]; then
    command -v jq >/dev/null 2>&1 || { echo "--json needs jq." >&2; return 2; }
    jq -n --argjson turns "$(_ct_turns_json "$_CT_R_BASE" "$now")" '{turns: $turns}'
    return $?
  fi
  echo "Timestamps turns"
  echo
  printf '  %4s  %-10s %-12s %-6s %-16s %s\n' "#" "started" "took" "tools" "slowest" "how"
  while IFS=$'\t' read -r n start _ secs tools _ slow _ how _; do
    took="$(ct_format_duration "$secs")" || took="?"
    [ "$how" = "open" ] && took="running $took"
    slowest="-"
    if [ "$slow" != "-" ]; then
      slowest="${slow%%:*} $(ct_format_duration "${slow##*:}")"
    fi
    printf '  %4s  %-10s %-12s %-6s %-16s %s\n' "$n" "$(ct_format_epoch "$start" "$_CT_R_FMT")" \
      "$took" "$tools" "$slowest" "$how"
  done < <(_ct_turn_rows "$_CT_R_BASE" "$now" 0)
  return 0
}

# Everything the /timestamps pane draws, as one JSON document, so the hooks
# module asks once and arranges the answer: it measures and records nothing
# itself. The session's own figures are --session --json's, whole; beside
# them the slow calls and the notes sent to the model as the hooks listed
# them, this project's command memory, and the recorded sessions.
#
# A session with no record yet still gets the memory and the history, with
# "session": null. Lines that are not whole are left out of every list: a
# torn append must not become a call.
pane_report() {
  local now rc base sid project session="null" calls told commands history rows
  local config doctor_lines config_file project_config schema approvals=""
  local t_flag t_key t_var t_validator t_sentinel t_empty pinned
  local CT_TZ="${CT_TZ:-}"
  command -v jq >/dev/null 2>&1 || { echo "--pane needs jq." >&2; return 2; }
  CT_JSON=1

  # The settings, for the Settings tab, read before the session's own zone
  # replaces the configured one below: one line per setting in the flag
  # table's order, which is the schema's. The schema supplies what a setting
  # accepts and what it does; the table supplies the flag that changes it and
  # the word that empties it. A setting the project config names is pinned:
  # that file is read second and wins, so changing the person's own would do
  # nothing here, and the pane has to be able to say so.
  ct_load_config "$PWD"
  config_file="$(ct_tilde "$(ct_config_path)")"
  project_config=""
  [ -z "${CT_PROJECT_CONFIG:-}" ] || project_config="$(ct_tilde "$CT_PROJECT_CONFIG")"
  schema="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/schema.json"
  rows=""
  # shellcheck disable=SC2034  # the validator and the empty-value rule are read to consume the line
  while read -r t_flag t_key t_var t_validator t_sentinel t_empty; do
    [ -n "$t_flag" ] || continue
    pinned=0
    if [ -n "${CT_PROJECT_CONFIG:-}" ] && grep -Eq "^[[:space:]]*${t_key}[[:space:]]*=" "$CT_PROJECT_CONFIG" 2>/dev/null; then
      pinned=1
    fi
    rows="${rows}${t_key}"$'\x1f'"${t_flag}"$'\x1f'"${!t_var-}"$'\x1f'"${t_sentinel}"$'\x1f'"${pinned}"$'\n'
  done <<< "$CT_FLAG_TABLE"
  config="$(printf '%s' "$rows" | jq -R -s -c --slurpfile schema "$schema" '
    ($schema[0].keys // {}) as $keys
    | [split("\n")[] | select(length > 0) | split("\u001f") | select(length == 5)
       | . as $row | ($keys[$row[0]] // {}) as $k
       | (($k.values // []) | map(tostring)) as $values
       | {key: $row[0], flag: $row[1], value: $row[2], default: (($k.default // "") | tostring),
          values: $values, describes: ($k.describes // ""),
          kind: (if $values == ["on", "off"] or $values == ["true", "false"] then "toggle"
                 elif ($values | length) > 0 then "choice" else "text" end),
          empty: (if $row[3] == "-" then null else $row[3] end), pinned: ($row[4] == "1")}]')" || config="[]"
  # The doctor, as it prints: the Doctor tab shows the same findings. jq here
  # uses no regex builtin, which a jq built without oniguruma lacks.
  doctor_lines="$(doctor 2>&1 | jq -R -s -c '
    split("\n") | if (last // "") == "" then .[:-1] else . end')" || doctor_lines="[]"

  rc=0
  _ct_report_session || rc=$?
  case "$rc" in
    0|1) ;;
    *) return "$rc" ;;
  esac
  base="$_CT_R_BASE"; sid="$_CT_R_SID"
  now="$(date +%s)"
  if [ "$rc" = "0" ]; then
    ct_session_totals "$sid"
    session="$(_ct_session_json "$base" "$now" "$_CT_R_TIMING")" || session="null"
  fi
  calls="$( { cat "${base}.calls" 2>/dev/null || :; } | jq -R -s -c '
    [split("\n")[] | split("\t") | select(length == 6)
     | (.[0] | tonumber? // null) as $at | (.[1] | tonumber? // null) as $ms
     | select($at != null and $ms != null and (.[4] == "ok" or .[4] == "fail" or .[4] == "limit"))
     | {at: $at, ms: $ms, tool: .[2], key: (if .[3] == "-" or .[3] == "" then null else .[3] end),
        outcome: .[4], subagent: (.[5] == "1")}]')" || calls="[]"
  told="$( { cat "${base}.told" 2>/dev/null || :; } | jq -R -s -c '
    [split("\n")[] | split("\t") | select(length >= 3)
     | (.[0] | tonumber? // null) as $at | select($at != null and .[1] != "")
     | {at: $at, kind: .[1], text: (.[2:] | join(" "))}]')" || told="[]"
  project="$(ct_project_name "$PWD")"
  rows=""
  case "$project" in
    ''|-) project="" ;;
    *)
      rows="$(ct_command_stats "$(ct_commands_path)" "$project")"
      ct_waits_path_var
      approvals="$(ct_wait_stats "$_CT_WAITS_PATH" "$project")"
      ;;
  esac
  approvals="$(_ct_approvals_json "$approvals" "")" || approvals="[]"
  commands="$(printf '%s\n' "$rows" | jq -R -s -c '
    [split("\n")[] | select(length > 0) | split("\t") | select(length >= 8)
     | {key: .[0], runs: (.[1] | tonumber), median_ms: (.[2] | tonumber), last_ms: (.[3] | tonumber),
        failed: (.[4] | tonumber), stopped: (.[5] | tonumber), limit_ms: (.[6] | tonumber), max_ms: (.[7] | tonumber)}]')" || commands="[]"
  # The file is capped at HISTORY_LIMIT lines; the tail keeps a hand-grown one cheap.
  history="$( { tail -n 400 "$(ct_history_path)" 2>/dev/null || :; } | jq -R -s -c '
    [split("\n")[] | split("\t") | select(length >= 6 and length <= 9)
     | [.[1:6][] | tonumber? // null] as $n | select(($n | index(null)) == null)
     | {when: .[0], secs: $n[0], turns: $n[1], waited: $n[2], idle: $n[3], failed: $n[4],
        project: (if (.[6] // "-") == "-" or .[6] == "" then null else .[6] end)}]')" || history="[]"
  jq -n --argjson config "${config:-[]}" --argjson doctor "${doctor_lines:-[]}" --arg config_file "$config_file" \
     --arg project_config "$project_config" \
     --argjson now "$now" --arg project "$project" --argjson session "${session:-null}" \
     --argjson calls "${calls:-[]}" --argjson told "${told:-[]}" --argjson commands "${commands:-[]}" \
     --argjson history "${history:-[]}" --argjson approvals "${approvals:-[]}" --arg tz "$CT_TZ" --arg zone "$(ct_zone 2>/dev/null)" \
     --arg slow "$CT_SLOW_TOOL_AFTER" --arg timing "$CT_TOOL_TIMING" --arg memory "$CT_COMMAND_MEMORY" \
     --arg raise "$CT_RAISE_LIMIT" --arg check "$CT_CHECK_NOTE" \
     --arg waits "$CT_WAIT_TIMING" --arg approval "$CT_APPROVAL_NOTE" --arg longwait "$CT_LONG_WAIT_AFTER" '
    {now: $now, project: (if $project == "" then null else $project end), session: $session,
     calls: $calls, told: $told, commands: $commands, approvals: $approvals, history: $history,
     config: $config, config_file: $config_file,
     project_config: (if $project_config == "" then null else $project_config end), doctor: $doctor,
     settings: {tz: (if $tz == "" then null else $tz end), zone: $zone,
                slow_tool_after: ($slow | tonumber? // 0), tool_timing: $timing,
                command_memory: $memory, raise_limit: $raise, check_note: $check,
                wait_timing: $waits, approval_note: $approval, long_wait_after: ($longwait | tonumber? // 0)}}'
}

# The median and last columns of one row of the commands report, into
# _CT_CMD_MEDIAN and _CT_CMD_NEWEST. A command that has only ever been stopped at its
# limit has no finished run to time, and a dash says so where 0s would not.
#   $1 finished runs   $2 median ms   $3 last ms
commands_times() {
  if [ "${1:-0}" -gt 0 ] 2>/dev/null; then
    _CT_CMD_MEDIAN="$(ct_format_duration $(( ${2:-0} / 1000 )))"
    _CT_CMD_NEWEST="$(ct_format_duration $(( ${3:-0} / 1000 )))"
  else
    _CT_CMD_MEDIAN="-"
    _CT_CMD_NEWEST="-"
  fi
}

# ct_wait_stats's rows as the approvals array --commands --json and --pane give.
#   $1 the rows   $2 "all" when each row starts with its project
_ct_approvals_json() {
  printf '%s\n' "$1" | jq -R -s -c --arg mode "$2" '
    [split("\n")[] | select(length > 0) | split("\t")
     | (if $mode == "all" then {project: .[0]} else {} end) as $p
     | (if $mode == "all" then .[1:] else . end)
     | $p + {label: .[0], asked: (.[1] | tonumber), denied: (.[2] | tonumber),
             typical_ms: (.[3] | tonumber), longest_ms: (.[4] | tonumber), last: (.[5] | tonumber)}]'
}

# The second table of --commands: what was asked for approval, and how long the
# answers took.
#   $1 ct_wait_stats's rows   $2 "all" when each row starts with its project
_ct_print_approvals() {
  local rows="$1" mode="$2" proj label asked denied med max last kw=7 pw=7 head=""
  # A single project's rows are one field short; the missing name is put in
  # front so that one read serves both.
  [ "$mode" = "all" ] || rows="$(awk '{ print "-\t" $0 }' <<< "$rows")"
  while IFS=$'\t' read -r proj label _; do
    [ "${#proj}" -gt "$pw" ] && pw="${#proj}"
    [ "${#label}" -gt "$kw" ] && kw="${#label}"
  done <<< "$rows"
  echo "  approvals"
  [ "$mode" != "all" ] || head="$(printf "%-${pw}s  " "project")"
  printf "  %s%-${kw}s %5s %6s %9s %9s  %s\n" "$head" "command" "asked" "denied" "typical" "longest" "last asked"
  while IFS=$'\t' read -r proj label asked denied med max last; do
    [ "$mode" != "all" ] || head="$(printf "%-${pw}s  " "$proj")"
    printf "  %s%-${kw}s %5s %6s %9s %9s  %s\n" "$head" "$label" "$asked" "$denied" \
      "$(ct_format_duration $(( med / 1000 )))" "$(ct_format_duration $(( max / 1000 )))" \
      "$(ct_format_epoch "$last" '%Y-%m-%d')"
  done <<< "$rows"
  return 0
}

# What the duration memory knows: per command, how many runs, the median, the
# last and the failures, for this directory's project unless --project names
# another or "all". Under it, the approvals of the same projects.
commands_report() {
  local file project mode="" rows approvals key runs med last failed proj kw=7 pw=7
  ct_load_config "$PWD"
  file="$(ct_commands_path)"
  if [ "$CT_COMMANDS_ALL" = "1" ]; then
    mode="all"
    project=""
  else
    project="${CT_STATS_PROJECT:-$(ct_project_name "$PWD")}"
  fi
  # Commands are kept per project, so outside one there is nothing to show
  # unless a project is named.
  if [ -z "$mode" ] && { [ -z "$project" ] || [ "$project" = "-" ]; }; then
    if [ "$CT_JSON" = "1" ]; then
      command -v jq >/dev/null 2>&1 || { echo "--json needs jq." >&2; return 2; }
      jq -n '{project: null, all: false, commands: [], approvals: []}'
      return $?
    fi
    echo "Commands are kept per project, and this directory is not in one."
    echo "Pass --project=NAME or --project=all."
    return 0
  fi
  rows="$(ct_command_stats "$file" "$project" "$mode")"
  ct_waits_path_var
  approvals="$(ct_wait_stats "$_CT_WAITS_PATH" "$project" "$mode")"
  if [ "$CT_JSON" = "1" ]; then
    command -v jq >/dev/null 2>&1 || { echo "--json needs jq." >&2; return 2; }
    # project is only ever a name; the all-projects mode says so in all.
    printf '%s\n' "$rows" | jq -R -s --arg project "$project" --arg mode "$mode" \
      --argjson approvals "$(_ct_approvals_json "$approvals" "$mode")" '
      {project: (if $mode == "all" then null else $project end), all: ($mode == "all"),
       commands: [split("\n")[] | select(length > 0) | split("\t")
         | if $mode == "all"
           then {project: .[0], key: .[1], runs: (.[2] | tonumber), median_ms: (.[3] | tonumber), last_ms: (.[4] | tonumber), failed: (.[5] | tonumber), stopped: (.[6] | tonumber), limit_ms: (.[7] | tonumber), max_ms: (.[8] | tonumber)}
           else {key: .[0], runs: (.[1] | tonumber), median_ms: (.[2] | tonumber), last_ms: (.[3] | tonumber), failed: (.[4] | tonumber), stopped: (.[5] | tonumber), limit_ms: (.[6] | tonumber), max_ms: (.[7] | tonumber)} end],
       approvals: $approvals}'
    return $?
  fi
  if [ "$mode" = "all" ]; then
    echo "Timestamps commands, all projects"
  else
    echo "Timestamps commands in $project"
  fi
  echo
  if [ "$CT_COMMAND_MEMORY" != "on" ]; then
    echo "  COMMAND_MEMORY is off; turn it on with /timestamps:configure to start recording."
    [ -n "$rows$approvals" ] && echo
  fi
  if [ -z "$rows" ]; then
    if [ -n "$approvals" ]; then
      _ct_print_approvals "$approvals" "$mode"
    else
      echo "  Nothing recorded yet."
    fi
    return 0
  fi
  # Columns as wide as their longest entry, so a long key does not push the
  # figures on its row out of line with the others.
  if [ "$mode" = "all" ]; then
    while IFS=$'\t' read -r proj key _; do
      [ "${#proj}" -gt "$pw" ] && pw="${#proj}"
      [ "${#key}" -gt "$kw" ] && kw="${#key}"
    done <<< "$rows"
    printf "  %-${pw}s  %-${kw}s %5s %9s %9s %7s %8s\n" "project" "command" "runs" "median" "last" "failed" "stopped"
    while IFS=$'\t' read -r proj key runs med last failed stopped _; do
      commands_times "$runs" "$med" "$last"
      printf "  %-${pw}s  %-${kw}s %5s %9s %9s %7s %8s\n" "$proj" "$key" "$runs" \
        "$_CT_CMD_MEDIAN" "$_CT_CMD_NEWEST" "$failed" "$stopped"
    done <<< "$rows"
  else
    while IFS=$'\t' read -r key _; do
      [ "${#key}" -gt "$kw" ] && kw="${#key}"
    done <<< "$rows"
    printf "  %-${kw}s %5s %9s %9s %7s %8s\n" "command" "runs" "median" "last" "failed" "stopped"
    while IFS=$'\t' read -r key runs med last failed stopped _; do
      commands_times "$runs" "$med" "$last"
      printf "  %-${kw}s %5s %9s %9s %7s %8s\n" "$key" "$runs" \
        "$_CT_CMD_MEDIAN" "$_CT_CMD_NEWEST" "$failed" "$stopped"
    done <<< "$rows"
  fi
  if [ -n "$approvals" ]; then
    echo
    _ct_print_approvals "$approvals" "$mode"
  fi
  return 0
}

# A single place to answer "why is it not doing what I configured". Everything
# here is something that has actually gone wrong: a missing jq, a config that
# does not parse, or a pinned zone the platform cannot resolve.
doctor() {
  local problems=0
  ct_load_config

  echo "Timestamps doctor"
  echo

  echo "Platform"
  echo "  uname           $(uname -s)"
  if date --version >/dev/null 2>&1; then
    echo "  date            $(date --version | head -1)"
  else
    echo "  date            BSD or other non-GNU date"
  fi
  echo "  zoneinfo        $([ -d "$ZONEINFO" ] && echo "present" || echo "absent")"
  echo

  echo "Dependencies"
  if command -v jq >/dev/null 2>&1; then
    echo "  jq              $(jq --version)"
  else
    echo "  jq              MISSING - timestamps are disabled entirely."
    echo "                  macOS: brew install jq | Debian: sudo apt-get install jq"
    echo "                  Windows: winget install jqlang.jq"
    problems=$((problems + 1))
  fi
  echo "  bash            ${BASH_VERSION:-unknown}"
  echo

  echo "Configuration"
  echo "  enabled         $CT_ENABLED$([ "$CT_ENABLED" != "on" ] && echo " - the plugin is switched off; nothing below is actually running")"
  if [ -n "${CT_CONFIG_PROBLEMS:-}" ]; then
    echo "  PROBLEMS"
    printf '%s\n' "$CT_CONFIG_PROBLEMS" | sed 's/^  /    /'
    problems=$((problems + 1))
  fi
  local file
  file="$(ct_config_path)"
  if [ -r "$file" ]; then
    echo "  file            $(ct_tilde "$file")"
  else
    echo "  file            $(ct_tilde "$file") (absent, using defaults)"
  fi
  if [ -n "${CT_PROJECT_CONFIG:-}" ]; then
    echo "  project file    $(ct_tilde "$CT_PROJECT_CONFIG")"
  elif [ -n "${CT_PROJECT_SEARCH_CAPPED:-}" ]; then
    echo "  project file    none found, but the search stopped after 40 levels"
    echo "                  rather than reaching the top, so one further up was"
    echo "                  not looked at."
  else
    echo "  project file    none for this directory"
  fi
  echo "  timezone        ${CT_TZ:-<machine local>}"
  if ct_tz_unhonoured; then
    echo "                  PROBLEM - this platform cannot resolve '$CT_TZ',"
    echo "                  so local time is shown instead. Use --tz=local, or"
    echo "                  UTC/GMT which need no timezone database."
    problems=$((problems + 1))
  fi
  echo "  display format  $CT_DISPLAY_FORMAT -> $(ct_now "$CT_DISPLAY_FORMAT")"
  echo "  context format  $CT_CONTEXT_FORMAT -> $(ct_now "$CT_CONTEXT_FORMAT") $(ct_zone)"
  echo "  marker          $CT_MARKER_TEMPLATE"
  echo "  entrypoint      ${CLAUDE_CODE_ENTRYPOINT:-<unset>}"

  # Whether a marker has ever actually reached the screen from this client.
  # Everything else here describes what the plugin intends to draw; this is the
  # only line that reports what it has drawn, which is the difference between
  # an install to repair and a client discarding what it was handed.
  local drawn_file drawn_at drawn_age drawn_now
  drawn_file="$(ct_drawn_path)"
  drawn_at=""
  [ -r "$drawn_file" ] && drawn_at="$(cat "$drawn_file" 2>/dev/null)"
  case "$drawn_at" in
    "" | *[!0-9]*)
      echo "  marker drawn    never from this client ($(ct_client_key))"
      echo "                  markers appear as messages are displayed, so a"
      echo "                  session that has shown none yet is expected here"
      ;;
    *)
      # An age needs both ends. ct_epoch reports 0 when `date` cannot be
      # reached, and subtracting a real time from that gives a large negative
      # number that the clamp below would report as "0s ago" -- the most
      # reassuring answer possible at the one moment nothing is known. Say so
      # instead. The clamp still stands for the case it was written for, a
      # clock that stepped backwards over a record made moments ago.
      drawn_now="$(ct_epoch)"
      if [ "$drawn_now" = "0" ]; then
        echo "  marker drawn    time unknown: this client has drawn, but the"
        echo "                  clock cannot be read to say how long ago"
      else
        drawn_age=$(( drawn_now - drawn_at ))
        [ "$drawn_age" -lt 0 ] && drawn_age=0
        # ct_format_duration, not ct_format_elapsed: the latter prefixes a "+"
        # because it renders a turn's length, and "+3s ago" reads as neither.
        echo "  marker drawn    $(ct_format_duration "$drawn_age") ago from this client ($(ct_client_key))"
      fi
      ;;
  esac
  echo "  elapsed         $CT_ELAPSED"
  echo "  slow after      $([ "$CT_SLOW_AFTER" -gt 0 ] 2>/dev/null && echo "${CT_SLOW_AFTER}s" || echo "off")"
  echo "  idle marker     $([ "$CT_IDLE_AFTER" -gt 0 ] 2>/dev/null && echo "after ${CT_IDLE_AFTER}s" || echo "off")"
  echo "  date rollover   $CT_DATE_ROLLOVER"
  echo "  summary         $CT_SUMMARY"
  echo "  subagents       $CT_SUBAGENTS"
  echo "  history         $CT_HISTORY, keeping $CT_HISTORY_LIMIT"
  echo "  tool timing     $CT_TOOL_TIMING"
  echo "  heartbeat       $([ "$CT_HEARTBEAT_AFTER" -gt 0 ] 2>/dev/null && echo "every ${CT_HEARTBEAT_AFTER}s" || echo "off")"
  echo "  slow tool note  $([ "$CT_SLOW_TOOL_AFTER" -gt 0 ] 2>/dev/null && echo "after ${CT_SLOW_TOOL_AFTER}s" || echo "off")"
  echo "  resume note     $CT_RESUME_NOTE"
  local cm_file cm_dir cm_runs=0 cm_write="not writable"
  cm_file="$(ct_commands_path)"
  cm_dir="$(dirname "$cm_file")"
  [ -r "$cm_file" ] && cm_runs="$(wc -l < "$cm_file" | tr -d ' ')"
  if [ -e "$cm_file" ]; then
    [ -w "$cm_file" ] && cm_write="writable"
  elif [ -d "$cm_dir" ] && [ -w "$cm_dir" ]; then
    cm_write="writable"
  fi
  echo "  command memory  $CT_COMMAND_MEMORY, $cm_runs runs recorded, $cm_write"
  echo "  raise limit     $CT_RAISE_LIMIT"
  echo "  check note      $CT_CHECK_NOTE"
  echo "  wait timing     $CT_WAIT_TIMING"
  echo "  approval note   $CT_APPROVAL_NOTE"
  echo "  long wait note  $([ "$CT_LONG_WAIT_AFTER" -gt 0 ] 2>/dev/null && echo "after ${CT_LONG_WAIT_AFTER}s" || echo "off")"
  echo

  echo "State"
  local dir
  dir="$(ct_state_dir)"
  if ct_state_ready; then
    echo "  directory       $dir (writable)"
  else
    echo "  directory       $dir NOT USABLE - missing, a symlink, not"
    echo "                  writable, or owned by another user. Elapsed time"
    echo "                  and the summary will not work."
    problems=$((problems + 1))
  fi
  echo

  echo -n "Preview           "; preview
  echo
  if [ "$problems" -eq 0 ]; then
    echo "No problems found."
  else
    echo "$problems problem(s) found, described above."
    return 1
  fi
}

# Render one value for the config file.
#
# The parser trims whitespace and unwraps a matching pair of quotes, which
# makes quoting the escape mechanism for a value whose own edges matter. A
# marker ending in a space is the case that needs it: it is legal, meaningful,
# and used to come back one character shorter than it went in.
conf_value() {
  local v="${1:-}"
  case "$v" in
    ''|*[!\ ]*)
      case "$v" in
        ' '*|*' '|\"*|\'*) printf "'%s'" "$v" ;;
        *)                 printf '%s' "$v" ;;
      esac
      ;;
    *) printf "'%s'" "$v" ;;
  esac
}

# Write a file by building it beside the target and renaming over it.
#
# ct_load_config reads the config from five hooks, and message-display reads it
# on every displayed message, so a writer that truncates in place can be caught
# mid-write: the reader sees a partial file and silently falls back to defaults
# for the keys not written yet. Rename is atomic on every filesystem this runs
# on, so a reader sees either the whole old file or the whole new one. Same
# shape ct_write_facts and ct_history_append already use.
#
# The temp file sits beside the target rather than in a temp directory, because
# a rename across filesystems is not atomic and is not even the same syscall.
# That is also why the link is resolved before the temp name is chosen: the
# file a link names can live on another filesystem than the link itself.
#
# A symlinked target is followed to the file it names rather than renamed over.
# Renaming replaces the name, so an unresolved link is itself replaced by a
# regular file: the wizard reports success, and the file the link pointed at
# keeps the old settings until the next relink throws the new ones away.
# Symlinking the config into a dotfiles repository is the ordinary way to
# version it, so that detachment is silent and costs the user their settings.
#
# readlink -f resolves a chain in one call but is GNU-only, and this has to run
# on macOS and Git Bash, so the chain is walked here. A relative target is
# relative to the directory the link sits in. The hop limit ends a symlink
# loop; a target still unresolved after it is refused rather than written over,
# because writing at that point would replace the last link in the loop.
_ct_write_atomic() {
  local file="$1" tmp target hops=0
  while [ -L "$file" ]; do
    if [ "$hops" -ge 40 ]; then return 1; fi
    target="$(readlink "$file")" || return 1
    case "$target" in
      /*) file="$target" ;;
      *)  case "$file" in
            */*) file="${file%/*}/$target" ;;
            *)   file="$target" ;;
          esac ;;
    esac
    hops=$((hops + 1))
  done
  tmp="$file.$$"
  cat > "$tmp" || { rm -f "$tmp" 2>/dev/null; return 1; }
  mv "$tmp" "$file" || { rm -f "$tmp" 2>/dev/null; return 1; }
  return 0
}

write_config() {
  local file dir
  file="$(ct_config_path)"
  dir="$(dirname "$file")"
  mkdir -p "$dir"
  _ct_write_atomic "$file" <<CONF
# claude-timestamp configuration
# Written by setup.sh -- safe to edit by hand. Run /timestamps:configure to change it
# interactively. Unknown keys are ignored.

# Master switch. off silences every hook without uninstalling the plugin.
ENABLED=$CT_ENABLED

# IANA timezone name, or empty for the machine's local time.
TZ=$(conf_value "$CT_TZ")

# 24h | short | 12h | iso, or any strftime string (anything with a % in it).
DISPLAY_FORMAT=$(conf_value "$CT_DISPLAY_FORMAT")
CONTEXT_FORMAT=$(conf_value "$CT_CONTEXT_FORMAT")

# The marker's layout. %time %elapsed %tool %date are the parts, and a {...}
# group disappears when every part inside it is empty.
MARKER=$(conf_value "$CT_MARKER_TEMPLATE")

# Show how long the turn took, e.g. [14:03 +2m14s].
ELAPSED=$CT_ELAPSED

# Name the slowest tool in the marker, through %tool, once a turn takes at
# least this many seconds. Needs TOOL_TIMING. 0 disables.
SLOW_AFTER=$CT_SLOW_AFTER

# Mark a gap of at least this many seconds between messages. 0 disables.
IDLE_AFTER=$CT_IDLE_AFTER

# Show the date on the first message after the session crosses midnight.
DATE_ROLLOVER=$CT_DATE_ROLLOVER

# Report how long the session ran, and how much of it was spent waiting.
SUMMARY=$CT_SUMMARY

# Stamp messages from subagents as well as the main conversation.
SUBAGENTS=$CT_SUBAGENTS

# Record what each tool call cost and name the slowest in the session summary.
# This, HEARTBEAT_AFTER, SLOW_TOOL_AFTER, COMMAND_MEMORY and CHECK_NOTE cost
# a few milliseconds per tool call rather than per message; HEARTBEAT_AFTER=0,
# SLOW_TOOL_AFTER=0, COMMAND_MEMORY=off, CHECK_NOTE=off and TOOL_TIMING=off
# together bring back the free path.
TOOL_TIMING=$CT_TOOL_TIMING

# Record each finished session, and how many to keep. Timings only: no message
# text, no tool arguments, no paths. PROJECTS additionally names the project
# directory in each row -- never the path above it.
HISTORY=$CT_HISTORY
HISTORY_LIMIT=$CT_HISTORY_LIMIT
PROJECTS=$CT_PROJECTS

# Tell Claude the local time each prompt was sent. false also silences the
# heartbeat, slow tool, slow commands, approval, long wait, resumption and
# time-awareness pointer notes.
INJECT_CONTEXT=$CT_INJECT_CONTEXT

# Tell Claude how long the open turn has run, every this many seconds. 0 disables.
HEARTBEAT_AFTER=$CT_HEARTBEAT_AFTER

# Tell Claude when one tool call took at least this many seconds. 0 disables.
SLOW_TOOL_AFTER=$CT_SLOW_TOOL_AFTER

# Tell Claude, when a session starts, how long ago this conversation or
# project was last active. Read from Claude Code's own transcripts.
RESUME_NOTE=$CT_RESUME_NOTE

# Remember how long each Bash command takes in each project: a short key
# such as "npm test", never the full command line. Tells Claude at session
# start which commands are usually slow here.
COMMAND_MEMORY=$CT_COMMAND_MEMORY

# Raise the time limit of a Bash call before it runs, when the command memory
# says it would be stopped: to one and a half times the longest run seen, or
# twice the limit it was stopped at. Claude is told each time. Never lowers a
# limit, never approves a call. Needs COMMAND_MEMORY, and INJECT_CONTEXT=false
# switches it off as well.
RAISE_LIMIT=$CT_RAISE_LIMIT

# Keep track of the checks Claude runs (tests, linters, builds, by the words
# in the command) and tell it, after a commit, a push or a pull request,
# which of them failed or have had files change since they ran.
CHECK_NOTE=$CT_CHECK_NOTE

# Measure how long approvals, questions and plans wait for an answer, remember
# it and report it.
WAIT_TIMING=$CT_WAIT_TIMING

# Tell Claude, when a session starts, which commands often ask for approval in
# this project. Needs WAIT_TIMING, and INJECT_CONTEXT=false silences it.
APPROVAL_NOTE=$CT_APPROVAL_NOTE

# Tell Claude when an answer took this many seconds or more. 0 disables. Needs
# WAIT_TIMING, and INJECT_CONTEXT=false silences it.
LONG_WAIT_AFTER=$CT_LONG_WAIT_AFTER

# Claude Code only: a ticking turn clock in the footer, and a slow tool's time
# while it runs past its usual time. Display only.
LIVE=$CT_LIVE
CONF
  echo "Wrote $(ct_tilde "$file")"
}

# Change the settings named in the user's config, each on its own line, and
# leave every other line as it is: the comments, the order, a key a newer
# version wrote, and above all the settings the file does not mention.
#
# write_config spells out every setting, which is right for the wizard, whose
# answers are every setting. Done for one change it pins each default the
# person never chose at the value it has today, and a later release that
# moves a default then no longer reaches them. The pane changes one setting
# at a time, so it writes through this.
#
# "$@" is KEY=value for each setting named, validated and sentinel-resolved by
# main. A key already in the file is changed where it stands, and a second
# line for the same key is dropped rather than left to disagree with the
# first; a key not in the file is added at the end.
write_named_only() {
  local file existing="" pair key value line trimmed out seen
  file="$(ct_config_path)"
  mkdir -p "$(dirname "$file")"
  [ -r "$file" ] && existing="$(cat "$file")"
  [ -n "$existing" ] || existing="# claude-timestamp configuration"
  for pair in "$@"; do
    key="${pair%%=*}"
    value="${pair#*=}"
    out=""
    seen=0
    while IFS= read -r line || [ -n "$line" ]; do
      # The parser trims the key, so "  KEY = x" is this key too.
      trimmed="${line#"${line%%[![:space:]]*}"}"
      case "$trimmed" in
        "$key="*|"$key "*=*|"$key	"*=*)
          if [ "$seen" = "0" ]; then
            out="${out}${key}=$(conf_value "$value")"$'\n'
            seen=1
          fi
          ;;
        *) out="${out}${line}"$'\n' ;;
      esac
    done <<< "$existing"
    [ "$seen" = "1" ] || out="${out}${key}=$(conf_value "$value")"$'\n'
    existing="${out%$'\n'}"
  done
  printf '%s\n' "$existing" | _ct_write_atomic "$file"
  echo "Wrote $(ct_tilde "$file")"
}

# Write a project's own settings, keeping the file to just what it overrides.
#
# A project config exists to pin one or two things, so writing every setting
# would shadow the user's configuration entirely and silently freeze it at
# today's values. Only the settings named on the command line are written,
# merged with whatever the file already pinned.
write_project_config() {
  local file dir key value existing out="" named line ekey known="" carried pair
  local t_flag t_key t_var t_validator t_sentinel t_empty
  # $PWD/.claude/claude-timestamp.conf is the account config when $PWD is the
  # home directory, and ct_find_project_config refuses to read that file as a
  # project layer. Writing it here would produce a file that calls itself a
  # project config, is never loaded as one, and has lost every comment in the
  # account config it replaced.
  #
  # Compared two ways, and refused if either matches. Physically-resolved
  # paths catch a symlinked home; the raw strings are a fail-safe for the
  # asymmetric case where resolving $HOME fails (permissions, a dangling
  # symlink) while resolving $PWD does not -- a resolved-only comparison would
  # then compare a real path against a stale fallback and could miss a literal
  # match it would otherwise have caught. Refusing a legitimate project write
  # costs a re-run; missing home costs silently rewriting the account config,
  # so the fail-safe direction is to refuse.
  local here here_home
  here="$(cd "$PWD" 2>/dev/null && pwd -P)" || here="$PWD"
  here_home="$(cd "${HOME:-}" 2>/dev/null && pwd -P)" || here_home="${HOME:-}"
  if [ -n "${HOME:-}" ] && { [ "$here" = "$here_home" ] || [ "$PWD" = "$HOME" ]; }; then
    echo "--project writes .claude/claude-timestamp.conf in the current directory," >&2
    echo "and here that is your account configuration, not a project's. Run it from" >&2
    echo "a project directory, or drop --project to change your account settings." >&2
    return 2
  fi
  file="$PWD/$CT_CONFIG_NAME"
  dir="$(dirname "$file")"
  mkdir -p "$dir"

  existing=""
  [ -r "$file" ] && existing="$(cat "$file")"

  # "$@" is KEY=value for every setting named on this run, already
  # sentinel-resolved by main. Presence in that list IS "was it named", which
  # is what the twenty-one positional parameters and a separate marker_named
  # flag used to encode -- MARKER needed one because its legitimately-named
  # value can itself be the empty string, and an empty slot could not tell that
  # apart from "not named".
  named=""
  for pair in "$@"; do
    named="${named}|${pair%%=*}|"
  done

  # Walked in table order, so the table decides the file's layout too and the
  # list of keys this function knows about is not a fifth copy of one.
  # shellcheck disable=SC2034  # the trailing columns are read to consume the
  # line; only the flag and the key matter to this writer.
  while read -r t_flag t_key t_var t_validator t_sentinel t_empty; do
    [ -n "$t_flag" ] || continue
    key="$t_key"
    known="${known}${key}|"

    value=""
    carried=0
    case "$named" in
      *"|${key}|"*)
        for pair in "$@"; do
          [ "${pair%%=*}" = "$key" ] && value="${pair#*=}"
        done
        ;;
      *)
        # Not named now. Keep it only if this project already pinned it -- and
        # test that by whether the key is present in the file, not by whether
        # the value that comes back is empty. Both an absent key and a key
        # pinned to the empty string (TZ=, or MARKER=) extract
        # as "", so emptiness alone cannot tell "nothing to keep" from "keep an
        # empty pin"; presence can.
        # A here-string, not a pipe: `grep -q` exits as soon as it finds a
        # match, and on a config bigger than the pipe buffer that closes the
        # read end while printf is still writing, giving printf SIGPIPE.
        # Under this script's own pipefail, that reports the PIPELINE as
        # failed even though grep found exactly what it was looking for, so
        # `if` took the "not present" branch and dropped a real key. A
        # here-string feeds grep from a temp file bash itself writes, so the
        # match result no longer depends on how much of it grep chose to read.
        if grep -q "^${key}=" <<< "$existing"; then
          value="$(sed -n "s/^${key}=//p" <<< "$existing" | tail -1)"
          carried=1
        else
          continue
        fi
        ;;
    esac

    # A carried value is raw text lifted verbatim out of the existing file --
    # already in its written form, quotes and all. Serialising it again is how
    # one quote pair becomes two, then three on the next unrelated write. Only
    # a value that came from a flag this run is still semantic and needs
    # conf_value to render it.
    if [ "$carried" = "1" ]; then
      out="${out}${key}=${value}
"
    else
      out="${out}${key}=$(conf_value "$value")
"
    fi
  done <<TABLE
$CT_FLAG_TABLE
TABLE
  known="|${known}"

  # A key this run does not recognise -- one a newer version of the plugin
  # wrote -- is carried over unchanged rather than dropped. lib/config.sh
  # promises that a config a newer version writes stays readable by an older
  # one; silently losing such a key the next time this (older) setup.sh
  # rewrites the file would break that promise the moment the file is
  # written, not merely read.
  if [ -n "$existing" ]; then
    while IFS= read -r line; do
      case "$line" in
        '') continue ;;
        '#'*)
          # A comment somebody wrote by hand is theirs, not ours to drop.
          # Skipped only when it is one of the three this function writes.
          case "$line" in
            '# claude-timestamp settings for this project'|\
            '# Layered over your own configuration, which still supplies everything'|\
            '# not listed here. Run /timestamps:configure to change it.') continue ;;
          esac
          out="${out}${line}
"
          continue
          ;;
        *=*) ekey="${line%%=*}" ;;
        *)   continue ;;
      esac
      case "$ekey" in
        *[![:upper:][:digit:]_]*|'') continue ;;
      esac
      case "$known" in
        *"|${ekey}|"*) continue ;;
      esac
      out="${out}${line}
"
    done < <(printf '%s\n' "$existing")
  fi

  if [ -z "$out" ]; then
    echo "Nothing to write: name at least one setting, for example --elapsed=off." >&2
    return 1
  fi

  {
    echo "# claude-timestamp settings for this project"
    echo "# Layered over your own configuration, which still supplies everything"
    echo "# not listed here. Run /timestamps:configure to change it."
    echo
    printf '%s' "$out"
  } | _ct_write_atomic "$file"
  echo "Wrote $(ct_tilde "$file")"
}

# Prints the effective settings for whoever ran --show (or the /timestamps:configure
# slash command's "how it looks" path) to confirm what is actually configured,
# without reading the config file -- or two, once a project layer is
# involved -- by hand.
#
# tools/check-docs.sh's show-config-completeness gate asserts every
# CT_FLAG_TABLE row's variable is referenced somewhere in this function's
# body. It exists because PROJECTS once reached the flag table and
# write_config's heredoc but never this function: the setting parsed, wrote,
# and validated correctly, yet --show had no line for it, so nothing could
# confirm from the command line that it had taken.
show_config() {
  ct_load_config
  local file
  file="$(ct_config_path)"
  if [ -r "$file" ]; then
    echo "Config: $(ct_tilde "$file")"
  else
    echo "Config: $(ct_tilde "$file") (not created yet, showing defaults)"
  fi
  echo
  [ -n "${CT_PROJECT_CONFIG:-}" ] && echo "Project: $(ct_tilde "$CT_PROJECT_CONFIG") (layered on top)"
  echo
  echo "  Enabled         $CT_ENABLED"
  echo "  Timezone        ${CT_TZ:-<machine local>}"
  echo "  Display format  $CT_DISPLAY_FORMAT"
  echo "  Context format  $CT_CONTEXT_FORMAT"
  echo "  Marker          $CT_MARKER_TEMPLATE"
  echo "  Elapsed         $CT_ELAPSED"
  echo "  Slow after      $CT_SLOW_AFTER s"
  echo "  Idle marker     $CT_IDLE_AFTER s"
  echo "  Date rollover   $CT_DATE_ROLLOVER"
  echo "  Summary         $CT_SUMMARY"
  echo "  Subagents       $CT_SUBAGENTS"
  echo "  Tool timing     $CT_TOOL_TIMING"
  echo "  History         $CT_HISTORY (keeping $CT_HISTORY_LIMIT)"
  echo "  Projects        $CT_PROJECTS"
  echo "  Inject context  $CT_INJECT_CONTEXT"
  echo "  Heartbeat       $CT_HEARTBEAT_AFTER s"
  echo "  Slow tool note  $CT_SLOW_TOOL_AFTER s"
  echo "  Resume note     $CT_RESUME_NOTE"
  echo "  Command memory  $CT_COMMAND_MEMORY"
  echo "  Raise limit     $CT_RAISE_LIMIT"
  echo "  Check note      $CT_CHECK_NOTE"
  echo "  Wait timing     $CT_WAIT_TIMING"
  echo "  Approval note   $CT_APPROVAL_NOTE"
  echo "  Long wait after $CT_LONG_WAIT_AFTER s"
  echo "  Live layer      $CT_LIVE"
  echo
  echo -n "  Preview         "; preview
}

# --- wizard -----------------------------------------------------------------

# Terminal columns a string occupies, as opposed to its byte length.
#
# printf's own %-Ns field width pads by bytes, not columns, so a string
# carrying a multi-byte character (such as the template previews' `·` and `→`)
# comes out one or more columns short: the byte count includes each
# continuation byte, but a continuation byte draws nothing of its own. This is
# locale-independent by construction -- LC_ALL=C forces tr to work on raw
# bytes -- rather than relying on ${#s} or printf's width, either of which a
# non-UTF-8 locale can make byte-based again.
_ct_display_width() {
  local s="$1" bytes cont
  bytes="$(printf '%s' "$s" | wc -c | tr -d ' ')"
  cont="$(printf '%s' "$s" | LC_ALL=C tr -d -c '\200-\277' | wc -c | tr -d ' ')"
  printf '%d' "$((bytes - cont))"
}

detect_tz() {
  if [ -n "${TZ:-}" ]; then printf '%s' "$TZ"; return; fi
  if [ -r /etc/timezone ]; then tr -d '[:space:]' < /etc/timezone; return; fi
  if [ -L /etc/localtime ]; then
    # Try -f first, fall back to a plain read. -f resolves a chain of symlinks
    # and any relative component to a canonical path; a plain readlink returns
    # only the immediate target. On Linux, /etc/localtime is sometimes a chain,
    # and dropping -f outright would silently stop detecting the zone there.
    # BSD readlink before macOS 12.3 has no -f at all, so it needs the plain
    # read. Trying both is two lines and strictly better than either alone:
    # each failure degrades to an empty result, which is the same "could not
    # detect" the wizard already handles.
    local target
    target="$(readlink -f /etc/localtime 2>/dev/null)" || target=""
    [ -n "$target" ] || target="$(readlink /etc/localtime 2>/dev/null)" || target=""
    case "$target" in "$ZONEINFO"/*) printf '%s' "${target#"$ZONEINFO"/}"; return ;; esac
  fi
  printf ''
}

# Ask one question, into _CT_ANSWER.
#
# Assigns rather than printing because every caller used to write
# answer="$(ask ...)", which runs this in a subshell -- and CT_ASK_EOF, set
# here when input runs out, never reached the caller. Every re-ask loop's
# escape hatch was therefore dead code, and the wizard spun forever whenever
# the default it kept offering was itself invalid.
#
# Assigns rather than prints, the shape ct_render_marker uses too:
# a subshell loses what the caller needs.
ask() {
  local prompt="$1" default="$2" answer
  if [ -t 0 ]; then
    # Interactive: read the terminal directly, so the wizard still works when
    # something has redirected this script's stdin.
    if ! read -r -p "$prompt [$default]: " answer </dev/tty; then
      answer=""
      CT_ASK_EOF=1
    fi
  else
    # No terminal, so answers are being piped in. Reading stdin here is what
    # makes the wizard testable without a pseudo-terminal.
    printf '%s [%s]: ' "$prompt" "$default" >&2
    if ! read -r answer; then
      answer=""
      # Input is exhausted. Without this the re-ask loops below would spin
      # forever on a value that never becomes valid.
      CT_ASK_EOF=1
    fi
  fi
  _CT_ANSWER="${answer:-$default}"
  return 0
}

# A curated walkthrough, not a complete one. It asks about the settings that
# change what a session actually shows -- ENABLED, TZ, the clock format,
# ELAPSED and its threshold, IDLE_AFTER, SUMMARY, TOOL_TIMING, the
# marker template, HISTORY and PROJECTS -- plus the one model-facing setting,
# INJECT_CONTEXT and its format. Finer controls such as
# DATE_ROLLOVER, SUBAGENTS, HISTORY_LIMIT, HEARTBEAT_AFTER,
# SLOW_TOOL_AFTER and RESUME_NOTE are reachable only through their own flags;
# a curated set of ready-made marker templates is offered separately, through
# the /timestamps:configure slash command's looks picker.
wizard() {
  ct_load_config

  echo "Timestamps setup"
  echo "Press Enter to keep the value in brackets."
  echo

  local answer
  local tpl
  local CT_ASK_EOF=""

  # Enabled
  echo "Master switch for the whole plugin. Off silences every hook without"
  echo "uninstalling it, and the rest of your settings stay put for next time."
  ask "Enable timestamps? (on/off)" "$CT_ENABLED"; answer="$_CT_ANSWER"
  case "$answer" in on|off) CT_ENABLED="$answer" ;; esac
  echo

  # Timezone
  # The detected zone is a guess from the environment, not a validated setting,
  # so it can name something this machine cannot resolve. Offering it as the
  # default then means the wizard suggests an answer it will refuse, which on
  # exhausted stdin is a loop with no exit.
  local detected current
  detected="$(detect_tz)"
  if [ -n "$detected" ] && ! valid_tz "$detected" 2>/dev/null; then
    detected=""
  fi
  current="${CT_TZ:-${detected:-local}}"
  echo "Timezone. Type an IANA name (Europe/Amsterdam), or 'local' for this"
  echo "machine's own time. Type 'list' to search the installed zones."
  while :; do
    ask "  Timezone" "$current"; answer="$_CT_ANSWER"
    if [ "$answer" = "list" ]; then
      local term
      ask "  Search for" "Europe"; term="$_CT_ANSWER"
      if [ -d "$ZONEINFO" ]; then
        # `|| true` at the very end of this pipeline: a broad enough search
        # term can match enough files that `head -25` closes the pipe once it
        # has its 25 lines, and `sort` -- which may still have more to write
        # -- gets SIGPIPE for it, even though every line `head` needed had
        # already been delivered. That makes the pipeline's exit status
        # nonzero for reasons that have nothing to do with the output being
        # wrong. This script runs under its own errexit/pipefail (see the top
        # of the file), so without `|| true`, a search that matched enough
        # zones would abort the wizard right here, mid-question. A reviewer
        # could not reproduce this on this machine's own zoneinfo size, but
        # the hazard is structural rather than size-dependent. Same defect,
        # same fix, as ct_tool_digest in lib/config.sh, the aggregation in
        # session-end.sh, and the slowest-tools pass in stats() below.
        find "$ZONEINFO" -type f -path "*$term*" 2>/dev/null \
          | sed "s|^$ZONEINFO/||" | grep -v '^posix/\|^right/\|\.' | sort | head -25 \
          || true
      else
        echo "  No zoneinfo database on this machine; type the name directly."
      fi
      [ -n "${CT_ASK_EOF:-}" ] && break
      continue
    fi
    if valid_tz "$answer"; then
      [ "$answer" = "local" ] && CT_TZ="" || CT_TZ="$answer"
      break
    fi
    # Input is exhausted, so re-asking would spin forever on a value that can
    # never become valid. Every other question here breaks the same way.
    [ -n "${CT_ASK_EOF:-}" ] && break
  done
  echo

  # Display format
  echo "Clock format for the marker on screen."
  local fmt
  while :; do
    echo "  24h = $(ct_now 24h)   short = $(ct_now short)   12h = $(ct_now 12h)   iso = $(ct_now iso)"
    ask "  Display format" "$CT_DISPLAY_FORMAT"; fmt="$_CT_ANSWER"
    case "$fmt" in
      24h|short|12h|iso|*%*) CT_DISPLAY_FORMAT="$fmt"; break ;;
      *) echo "  Pick 24h, short, 12h, iso, or a strftime string containing %." ;;
    esac
    # Safe today because ct_validate_config guarantees the offered default
    # always matches this case, but the other re-ask loops carry this guard
    # too and there is no reason for this one to depend on a property that
    # lives in a different file.
    [ -n "${CT_ASK_EOF:-}" ] && break
  done
  echo

  # Elapsed
  ask "Show how long each turn took? (on/off)" "$CT_ELAPSED"; answer="$_CT_ANSWER"
  case "$answer" in on|off) CT_ELAPSED="$answer" ;; esac
  echo

  # Duration extras, only worth asking about when durations are shown at all.
  if [ "$CT_ELAPSED" = "on" ]; then
    while :; do
      ask "  Name the slowest tool after how many seconds? (0 = never)" "$CT_SLOW_AFTER"; answer="$_CT_ANSWER"
      if valid_seconds SLOW_AFTER "$answer"; then CT_SLOW_AFTER="$answer"; break; fi
      [ -n "${CT_ASK_EOF:-}" ] && break
    done
  fi
  while :; do
    ask "Mark a gap between messages after how many seconds? (0 = never)" "$CT_IDLE_AFTER"; answer="$_CT_ANSWER"
    if valid_seconds IDLE_AFTER "$answer"; then CT_IDLE_AFTER="$answer"; break; fi
    [ -n "${CT_ASK_EOF:-}" ] && break
  done
  ask "Report session totals when the session ends? (on/off)" "$CT_SUMMARY"; answer="$_CT_ANSWER"
  case "$answer" in on|off) CT_SUMMARY="$answer" ;; esac
  # Unconditional: tool timing used to only change what the summary above
  # printed, which is why this was nested under it. It now also fills field 8
  # of the session history and feeds the --stats slowest-tools table, neither
  # of which depends on the summary being on, so nesting it here would cut
  # someone who answered "off" above away from the whole tool-breakdown
  # feature through the guided path.
  echo "Tool timing names the slowest tools in that summary and in --stats,"
  echo "and records what each tool call cost into the session history. Like"
  echo "the turn-length and slow-tool notes Claude gets by default, it costs a"
  echo "few milliseconds per tool call rather than per message. With it off"
  echo "and HEARTBEAT_AFTER=0 and SLOW_TOOL_AFTER=0, that per-call cost goes away."
  ask "Record what each tool call cost? (on/off)" "$CT_TOOL_TIMING"; answer="$_CT_ANSWER"
  case "$answer" in on|off) CT_TOOL_TIMING="$answer" ;; esac
  echo

  # The one part of the wizard that is not about what appears on screen. It
  # defaults to on, so a user who never reads the README has a file
  # accumulating in their home directory that nothing in the guided setup
  # mentions. Saying where it goes matters more than the question itself.
  echo "Finished sessions can be recorded, so the totals survive the session"
  echo "and --stats can add them up. Timings only, in"
  echo "  $(ct_tilde "$(ct_history_path)")"
  ask "Record finished sessions? (on/off)" "$CT_HISTORY"; answer="$_CT_ANSWER"
  case "$answer" in on|off) CT_HISTORY="$answer" ;; esac
  # Nested, because PROJECTS only ever changes what a recorded row contains.
  # Asked with HISTORY off, it would be a question whose answer does nothing.
  if [ "$CT_HISTORY" = "on" ]; then
    echo "  The record can name the project each session belonged to, which lets"
    echo "  --stats break the totals down per project. The directory's name only,"
    echo "  never the path above it."
    ask "  Name the project in each record? (on/off)" "$CT_PROJECTS"; answer="$_CT_ANSWER"
    case "$answer" in on|off) CT_PROJECTS="$answer" ;; esac
  fi
  echo

  # The marker's layout. Shown as three real renderings rather than described,
  # because a template is much easier to recognise than to read.
  echo "The marker's layout is a template. %time %elapsed %tool %date are the"
  echo "parts, and a {...} group holds at least one of them and disappears when"
  echo "every part inside it is empty."
  echo
  local tpl_width tpl_pad
  for tpl in '[{%date }%time{ %elapsed}{ · %tool}]' '%time' '%time{ → %elapsed}'; do
    ct_render_marker "$tpl" "$(ct_now "$CT_DISPLAY_FORMAT")" "+2m14s" "Bash 1m58s" ""
    # %-38s pads by bytes, not by the columns a multi-byte character such as
    # `·` or `→` actually draws, so two of these three templates would land
    # their preview one or two columns early. Padded by hand instead.
    tpl_width="$(_ct_display_width "$tpl")"
    tpl_pad=$(( 38 - tpl_width ))
    [ "$tpl_pad" -lt 0 ] && tpl_pad=0
    printf '  %s%*s %s\n' "$tpl" "$tpl_pad" "" "$CT_MARKER"
  done
  while :; do
    ask "  Marker" "$CT_MARKER_TEMPLATE"; answer="$_CT_ANSWER"
    if valid_marker "$answer"; then CT_MARKER_TEMPLATE="$answer"; break; fi
    # Input is exhausted, so re-asking would spin forever on a value that can
    # never become valid. Every other question here breaks the same way.
    [ -n "${CT_ASK_EOF:-}" ] && break
  done
  echo

  # Model-facing context
  echo "Claude can also be told the local time each prompt was sent, so it can"
  echo "reason about when things happened. This costs a few tokens per message."
  ask "  Tell Claude the time? (true/false)" "$CT_INJECT_CONTEXT"; answer="$_CT_ANSWER"
  case "$answer" in true|false) CT_INJECT_CONTEXT="$answer" ;; esac
  if [ "$CT_INJECT_CONTEXT" = "true" ]; then
    while :; do
      ask "  Format Claude sees" "$CT_CONTEXT_FORMAT"; fmt="$_CT_ANSWER"
      case "$fmt" in
        24h|short|12h|iso|*%*) CT_CONTEXT_FORMAT="$fmt"; break ;;
        *) echo "  Pick 24h, short, 12h, iso, or a strftime string containing %." ;;
      esac
      [ -n "${CT_ASK_EOF:-}" ] && break
    done
  fi
  echo

  echo -n "Result: "; preview
  echo
  ask "Write this configuration? (y/n)" "y"; answer="$_CT_ANSWER"
  case "$answer" in
    y|Y|yes) write_config; echo "This takes effect on your next message. No restart needed." ;;
    *) echo "Nothing written." ;;
  esac
}

# --- entry point ------------------------------------------------------------

# Look a row up in the table, into _CT_F_*. Returns 1 when there is no row.
_ct_flag_row() {
  local want="$1" flag key var validator sentinel empty
  while read -r flag key var validator sentinel empty; do
    [ -n "$flag" ] || continue
    [ "$flag" = "$want" ] || continue
    _CT_F_FLAG="$flag"; _CT_F_KEY="$key"; _CT_F_VAR="$var"
    _CT_F_VALIDATOR="$validator"; _CT_F_SENTINEL="$sentinel"; _CT_F_EMPTY="$empty"
    return 0
  done <<TABLE
$CT_FLAG_TABLE
TABLE
  return 1
}

# The same lookup by config key rather than by flag name. Two callers need it:
# main, to recover a row after parsing, and write_project_config, to walk the
# settings in table order.
_ct_flag_row_for_key() {
  local want="$1" flag key var validator sentinel empty
  while read -r flag key var validator sentinel empty; do
    [ -n "$flag" ] || continue
    [ "$key" = "$want" ] || continue
    _CT_F_FLAG="$flag"; _CT_F_KEY="$key"; _CT_F_VAR="$var"
    _CT_F_VALIDATOR="$validator"; _CT_F_SENTINEL="$sentinel"; _CT_F_EMPTY="$empty"
    return 0
  done <<TABLE
$CT_FLAG_TABLE
TABLE
  return 1
}

# Parses argv into one action -- show, doctor, stats, wizard, or a write --
# then dispatches to exactly one of them.
#
# Configuration is not loaded yet while parsing runs, so nothing in the loop
# below may depend on it; --config=* is the one exception, since it only
# decides where a later ct_load_config will look. --since=Nd used to violate
# this by resolving its relative cutoff immediately, against whatever CT_TZ
# happened to be in scope at parse time rather than the one the config file
# names; it now stores the raw day count and defers resolution to stats(),
# which runs after configuration has loaded.
main() {
  local interactive=1 action="write" project_scope=0 retired=0
  local arg flag value i days
  # Parallel arrays with a counter of their own. bash 3.2 is what macOS ships:
  # it has no associative arrays, and under `set -u` it treats an empty array
  # as unset, so neither ${#arr[@]} nor a bare "${arr[@]}" is safe to lean on
  # there. A plain integer and the ${arr[@]+...} guard are.
  #
  # A key present in named_keys was named on this run, which is the whole of
  # what "named" used to need four separate *_named locals to express.
  local named_keys=() named_values=() named_count=0
  # Set when a stats-only flag was named, so the write-vs-report conflict
  # below can be detected without re-deriving it from `action` -- which
  # --since=* and --project=* both also set unconditionally, and set the
  # same way whether or not a setting flag came with them.
  local saw_stats_bare=0 saw_since_flag=0 since_flag_value="" saw_session=0
  local saw_project_filter=0 saw_turns=0 saw_commands=0 saw_pane=0 only=0

  while [ $# -gt 0 ]; do
    arg="$1"
    case "$arg" in
      --config=*)  CLAUDE_TIMESTAMP_CONFIG="${arg#*=}"; export CLAUDE_TIMESTAMP_CONFIG ;;
      --project)   project_scope=1; interactive=0 ;;
      --show)      action="show";   interactive=0 ;;
      --doctor)    action="doctor"; interactive=0 ;;
      --stats)     action="stats";  interactive=0; saw_stats_bare=1 ;;
      --pane)      interactive=0; saw_pane=1 ;;
      --only)      interactive=0; only=1 ;;
      --session)   action="session"; interactive=0; saw_session=1 ;;
      --turns)     action="turns"; interactive=0; saw_turns=1 ;;
      --commands)  action="commands"; interactive=0; saw_commands=1 ;;
      --json)      CT_JSON=1 ;;
      --since=*)
        action="stats"; interactive=0
        value="${arg#*=}"
        saw_since_flag=1; since_flag_value="$value"
        case "$value" in
          *d)
            # [0-9]*d as a glob is "one digit, then anything, then a literal
            # d" -- the middle * matches any character, not just digits --
            # so "7dd" and "7x1d" both matched it too. ${value%d} then
            # stripped only the trailing d and handed ct_date_days_ago a
            # string it could not parse, which failed there and blamed the
            # platform ("This system's date cannot compute a cutoff")
            # instead of naming the flag the way the *) branch below does.
            # Validated here instead, against digits alone.
            days="${value%d}"
            case "$days" in
              ''|*[!0-9]*)
                echo "--since takes a number of days such as 7d, or a date such as 2026-09-01." >&2
                exit 2 ;;
            esac
            # Bounded to 6 digits. The plugin has not existed for anywhere
            # near the 2700-odd years that many days is, and it keeps
            # `days * 86400` in ct_date_days_ago far inside the shell's
            # 64-bit range, rather than accepted here and left to overflow,
            # or worse silently wrap, deep inside that arithmetic.
            if [ "${#days}" -gt 6 ]; then
              echo "--since takes a number of days such as 7d, or a date such as 2026-09-01." >&2
              exit 2
            fi
            # Stored, not resolved: CT_TZ is not loaded yet at parse time.
            # stats() resolves this into CT_STATS_SINCE right after it calls
            # ct_load_config.
            CT_STATS_SINCE_DAYS="$days" ;;
          [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9])
            CT_STATS_SINCE="$value" ;;
          *)
            echo "--since takes a number of days such as 7d, or a date such as 2026-09-01." >&2
            exit 2 ;;
        esac ;;
      --project=*)
        action="stats"; interactive=0
        saw_project_filter=1
        value="${arg#*=}"
        if [ -z "$value" ]; then
          echo "--project takes a name to filter by, such as my-app; it cannot be empty." >&2
          exit 2
        fi
        CT_STATS_PROJECT="$value" ;;
      -h|--help)   usage; exit 0 ;;
      --*=*)
        flag="${arg#--}"; flag="${flag%%=*}"
        value="${arg#*=}"
        # Settings 1.0.0 had and this version does not. Said rather than
        # refused, so a script that still names one keeps working.
        case "$flag" in
          color|time-color|elapsed-color|tool-color|slow-color)
            echo "--$flag no longer exists and was ignored: Claude Code shows colour codes as text, so the marker is plain." >&2
            interactive=0; retired=1; shift; continue ;;
        esac
        if ! _ct_flag_row "$flag"; then
          echo "Unknown argument: $arg" >&2; echo >&2; usage >&2; exit 2
        fi
        interactive=0
        # An empty value means two different things depending on the flag,
        # and the table says which. Resolved here so everything downstream --
        # the validator, the writers, "was it named at all" -- sees one shape.
        [ -z "$value" ] && [ "$_CT_F_EMPTY" = "ignore" ] && { shift; continue; }
        # The sentinel word is how a flag spells its empty value out loud:
        # --tz=local means "write nothing here".
        [ "$_CT_F_SENTINEL" != "-" ] && [ "$value" = "$_CT_F_SENTINEL" ] && value=""

        # Validated as it is parsed, before anything is written, so a run that
        # names four settings and gets the third wrong changes none of them.
        # It also means no value reaching the arrays below has ever skipped its
        # validator, which is the property this table exists to guarantee.
        if ! "$_CT_F_VALIDATOR" "$value"; then
          _ct_say_invalid "$_CT_F_VALIDATOR" "--$flag" "$value"
          exit 2
        fi
        # TZ carries one check no other key needs and no validator can express:
        # whether this machine can resolve the zone at all. A platform without
        # a timezone database does not fail on an unknown name, it silently
        # renders UTC, so pinning a zone there would write a config that lies.
        if [ "$_CT_F_KEY" = "TZ" ] && [ -n "$value" ]; then
          valid_tz "$value" || exit 2
        fi

        named_keys[named_count]="$_CT_F_KEY"
        named_values[named_count]="$value"
        named_count=$(( named_count + 1 ))
        ;;
      *) echo "Unknown argument: $arg" >&2; echo >&2; usage >&2; exit 2 ;;
    esac
    shift
  done

  # Three flags share a name and nothing else: bare --project selects
  # project scope for a setting being WRITTEN; --project=NAME is a --stats
  # filter; --projects=on|off is the setting that turns recording project
  # names on or off. Left unchecked, --project=NAME combined with a setting
  # to write silently picked the --stats action over the write, discarding
  # the write with no error -- and no project is plausibly named "on" or
  # "off", so that value is almost always a typo for --projects=.
  # --project=NAME sets the stats action as it is parsed; with --commands it
  # filters the command report instead, and --since has nothing to filter.
  if [ "$saw_commands" = "1" ]; then
    action="commands"
    if [ "$saw_stats_bare" = "1" ] || [ "$saw_session" = "1" ] || [ "$saw_turns" = "1" ]; then
      echo "Pick one report: --commands, --stats, --session or --turns." >&2
      exit 2
    fi
    if [ "$CT_STATS_PROJECT" = "all" ]; then
      CT_COMMANDS_ALL=1
      CT_STATS_PROJECT=""
    fi
    if [ "$saw_since_flag" = "1" ]; then
      echo "--since filters --stats; --commands keeps the last 20 runs of each command." >&2
      exit 2
    fi
  fi

  if [ "$saw_project_filter" = "1" ]; then
    case "$CT_STATS_PROJECT" in
      on|off)
        echo "--project=$CT_STATS_PROJECT looks like a typo for --projects=$CT_STATS_PROJECT." >&2
        echo "--project=NAME filters a report by name; --projects=on|off is the setting" >&2
        echo "that turns recording project names on or off. No project is named '$CT_STATS_PROJECT'." >&2
        exit 2
        ;;
    esac
  fi

  # --stats and --since=* have the same write-vs-report conflict as
  # --project=NAME above: each sets action="stats" unconditionally, so a
  # setting flag named on the same run used to be silently discarded rather
  # than refused. Checked here, after the flags are all parsed, against
  # anything that writes a setting -- a --key=value flag (named_count), or
  # bare --project selecting write scope.
  if [ "$project_scope" = "1" ] || [ "$named_count" -gt 0 ]; then
    if [ "$saw_session" = "1" ]; then
      echo "--session reports on the running session; it does not write a setting." >&2
      echo "Drop --session to write settings, or drop the setting flags to see the report." >&2
      exit 2
    fi
    if [ "$saw_commands" = "1" ]; then
      echo "--commands reports what is recorded; it does not write a setting." >&2
      echo "Drop --commands to write settings, or drop the setting flags to see the report." >&2
      exit 2
    fi
    if [ "$saw_turns" = "1" ]; then
      echo "--turns reports on the running session; it does not write a setting." >&2
      echo "Drop --turns to write settings, or drop the setting flags to see the report." >&2
      exit 2
    fi
    if [ "$saw_stats_bare" = "1" ]; then
      echo "--stats reports on recorded sessions; it does not write a setting." >&2
      echo "Drop --stats to write settings, or drop the setting flags to see the report." >&2
      exit 2
    fi
    if [ "$saw_since_flag" = "1" ]; then
      echo "--since=$since_flag_value filters --stats; it does not write a setting." >&2
      echo "Drop --since to write settings, or drop the setting flags to see the report." >&2
      exit 2
    fi
    if [ "$saw_project_filter" = "1" ]; then
      echo "--project=$CT_STATS_PROJECT filters --stats; it does not write a setting." >&2
      echo "Use bare --project to write a setting for the current project, or" >&2
      echo "--projects=on|off to change whether project names are recorded." >&2
      exit 2
    fi
  fi

  if [ "$CT_JSON" = "1" ]; then
    case "$action" in
      session|turns|commands) ;;
      *) echo "--json goes with --session, --turns or --commands." >&2; exit 2 ;;
    esac
  fi

  # --only is a way of writing, so it goes with settings and nothing else.
  # Checked before the reports are dispatched: one of them would otherwise
  # run and exit with --only silently dropped.
  if [ "$only" = "1" ] && { [ "$action" != "write" ] || [ "$project_scope" = "1" ] || [ "$saw_pane" = "1" ]; }; then
    echo "--only changes settings in your own config; give it with --KEY=VALUE and nothing else." >&2
    echo "--project already writes only what is named." >&2
    exit 2
  fi
  # The pane's report stands alone: it already holds what the others say.
  if [ "$saw_pane" = "1" ]; then
    # "write" is the action when no report was named; anything else is one.
    if [ "$action" != "write" ] || [ "$project_scope" = "1" ] || [ "${named_count:-0}" -gt 0 ]; then
      echo "--pane is a report of its own; give it without another report or a setting." >&2
      exit 2
    fi
    pane_report; exit $?
  fi
  if [ "$action" = "show" ]; then show_config; exit 0; fi
  if [ "$action" = "doctor" ]; then doctor; exit $?; fi
  if [ "$action" = "stats" ]; then stats; exit $?; fi
  if [ "$action" = "session" ]; then session_report; exit $?; fi
  if [ "$action" = "turns" ]; then turns_report; exit $?; fi
  if [ "$action" = "commands" ]; then commands_report; exit $?; fi
  if [ "$interactive" = "1" ]; then wizard; exit 0; fi
  # Only settings that no longer exist were named, and each has been answered.
  if [ "$retired" = "1" ] && [ "$named_count" -eq 0 ]; then exit 0; fi

  if [ "$only" = "1" ]; then
    if [ "$named_count" -eq 0 ]; then
      echo "--only needs at least one setting to change, such as --only --tool-timing=on." >&2
      exit 2
    fi
  fi

  # Non-interactive: start from what is already configured so each flag is a
  # targeted change rather than a full overwrite.
  ct_load_config

  # Apply after loading, or ct_load_config would overwrite what was named.
  local pairs=() pair_count=0
  i=0
  while [ "$i" -lt "$named_count" ]; do
    _ct_flag_row_for_key "${named_keys[$i]}" || exit 2
    printf -v "$_CT_F_VAR" '%s' "${named_values[$i]}"
    pairs[pair_count]="${named_keys[$i]}=${named_values[$i]}"
    pair_count=$(( pair_count + 1 ))
    i=$(( i + 1 ))
  done

  if [ "$project_scope" = "1" ]; then
    # write_project_config's return already exits the script under set -e with
    # the same code -- this changes no behaviour today. It is here so the
    # intent is explicit at the call site: if a later edit ever wraps this
    # call in a condition (an if, a &&, a while), errexit stops applying to it
    # silently, and the refusal's exit code would be lost without this.
    #
    # The ${pairs[@]+...} guard is what makes a run that named nothing safe on
    # bash 3.2, where an empty array under `set -u` aborts the plain form.
    write_project_config "${pairs[@]+"${pairs[@]}"}" || exit $?
  elif [ "$only" = "1" ]; then
    write_named_only "${pairs[@]}" || exit $?
  else
    write_config
  fi
  echo -n "Preview: "; preview
  echo "Takes effect on the next message."
}

main "$@"

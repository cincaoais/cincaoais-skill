#!/usr/bin/env bash
set -uo pipefail
ORCA="${ORCA_CLI_COMMAND:-orca}"
USAGE="usage: night-shift.sh schedule <run-folder> [orca create flags] | start <run-folder> [--takeover] | log <run-folder> <step> <result> [evidence] | finish <run-folder>"
die() { echo "night-shift: $1" >&2; exit 1; }

CMD="${1:-}"
case "$CMD" in schedule|start|log|finish) ;; *) die "$USAGE" ;; esac
[ -s "${2:-}/RUN.md" ] || die "no RUN.md in '${2:-}'. $USAGE"
RUN="$(cd "$2" && pwd)"; shift 2
command -v jq >/dev/null || die "jq is required"
LOG="$RUN/log.tsv" CLAIM="$RUN/.claim"
NOW="${NIGHT_SHIFT_NOW:-$(date +%s)}"
SESSION="${CLAUDE_CODE_SESSION_ID:-${ORCA_TERMINAL_HANDLE:-}}"

field() { sed -n "s/^$1=//p" "$RUN/RUN.md" | head -n 1 | tr -d '\r' | sed 's/[[:space:]]*$//'; }
at() { date -d "@$1" "+%a %d %b %Y %H:%M"; }
span() { local m=$((($1 + 30) / 60)); if [ "$m" -lt 120 ]; then echo "$m min"; else echo "$((m / 60)) h"; fi; }
note() { printf '%s\t%s\t%s\t%s\n' "$(date -d "@$NOW" +%FT%T%:z)" "$@" | tr '\r' ' ' >> "$LOG"; }
since_last() {
  local t; t=$(grep -v $'\tstart\tSTOP ' "$LOG" 2>/dev/null | tail -n 1 | cut -f1)
  if [ -n "$t" ] && t=$(date -d "$t" +%s 2>/dev/null); then t=$((NOW - t)); echo "${t#-}"; else echo 0; fi
}
# Seconds since the run was claimed or logged a step, whichever is later.
idle() {
  local c l; c=$(cat "$CLAIM/time" 2>/dev/null); c=$((NOW - ${c:-0})); c=${c#-}; l=$c
  [ ! -s "$LOG" ] || l=$(since_last)
  echo $((c < l ? c : l))
}
claim() { printf '%s\n' "$SESSION" > "$1/session"; echo "$NOW" > "$1/time"; }
warn_gap() {
  local gap; gap=$(since_last)
  [ "$gap" -lt 3600 ] || echo "GAP $(span "$gap") since the last log row. Plan again from the time now before you continue: any cutoff, price, branch state or quota noted earlier may be out of date."
}

# Check the shape first: "date" also accepts single letters and empty text.
epoch() { [[ "$1" =~ ^20[0-9]{2}-[0-9]{2}-[0-9]{2}\ [0-9]{2}:[0-9]{2}$ ]] && date -d "$1" +%s 2>/dev/null; }
grep -qE '^(LATEST_)?START=' "$RUN/RUN.md" || die "RUN.md has no START line, so it was not written for this skill; follow its own first steps instead"
S=$(epoch "$(field START)") || die "RUN.md needs a line START=YYYY-MM-DD HH:MM, this PC's time"
L=$(epoch "$(field LATEST_START)") || die "RUN.md needs a line LATEST_START=YYYY-MM-DD HH:MM"
[ "$L" -ge "$S" ] || die "LATEST_START is before START"
NAME="$(basename "$RUN") $(date -d "@$S" "+%Y-%m-%d %H:%M")"
PROMPT="Use the cincaoais:night-shift skill to run $(cygpath -m "$RUN" 2>/dev/null || echo "$RUN"). Nobody is watching: do not wait for answers."

automations() { "$ORCA" automations list --json 2>/dev/null | jq -c '(.result.automations // .result)[]' 2>/dev/null; }
# This run's automations, found by the folder in the prompt: names repeat across projects and change with START.
own() { automations | jq -c --arg p "${PROMPT#*skill to }" 'select(.prompt // "" | contains($p))'; }
usage_line() {
  local u; u=$("$ORCA" terminal read --terminal "${ORCA_TERMINAL_HANDLE:-none}" 2>/dev/null | grep -aoE '5h [0-9]+%[^·]*· 7d [0-9]+%( \([^)]*\))?' | tail -n 1)
  [ -z "$u" ] || echo "Claude usage: $u"
}
disarm() {
  local id found=0
  while IFS= read -r id; do
    [ -n "$id" ] || continue
    found=1
    "$ORCA" automations runs --id "$id" --json > "$RUN/automation-runs.json" 2>/dev/null
    if "$ORCA" automations remove "$id" --json >/dev/null 2>&1; then note automation "removed $id" "$NAME"
    else note automation "could not remove $id" "$NAME"; echo "WARNING: could not remove this run's automation ($id). Remove it with 'orca automations remove $id', or it starts again."; fi
  done < <(own | jq -r .id | tr -d '\r')
  [ "$found" = 1 ] || echo "No automation for this run (started by hand, or already removed)."
}
stop() { note start "STOP $1" ""; echo "STOP $1"; exit 3; }

schedule() {
  local blanks old o id next sleep_s
  [ ! -e "$RUN/done" ] || die "this run already finished; use a new folder"
  [ ! -e "$CLAIM" ] || die "this run already started; continue it with 'start', or use a new folder"
  # A blank looks like <the date>. A redirect such as "<in.txt >out.txt" and a type such as List<int> do not count.
  blanks=$(grep -nE '(^|[^A-Za-z0-9_<])<[A-Za-z]([^<>]*[^<> ])?>' "$RUN/RUN.md" | head -n 5)
  [ -z "$blanks" ] || die "RUN.md still has blanks to fill in:"$'\n'"$blanks"
  [ "$S" -gt "$NOW" ] || die "START ($(at "$S")) is not in the future; it is $(at "$NOW") now"
  o=$("$ORCA" automations list --json 2>&1) && jq -e '.ok != false' <<<"$o" >/dev/null 2>&1 || die "Orca did not answer: $(head -c 300 <<<"$o")"
  old=$(own | jq -r '"\(.name)  (orca automations remove \(.id))"')
  [ -z "$old" ] || die "this run is already scheduled. Remove the old one first:"$'\n'"$old"
  o=$("$ORCA" automations create --name "$NAME" --provider claude --trigger "$(date -d "@$S" '+%-M %-H %-d %-m *')" \
    --missed-run-grace-minutes "$(((L - S) / 60))" \
    --prompt "$PROMPT" \
    "$@" --json 2>&1) || die "Orca could not create the automation: $(head -c 400 <<<"$o")"
  read -r id next < <(own | jq -r '"\(.id) \(.nextRunAt / 1000 | floor)"' | tr -d '\r')
  [ -n "${id:-}" ] || die "Orca did not list the new automation '$NAME'; check 'orca automations list'"
  if [ "$next" != "$S" ]; then
    "$ORCA" automations remove "$id" --json >/dev/null 2>&1
    die "Orca planned $(at "$next") instead of $(at "$S"), so the automation was removed again"
  fi
  note schedule "created $id" "$NAME"
  echo "SCHEDULED '$NAME': $(at "$S") UTC$(date +%:z), in $(span $((S - NOW))). It may start until $(at "$L")."
  echo "To move or cancel it, first run: orca automations remove $id"
  automations | jq -r --arg n "$NAME" --argjson s "$S" 'select(.name != $n and .enabled and .nextRunAt != null) | (.nextRunAt / 1000 - $s) as $d | select($d > -10800 and $d < 10800) | "WARNING: \"\(.name)\" runs within 3 h of this one and may use the same quota."'
  usage_line
  sleep_s=$(powercfg //q SCHEME_CURRENT SUB_SLEEP STANDBYIDLE 2>/dev/null | tr -d '\r' | sed -n 's/.*Current AC Power Setting Index: //p')
  [ $((${sleep_s:-0})) = 0 ] || echo "WARNING: this PC sleeps after $((sleep_s / 60)) min on mains power. A sleeping PC does not start the run."
  if reg query 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired' >/dev/null 2>&1; then
    echo "WARNING: Windows Update is waiting to restart this PC. Restart it before the run."
  fi
}

start() {
  echo "Now $(at "$NOW") UTC$(date +%:z). Planned $(at "$S"), latest start $(at "$L")."
  usage_line
  if [ -e "$RUN/done" ]; then disarm; stop "this run already finished; read REPORT.md"; fi
  if [ ! -e "$CLAIM" ] && [ "$NOW" -lt $((S - 600)) ]; then
    stop "too early by $(span $((S - NOW))); the automation stays. To run it now on purpose, set START in RUN.md to the time now"
  fi
  # Moving a filled folder into place is one step, so a claim never exists without its owner.
  local mine; mine=$(mktemp -d "$RUN/.claim-XXXXXX"); claim "$mine"
  if mv -T "$mine" "$CLAIM" 2>/dev/null; then
    note start CLAIMED "$SESSION"
    disarm
    if [ "$NOW" -gt "$L" ]; then
      rm -r "$CLAIM"
      stop "too late by $(span $((NOW - L))); change nothing, and say in REPORT.md when it started and that it needs a new START"
    fi
    note start START "$SESSION"
    echo START
    return
  fi
  rm -rf "$mine"
  local owner; owner=$(cat "$CLAIM/session" 2>/dev/null)
  if { [ -z "$SESSION" ] || [ "$owner" != "$SESSION" ]; } && [ "$(idle)" -lt 1800 ] && [ "${1:-}" != --takeover ]; then
    stop "another session was active $(span "$(idle)") ago; leave the run to it. If the user says that session has ended, run start again with --takeover"
  fi
  claim "$CLAIM"
  disarm
  warn_gap
  echo "Last steps:"; tail -n 8 "$LOG"
  note start RESUME "$SESSION"
  echo RESUME
}

finish() {
  local h parts missing=""
  [ -e "$CLAIM" ] || die "this run never started, so there is nothing to finish"
  # The parts that have text, either after their name or on the lines below it.
  parts=$(awk '{
    line = tolower($0); gsub(/^[^a-z0-9]+/, "", line)
    if (match(line, /^(not done|done|needs you|safe to close)/)) { part = substr(line, 1, RLENGTH); line = substr(line, RLENGTH + 1) }
    if (part != "" && line ~ /[a-z0-9]/) print part
  }' "$RUN/REPORT.md" 2>/dev/null)
  for h in "Done" "Not done" "Needs you" "Safe to close"; do
    grep -qix "$h" <<<"$parts" || missing+=" '$h'"
  done
  [ -z "$missing" ] || die "REPORT.md is missing these parts, or has nothing under them:$missing"
  disarm | grep WARNING
  note finish DONE REPORT.md
  touch "$RUN/done"
  echo "DONE $RUN/REPORT.md"
}

case "$CMD" in
  schedule) schedule "$@" ;;
  start) start "$@" ;;
  log) [ $# -ge 2 ] || die "$USAGE"; warn_gap; e="${3:-}"; note "${1//[$'\t\n']/ }" "${2//[$'\t\n']/ }" "${e//[$'\t\n']/ }" ;;
  finish) finish ;;
esac

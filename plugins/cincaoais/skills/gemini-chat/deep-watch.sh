#!/usr/bin/env bash
# Watch a running Gemini Deep Research chat and tell the coordinator through Orca when the report is
# saved, failed, or still not done at the time limit. Run it in its own Orca terminal so it outlives
# the worker that started the research.
#
# Usage: deep-watch.sh --chat <url> --prompt <file> --out <report.md> --to <recipient>
#                      [--run <run_id>] [--every <s>] [--max <s>] [--skill <gemini-chat dir>]
#   --to      orca message recipient: run:<id>, dispatch:<id> or a term_... handle
#   --every   seconds between checks (default 300)
#   --max     give up after this many seconds (default 5400)
#   --skill   folder holding ask-gemini.sh (default: this script's folder)
#
# Needs `ask-gemini.sh --collect <chat-url> <prompt-file> <out.md>`: open the chat, send nothing, and
#   exit 0 with the report saved, 9 while Deep Research is still running, or the usual codes
#   (2 page changed, 3 research failed, 4 empty, 5 error/refusal saved, 6/7 no usable browser).
# The state file <out>.watch records every check, so a restarted watcher does not notify twice.
# Exit codes: 0 notified "done", 1 usage or notify failure, 3 notified "failed" or "gave up".
set -uo pipefail

ORCA="${ORCA_CLI_COMMAND:-orca}"
BASH_EXE="${GEMINI_BASH:-bash}"
CHAT="" PROMPT="" OUT="" TO="" RUN="" EVERY=300 MAX=5400
SKILL="$(cd "$(dirname "$0")" && pwd)"

die() { echo "deep-watch: $2" >&2; exit "$1"; }
while [ $# -gt 0 ]; do
  case "$1" in
    --chat) CHAT="${2:-}"; shift 2 ;;
    --prompt) PROMPT="${2:-}"; shift 2 ;;
    --out) OUT="${2:-}"; shift 2 ;;
    --to) TO="${2:-}"; shift 2 ;;
    --run) RUN="${2:-}"; shift 2 ;;
    --every) EVERY="${2:-}"; shift 2 ;;
    --max) MAX="${2:-}"; shift 2 ;;
    --skill) SKILL="${2:-}"; shift 2 ;;
    *) die 1 "unknown argument: $1" ;;
  esac
done
case "$CHAT" in https://gemini.google.com/app/*) ;; *) die 1 "--chat must be a https://gemini.google.com/app/... URL" ;; esac
[ -s "$PROMPT" ] || die 1 "--prompt file missing or empty: $PROMPT"
[ -n "$OUT" ] && [ -n "$TO" ] || die 1 "--out and --to are required"
[[ "$EVERY" =~ ^[0-9]+$ && "$MAX" =~ ^[0-9]+$ && "$EVERY" -gt 0 ]] || die 1 "--every and --max must be whole seconds"
[ -f "$SKILL/ask-gemini.sh" ] || die 1 "ask-gemini.sh not found in $SKILL (pass --skill)"

STATE="$OUT.watch"
LOCK="$OUT.watch.lock"
mkdir -p "$(dirname "$OUT")" || die 1 "cannot create $(dirname "$OUT")"

# One watcher per report. A lock left by a dead watcher is taken over.
if ! mkdir "$LOCK" 2>/dev/null; then
  old=$(cat "$LOCK/pid" 2>/dev/null)
  if [ -n "$old" ] && kill -0 "$old" 2>/dev/null; then die 1 "another watcher (pid $old) is watching $OUT"; fi
  echo "deep-watch: taking over a stale lock" >&2
fi
echo $$ > "$LOCK/pid"
trap 'rm -rf "$LOCK"' EXIT

log() { echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) $*" | tee -a "$STATE"; }

# A watcher that already notified does nothing on restart.
if grep -q ' notified ' "$STATE" 2>/dev/null; then
  echo "deep-watch: already notified for $OUT (see $STATE)"; exit 0
fi

notify() {  # notify <status> <exit code> <detail>
  local body i
  body=$(printf 'Deep Research %s.\n\nReport: %s\nChat: %s\nWaited: %s min, %s checks\nDetail: %s\n' \
    "$1" "$OUT" "$CHAT" "$((ELAPSED / 60))" "$CHECKS" "$3")
  for i in 1 2 3; do
    if printf '%s' "$body" | "$ORCA" orchestration send --to "$TO" ${RUN:+--run "$RUN"} \
         --subject "deep research $1: $(basename "$OUT")" --body-file - --type status --priority high >/dev/null; then
      log "notified $1 (exit $2)"; exit "$2"
    fi
    sleep 10
  done
  log "notify failed for $1; message body follows"; printf '%s\n' "$body" | tee -a "$STATE" >&2
  exit 1
}

log "watching $CHAT every ${EVERY}s for up to ${MAX}s"
ELAPSED=0 CHECKS=0 BROWSER_FAILS=0
while :; do
  sleep "$EVERY"; ELAPSED=$((ELAPSED + EVERY)); CHECKS=$((CHECKS + 1))
  err=$("$BASH_EXE" "$SKILL/ask-gemini.sh" --collect "$CHAT" "$PROMPT" "$OUT" 2>&1 >/dev/null); rc=$?
  last=$(printf '%s' "$err" | tail -n 1)
  log "check $CHECKS: exit $rc ${last:+($last)}"
  case "$rc" in
    0) notify done 0 "report saved" ;;
    9) BROWSER_FAILS=0 ;;
    6|7) BROWSER_FAILS=$((BROWSER_FAILS + 1))
         [ "$BROWSER_FAILS" -ge 3 ] && notify failed 3 "no usable browser 3 checks in a row: $last" ;;
    5) notify "needs a look" 3 "Gemini error or refusal saved in the report: $last" ;;
    *) notify failed 3 "ask-gemini exit $rc: $last" ;;
  esac
  [ "$ELAPSED" -ge "$MAX" ] && notify "not finished" 3 "still researching after $((MAX / 60)) min; check the chat by hand"
done

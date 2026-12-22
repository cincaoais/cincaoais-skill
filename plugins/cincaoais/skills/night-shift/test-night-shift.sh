#!/usr/bin/env bash
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
PASS=0 FAIL=0
check() { if eval "$2"; then PASS=$((PASS + 1)); echo "ok   $1"; else FAIL=$((FAIL + 1)); echo "FAIL $1: $(head -c 300 "$T/out")"; fi; }

cat > "$T/fake-orca" <<'EOS'
#!/usr/bin/env bash
db="$FAKE/db.json"
[ -z "${ORCA_DOWN:-}" ] || { echo '{"ok": false, "error": {"code": "runtime_unavailable"}}'; exit 1; }
[ "$1" = automations ] || exit 1
case "$2" in
  list) jq '{ok: true, result: {automations: .}}' "$db" ;;
  runs) echo '{"ok": true, "result": {"runs": []}}' ;;
  remove) [ -z "${FAKE_STUCK:-}" ] || { echo '{"ok": false}'; exit 1; }
    jq --arg id "$3" 'map(select(.id != $id))' "$db" > "$db.new" && mv "$db.new" "$db"; echo '{"ok": true}' ;;
  create) shift 2; echo "$*" >> "$FAKE/created"
    while [ $# -gt 0 ]; do case "$1" in --name) name="$2" ;; --prompt) prompt="$2" ;; --trigger) read -r m h d mo _ <<<"$2" ;; esac; shift; done
    next=$(($(date -d "2030-$mo-$d $h:$m" +%s) + ${FAKE_SHIFT:-0}))
    jq --arg n "$name" --arg p "$prompt" --argjson t "${next}000" '. + [{id: "new-1", name: $n, prompt: $p, enabled: true, nextRunAt: $t}]' "$db" > "$db.new" && mv "$db.new" "$db"
    echo '{"ok": true}' ;;
esac
EOS
chmod +x "$T/fake-orca"
export FAKE="$T" ORCA_CLI_COMMAND="$T/fake-orca"
R="$T/runs/data-rebuild"
clock() { NIGHT_SHIFT_NOW=$(date -d "$1" +%s); export NIGHT_SHIFT_NOW; }
fresh() {
  rm -rf "$R" "$T/created"; mkdir -p "$R"
  printf '# Rebuild\n\nSTART=2030-03-05 02:00\r\nLATEST_START=2030-03-05 03:30\n\n## Goal\nRebuilt.\n' > "$R/RUN.md"
  jq -n --argjson near "$(date -d '2030-03-05 04:00' +%s)000" --argjson far "$(date -d '2030-03-07 04:00' +%s)000" \
    '[{id: "twin", name: "data-rebuild 2030-03-05 02:00", prompt: "Use the cincaoais:night-shift skill to run D:/other/data-rebuild. Nobody is watching: do not wait for answers.", enabled: false, nextRunAt: $far},
      {id: "near", name: "Other run", enabled: true, nextRunAt: $near}, {id: "far", name: "Far run", enabled: true, nextRunAt: $far}]' > "$T/db.json"
  clock "2030-03-04 20:00"
}
ns() { local c="$1"; shift; CLAUDE_CODE_SESSION_ID="${SID:-s-1}" bash "$HERE/night-shift.sh" "$c" "$R" "$@" > "$T/out" 2>&1; rc=$?; }
ids() { jq -r '[.[].id] | join(",")' "$T/db.json"; }
last() { tail -n 1 "$T/out"; }

fresh; cp "$HERE/runbook.md" "$R/RUN.md"; ns schedule
check "schedule refuses the unfilled template" '[ $rc = 1 ] && [ ! -e "$T/created" ]'
fresh; echo '- <date>: <decision>' >> "$R/RUN.md"; ns schedule
check "schedule names the blanks left in RUN.md" '[ $rc = 1 ] && grep -q "blanks" "$T/out" && [ ! -e "$T/created" ]'
fresh; echo 'Stop after: <YYYY-MM-DD HH:MM, or how long after the start>' >> "$R/RUN.md"; ns schedule
check "schedule sees a blank that starts with a capital" '[ $rc = 1 ] && grep -q "Stop after" "$T/out" && [ ! -e "$T/created" ]'
fresh; echo 'Run python run.py <input.json >out.json and keep List<int>.' >> "$R/RUN.md"; ns schedule
check "schedule does not take a redirect or a type for a blank" '[ $rc = 0 ]'
fresh; clock "2030-03-05 02:01"; ns schedule
check "schedule refuses a START in the past" '[ $rc = 1 ] && grep -q "not in the future" "$T/out"'
fresh; ORCA_DOWN=1 ns schedule
check "schedule fails when Orca does not answer" '[ $rc = 1 ] && grep -q "runtime_unavailable" "$T/out"'
fresh; FAKE_SHIFT=86400 ns schedule
check "schedule removes the automation when Orca planned another time" '[ $rc = 1 ] && [ "$(ids)" = twin,near,far ]'
fresh; ns schedule --workspace path:x
check "schedule pins the date and the late-start limit, and passes extra flags on" '[ $rc = 0 ] && grep -q -- "--trigger 0 2 5 3 \* --missed-run-grace-minutes 90 " "$T/created" && grep -q -- "--workspace path:x" "$T/created"'
check "schedule warns about the run 2 h later, not the one 2 days later" 'grep -q "Other run" "$T/out" && ! grep -q "Far run" "$T/out"'
ns schedule
check "schedule refuses a second automation and prints how to remove the first" '[ $rc = 1 ] && grep -q "orca automations remove new-1" "$T/out"'

clock "2030-03-05 01:00"; ns start
check "start an hour early stops and keeps the automation" '[ $rc = 3 ] && [[ "$(last)" == "STOP too early"* ]] && [ "$(ids)" = twin,near,far,new-1 ]'
clock "2030-03-05 02:01"; ns start
check "start on time says START and removes only its own automation" '[ $rc = 0 ] && [ "$(last)" = START ] && [ "$(ids)" = twin,near,far ]'
clock "2030-03-05 02:10"; ns log "step 1" $'built\tok' out/1.txt
check "log stamps the time itself and keeps one row per step" '[ $rc = 0 ] && [ ! -s "$T/out" ] && tail -n 1 "$R/log.tsv" | grep -qE "^2030-03-05T02:10:00.*step 1.built ok.out/1.txt$"'
clock "2030-03-05 02:20"; SID=s-2 ns start
check "a second session is told to leave a run that is active" '[ $rc = 3 ] && [[ "$(last)" == "STOP another session"* ]]'
clock "2030-03-05 02:45"; SID=s-2 ns start
check "being refused does not make a silent run look active" '[ $rc = 0 ] && [ "$(last)" = RESUME ]'
clock "2030-03-05 02:46"; ns start --takeover
check "--takeover continues at once when the other session has ended" '[ $rc = 0 ] && [ "$(last)" = RESUME ]'
clock "2030-03-05 02:47"; ns start
check "the same session resumes and sees the last step" '[ $rc = 0 ] && [ "$(last)" = RESUME ] && grep -q "built ok" "$T/out" && ! grep -q GAP "$T/out"'
clock "2030-03-08 02:00"; SID=s-2 ns start
check "a new session takes over after 3 days and is told to plan again" '[ $rc = 0 ] && [ "$(last)" = RESUME ] && grep -q "GAP 71 h" "$T/out"'
clock "2030-03-08 05:00"; SID=s-2 ns log "step 2" done
check "log warns after a long pause" '[ $rc = 0 ] && grep -q "GAP 3 h" "$T/out"'
ns finish
check "finish needs a report" '[ $rc = 1 ] && grep -q "Needs you" "$T/out" && [ ! -e "$R/done" ]'
printf '## Done\n\n## Not done\n## Needs you\n---\n## Safe to close\n' > "$R/REPORT.md"; ns finish
check "finish refuses a report whose parts are empty" '[ $rc = 1 ] && grep -q "Needs you" "$T/out" && [ ! -e "$R/done" ]'
printf 'All good.\n\n**Done:** x\n**Not done:** y\n## Needs you\nnothing\n- **Safe to close:** yes\n' > "$R/REPORT.md"; ns finish
check "finish accepts a report with all four parts" '[ $rc = 0 ] && [[ "$(last)" == DONE* ]]'
ns start
check "a finished run does not start again" '[ $rc = 3 ] && [[ "$(last)" == "STOP this run already finished"* ]]'

fresh; ns schedule; clock "2030-03-05 11:00"; ns start
check "a start 7.5 h late stops, and its automation is removed" '[ $rc = 3 ] && [[ "$(last)" == "STOP too late by 7 h"* ]] && [ "$(ids)" = twin,near,far ]'
sed -i 's/2030-03-05/2030-03-06/' "$R/RUN.md"; ns schedule
check "a run that stopped late can be scheduled again" '[ $rc = 0 ] && grep -q "Wed 06 Mar" "$T/out"'
fresh; ns schedule; sed -i 's/^START=.*/START=2030-03-04 21:00/' "$R/RUN.md"; clock "2030-03-04 21:00"; ns start
check "running early on purpose still removes the automation made for the old time" '[ "$(last)" = START ] && [ "$(ids)" = twin,near,far ]'
fresh; ns schedule; clock "2030-03-05 02:00"; ns start; cp "$T/db.json" "$T/keep"
printf 'Done: x\nNot done: y\nNeeds you: nothing\nSafe to close: yes\n' > "$R/REPORT.md"
jq '. + [{id: "new-1", name: "x", prompt: ("run " + $r + ". Nobody is watching: do not wait for answers."), enabled: true, nextRunAt: 1}]' --arg r "$(cygpath -m "$R")" "$T/keep" > "$T/db.json"; FAKE_STUCK=1 ns finish
check "finish says so when an automation could not be removed" '[ $rc = 0 ] && grep -q "WARNING: could not remove" "$T/out"'
fresh; clock "2030-03-05 02:00"; mkdir "$R/.claim"; echo s-dead > "$R/.claim/session"; ns start
check "a claim left by a crash before the first log row does not block the run" '[ $rc = 0 ] && [ "$(last)" = RESUME ]'
fresh; clock "2030-03-05 03:20"; ns start; clock "2030-03-05 02:00"; SID=s-2 ns start
check "a log row from before the clock was set back does not count as active" '[ $rc = 0 ] && [ "$(last)" = RESUME ]'
fresh; clock "2030-03-05 02:00"; for i in 1 2 3 4; do (SID="p-$i" ns start; cp "$T/out" "$T/p-$i") & done; wait
check "of four sessions starting together, one runs" '[ "$(ls -A "$R/.claim" | tr "\n" " ")" = "session time " ] && [ "$(grep -c "	START	" "$R/log.tsv")" = 1 ] && ! grep -q "	RESUME	" "$R/log.tsv"'
fresh; sed -i '/START/d' "$R/RUN.md"; ns start
check "a runbook without START is left to its own instructions" '[ $rc = 1 ] && grep -q "own first steps" "$T/out"'
fresh; clock "2030-03-05 02:00"; ORCA_DOWN=1 ns start
check "start still works when Orca does not answer" '[ $rc = 0 ] && [ "$(last)" = START ]'

fresh; ns schedule; clock "2030-03-05 02:00"; ns start
grep $'\tschedule\t' "$R/log.tsv" > "$T/log"; cp "$T/log" "$R/log.tsv"; SID=s-2 ns start
check "a second session stops even before the first has logged its claim" '[ $rc = 3 ] && [ "$(cat "$R/.claim/session")" = s-1 ]'

fresh; clock "2030-03-05 02:00"; anon() { env -u CLAUDE_CODE_SESSION_ID -u ORCA_TERMINAL_HANDLE bash "$HERE/night-shift.sh" start "$R" > "$T/out" 2>&1; rc=$?; }
anon; clock "2030-03-05 02:05"; anon
check "two sessions without an id do not count as the same one" '[ $rc = 3 ]'

fresh; printf 'Done: x\nNot done: y\nNeeds you: nothing\nSafe to close: yes\n' > "$R/REPORT.md"; ns finish
check "finish refuses a run that never started" '[ $rc = 1 ] && [ ! -e "$R/done" ]'

echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]

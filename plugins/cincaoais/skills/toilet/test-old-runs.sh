#!/usr/bin/env bash
# Tests for old-runs.sh, in a temporary repo with a stand-in for the orca command.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
PASS=0 FAIL=0
check() { if eval "$2"; then PASS=$((PASS + 1)); echo "ok   $1"; else FAIL=$((FAIL + 1)); echo "FAIL $1"; sed 's/^/     /' "$T/out"; fi; }

export HOME="$T/home" CLAUDE_CONFIG_DIR="$T/config" APPDATA="$T/appdata" ORCA_CLI_COMMAND="$T/fake-orca"
R="$T/repo/.cincaoais"
mkdir -p "$R" "$CLAUDE_CONFIG_DIR/projects/p/memory" "$HOME"
git init -q "$T/repo"; git -C "$T/repo" config core.autocrlf false; echo .cincaoais/ > "$T/repo/.gitignore"
printf '#!/usr/bin/env bash\ncat "%s"\n' "$T/jobs.json" > "$ORCA_CLI_COMMAND"; chmod +x "$ORCA_CLI_COMMAND"
echo '{"result":{"automations":[{"prompt":"read .cincaoais/scheduled/RUN.md"}]}}' > "$T/jobs.json"

# run <name> [file]...: a finished run with these files
run() {
  local n="$1" f; shift
  for f in RUN.md REPORT.md "$@"; do mkdir -p "$(dirname "$R/$n/$f")"; echo "text of $f" > "$R/$n/$f"; done
}
run plain specs/a.md out/raw.log "out/with space.txt" sub/REPORT.md
run linked out/noted.csv out/other.csv evidence/deep/x.bin evidence2/y.bin tracked.txt script.dat cited.txt
echo "proof: cited.txt" >> "$R/linked/REPORT.md"
echo "see .cincaoais/linked/out/noted.csv and .cincaoais/linked/evidence/." > "$CLAUDE_CONFIG_DIR/projects/p/memory/n.md"
echo "uses .cincaoais/linked and its tracked.txt" > "$T/repo/doc.md"; git -C "$T/repo" add .
run folders evidence/deep/x.bin raw/y.bin other/z.bin
echo "Proof is in .cincaoais/folders/evidence/ and raw/. The other run was slower." >> "$R/folders/REPORT.md"
run slashes evidence/x.bin; echo 'see .cincaoais\slashes\evidence\' > "$CLAUDE_CONFIG_DIR/projects/p/memory/w.md"
run c++ evidence/x.bin; echo 'see .cincaoais/c++/evidence/' > "$CLAUDE_CONFIG_DIR/projects/p/memory/c.md"
run night log.tsv done raw.log; run halted log.tsv raw.log
for f in night halted; do echo "START=2026-01-01 02:00" >> "$R/$f/RUN.md"; done
run reader; echo 'open("../linked/script.dat")' > "$R/reader/load.py"
run scheduled a.txt
run checkout a.txt; mkdir "$R/checkout/.git"
run unfinished a.txt; rm "$R/unfinished/REPORT.md"
find "$R" -exec touch -d '8 days ago' {} +
run fresh a.txt
run studied frame.md answer.md notes.md; find "$R/studied" -exec touch -d '8 days ago' {} +

list() { bash "$HERE/old-runs.sh" "$T/repo" "$@" > "$T/out" 2>&1; rc=$?; }
says() { grep -qE "^$1"$'\t'"[0-9.]+"$'\t'"$2" "$T/out"; }
before="$(find "$T/repo" "$T/config" -type f | sort | md5sum)"
list
check "deletes worker files of a finished run" 'says DELETE "plain/specs/a.md$" && says DELETE "plain/out/raw.log$" && says DELETE "plain/out/with space.txt$"'
check "keeps the runbook and the report" 'says KEEP "plain/RUN.md" && says KEEP "plain/REPORT.md"'
check "keeps a file a memory note names" 'says KEEP "linked/out/noted.csv" && says DELETE "linked/out/other.csv"'
check "keeps a folder a memory note points to" 'says KEEP "linked/evidence/deep/x.bin" && says DELETE "linked/evidence2/y.bin"'
check "keeps a file a tracked document names" 'says KEEP "linked/tracked.txt"'
check "keeps a file another run's script reads" 'says KEEP "linked/script.dat"'
check "keeps the evidence its own report names" 'says KEEP "linked/cited.txt"'
check "keeps the folders its own report points to" 'says KEEP "folders/evidence/deep/x.bin" && says KEEP "folders/raw/y.bin" && says DELETE "folders/other/z.bin"'
check "understands a Windows path in a note" 'says KEEP "slashes/evidence/x.bin"'
check "handles a run name with special characters" 'says KEEP "c[+][+]/evidence/x.bin"'
check "keeps the log and the done mark of a finished night-shift run" 'says KEEP "night/log.tsv" && says KEEP "night/done" && says DELETE "night/raw.log"'
check "keeps the frame and answer of a research run" 'says KEEP "studied/frame.md" && says KEEP "studied/answer.md" && says DELETE "studied/notes.md"'
check "skips a night-shift run that never finished" 'says SKIP "halted" && ! grep -q "halted/" "$T/out"'
check "skips a run a scheduled job names" 'says SKIP "scheduled"$'"'\t'"'"a scheduled job" && ! grep -q "scheduled/" "$T/out"'
check "skips a run that holds a git checkout" 'says SKIP "checkout" && ! grep -q "checkout/" "$T/out"'
check "skips a run without a report" 'says SKIP "unfinished" && ! grep -q "unfinished/" "$T/out"'
check "skips a run that changed this week" 'says SKIP "fresh" && ! grep -q "fresh/" "$T/out"'
check "deletes nothing itself" '[ "$before" = "$(find "$T/repo" "$T/config" -type f | sort | md5sum)" ]'
list 9
check "a longer limit skips runs changed 8 days ago" '! grep -q "^DELETE" "$T/out"'
list soon
check "rejects a limit that is not a number" '[ $rc = 1 ] && ! grep -q "^DELETE" "$T/out"'
echo 'runtime_unavailable' > "$T/jobs.json"; list
check "skips every finished run when the scheduled jobs cannot be read" '! grep -q "^DELETE" "$T/out" && says SKIP "plain"'
bash "$HERE/old-runs.sh" "$T/home" > "$T/out" 2>&1; rc=$?
check "a repo without run folders is fine" '[ $rc = 0 ] && grep -q "no .cincaoais folder" "$T/out"'

echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]

#!/usr/bin/env bash
# Tests deep-watch.sh against a fake ask-gemini.sh and a fake orca. No browser, no real messages.
# Usage: bash test-deep-watch.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/skill"
cp "$HERE/deep-watch.sh" "$T/skill/"
echo "Summarise X." > "$T/p.txt"
URL=https://gemini.google.com/app/abc123

# Fake ask-gemini: exit codes come from $T/codes, one per call; code 0 writes the report.
cat > "$T/skill/ask-gemini.sh" <<'EOF'
codes="$FAKE_DIR/codes"; n=$(cat "$FAKE_DIR/calls" 2>/dev/null || echo 0); n=$((n + 1)); echo "$n" > "$FAKE_DIR/calls"
echo "$*" >> "$FAKE_DIR/args"
rc=$(sed -n "${n}p" "$codes"); rc="${rc:-9}"
[ "$rc" = 0 ] && printf '# Gemini Deep Research report\n' > "$4"
[ "$rc" = 0 ] || echo "ask-gemini: fake exit $rc" >&2
exit "$rc"
EOF
# Fake orca: records each message; fails while $FAKE_DIR/orca_fail exists.
cat > "$T/orca" <<'EOF'
[ -e "$FAKE_DIR/orca_fail" ] && exit 1
{ echo "ARGS: $*"; cat; echo; echo "---"; } >> "$FAKE_DIR/sent"
EOF
chmod +x "$T/orca"
export FAKE_DIR="$T" ORCA_CLI_COMMAND="$T/orca"

PASS=0 FAIL=0
check() { if eval "$2"; then PASS=$((PASS + 1)); echo "ok   $1"; else FAIL=$((FAIL + 1)); echo "FAIL $1"; fi; }
reset() { rm -f "$T/calls" "$T/args" "$T/sent" "$T/codes" "$T/orca_fail" "$T"/out*; printf '%s\n' "$@" > "$T/codes"; }
watch() { bash "$T/skill/deep-watch.sh" --chat "$URL" --prompt "$T/p.txt" --out "$T/out.md" --to run:run_x --every 1 "$@" >/dev/null 2>&1; }

reset 9 9 0; watch --max 30; rc=$?
check "done after two 'still running' checks exits 0" '[ $rc = 0 ]'
check "report saved" '[ -s "$T/out.md" ]'
check "one message sent, subject says done" '[ "$(grep -c "^ARGS" "$T/sent")" = 1 ] && grep -q "deep research done: out.md" "$T/sent"'
check "message goes to the given recipient and is high priority" 'grep -q -- "--to run:run_x" "$T/sent" && grep -q -- "--priority high" "$T/sent"'
check "message body names report and chat" 'grep -q "Report: $T/out.md" "$T/sent" && grep -q "Chat: $URL" "$T/sent"'
check "collect called with chat url, never sends a prompt" 'grep -q -- "--collect $URL" "$T/args" && ! grep -q -- "--deep" "$T/args"'
check "lock removed after exit" '[ ! -e "$T/out.md.watch.lock" ]'

watch --max 30; rc=$?
check "restart after notify does nothing and exits 0" '[ $rc = 0 ] && [ "$(grep -c "^ARGS" "$T/sent")" = 1 ] && [ "$(cat "$T/calls")" = 3 ]'

reset 9 2; watch --max 30; rc=$?
check "page changed (exit 2) notifies failed, exits 3" '[ $rc = 3 ] && grep -q "deep research failed" "$T/sent" && grep -q "fake exit 2" "$T/sent"'

reset 7 6 7; watch --max 30; rc=$?
check "3 browser failures in a row notify failed" '[ $rc = 3 ] && [ "$(cat "$T/calls")" = 3 ] && grep -q "no usable browser" "$T/sent"'

reset 7 9 7 7 0; watch --max 30; rc=$?
check "browser failure count resets on a good check" '[ $rc = 0 ] && grep -q "deep research done" "$T/sent"'

reset 9 5; watch --max 30; rc=$?
check "refusal (exit 5) notifies needs a look" '[ $rc = 3 ] && grep -q "needs a look" "$T/sent"'

reset 9 9 9 9 9 9 9 9; watch --max 3; rc=$?
check "gives up at --max with a not-finished message" '[ $rc = 3 ] && [ "$(cat "$T/calls")" = 3 ] && grep -q "deep research not finished" "$T/sent"'

reset 0; touch "$T/orca_fail"
start=$(date +%s); watch --max 30; rc=$?
check "orca send failing 3 times exits 1 and keeps the body in the state file" '[ $rc = 1 ] && grep -q "notify failed" "$T/out.md.watch" && grep -q "Report: $T/out.md" "$T/out.md.watch"'

reset 9 0; mkdir "$T/out.md.watch.lock"; echo 999999 > "$T/out.md.watch.lock/pid"; watch --max 30; rc=$?
check "stale lock from a dead watcher is taken over" '[ $rc = 0 ]'

reset 9 0; mkdir "$T/out.md.watch.lock"; echo $$ > "$T/out.md.watch.lock/pid"; watch --max 30; rc=$?
check "live watcher's lock blocks a second watcher" '[ $rc = 1 ] && [ ! -e "$T/calls" ]'
rm -rf "$T/out.md.watch.lock"

bash "$T/skill/deep-watch.sh" --chat https://example.com/x --prompt "$T/p.txt" --out "$T/o.md" --to run:x >/dev/null 2>&1; rc=$?
check "rejects a non-Gemini chat url" '[ $rc = 1 ]'

echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]

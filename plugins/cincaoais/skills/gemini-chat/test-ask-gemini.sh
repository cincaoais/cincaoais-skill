#!/usr/bin/env bash
# Tests ask-gemini.sh argument checks and --collect against a fake orca browser. No Gemini, no Chrome.
# Usage: bash test-ask-gemini.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin"
echo "Summarise X." > "$T/p.txt"
URL=https://gemini.google.com/app/abc123

# Fake orca: answers page scripts from state files in $FAKE_DIR and logs every command.
#   start   "true" while the research plan waits for "Start research"; a click sets it to "false"
#   done    "true" once the report is finished
#   report  the report text
cat > "$T/bin/orca" <<'EOF'
echo "$*" >> "$FAKE_DIR/log"
ok() { jq -nc --arg r "$1" '{ok: true, result: {result: $r, browserPageId: "p1"}}'; }
case "$1" in
  tab) ok "" ;;
  eval)
    while [ "$1" != --expression ]; do shift; done; e="$2"
    case "$e" in
      *'Start research'*) s=$(cat "$FAKE_DIR/start"); [ "$s" = true ] && echo false > "$FAKE_DIR/start"; ok "$s" ;;
      *'Share & Export'*) jq -nc --argjson d "$(cat "$FAKE_DIR/done")" --arg r "$(cat "$FAKE_DIR/report")" \
                            '{n: 1, done: $d, len: ($r | length)} | tojson' | jq -c '{ok: true, result: {result: .}}' ;;
      *deep-research-immersive-panel*) ok "- https://example.org/source" ;;
      *extended-response-message-content*) ok "$(cat "$FAKE_DIR/report")" ;;
      location.href) ok "https://gemini.google.com/app/abc123" ;;
      *'String(!!el('*) ok true ;;
      *) ok "" ;;
    esac ;;
  *) echo "TYPED: $*" >> "$FAKE_DIR/log"; ok "" ;;
esac
EOF
printf '#!/bin/sh\nexit 0\n' > "$T/bin/sleep"
chmod +x "$T/bin/orca" "$T/bin/sleep"
export FAKE_DIR="$T" ORCA_CLI_COMMAND="$T/bin/orca" PATH="$T/bin:$PATH"

PASS=0 FAIL=0
check() { if eval "$2"; then PASS=$((PASS + 1)); echo "ok   $1"; else FAIL=$((FAIL + 1)); echo "FAIL $1"; fi; }
ask() { bash "$HERE/ask-gemini.sh" --backend orca "$@" > "$T/stdout" 2> "$T/stderr"; }
page() { rm -f "$T/log" "$T/out.md"; echo "$1" > "$T/start"; echo "$2" > "$T/done"; printf '%s' "$3" > "$T/report"; }

# Argument checks: each exits 1 before any browser is opened.
page false false ""
for args in "--no-wait $T/p.txt $T/out.md" \
            "--collect https://example.com/x $T/p.txt $T/out.md" \
            "--collect $URL --deep $T/p.txt $T/out.md" \
            "--collect $URL --chat $URL $T/p.txt $T/out.md" \
            "--collect $URL --task $T/p.txt $T/out.md" \
            "--collect $URL --mode neon $T/p.txt $T/out.md" \
            "--collect $URL --no-wait $T/p.txt $T/out.md" \
            "--collect $URL $T/p.txt"; do
  ask $args; rc=$?
  check "rejects: ${args//$T\//}" '[ $rc = 1 ] && [ ! -e "$T/log" ]'
done

REPORT="Findings: the report body is long enough to count as an answer, with sources and conclusions."

page false true "$REPORT"; ask --collect "$URL" "$T/p.txt" "$T/out.md"; rc=$?
check "finished report: exit 0" '[ $rc = 0 ]'
check "finished report: saved with question, answer and sources" 'grep -q "^# Gemini Deep Research report" "$T/out.md" && grep -q "Summarise X." "$T/out.md" && grep -q "Findings:" "$T/out.md" && grep -q "example.org/source" "$T/out.md"'
check "finished report: prints out path and chat url" 'grep -qxF "$T/out.md" "$T/stdout" && grep -qx "chat: $URL" "$T/stdout"'
check "opens the given chat, not a new one" 'grep -q "tab create --url $URL" "$T/log"'
check "never types, fills or presses keys" '! grep -q TYPED "$T/log"'
check "closes its tab" 'grep -q "tab close" "$T/log"'

page false false "Researching 12 websites"; ask --collect "$URL" "$T/p.txt" "$T/out.md"; rc=$?
check "still researching: exit 9, nothing saved" '[ $rc = 9 ] && [ ! -e "$T/out.md" ]'
check "still researching: says so on stderr" 'tail -n 1 "$T/stderr" | grep -q "still running"'

page true false ""; ask --collect "$URL" "$T/p.txt" "$T/out.md"; rc=$?
check "plan waiting: clicks Start research, exit 9" '[ $rc = 9 ] && [ "$(cat "$T/start")" = false ] && tail -n 1 "$T/stderr" | grep -q "clicked Start research"'
check "plan waiting: never types" '! grep -q TYPED "$T/log"'

page false true ""; ask --collect "$URL" "$T/p.txt" "$T/out.md"; rc=$?
check "finished but empty report never counts as done: exit 9" '[ $rc = 9 ]'

page false true "I encountered an error doing what you asked. Please try again."; ask --collect "$URL" "$T/p.txt" "$T/out.md"; rc=$?
check "short error reply: exit 5, saved" '[ $rc = 5 ] && [ -s "$T/out.md" ]'

echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]

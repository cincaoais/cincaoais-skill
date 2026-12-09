#!/usr/bin/env bash
# Tests ask-gemini.sh argument checks and --collect against a fake orca browser. No Gemini, no Chrome.
# The fake runs ask-gemini's real page scripts in node against a stub page described by page.json.
# Usage: bash test-ask-gemini.sh   (needs node and jq)
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin"
echo "Summarise X." > "$T/p.txt"
URL=https://gemini.google.com/app/abc123

# Stub page. page.json: {"buttons": [{"text", "disabled", "ariaDisabled"}], "report": "...", "stop": false}
# Every click() on a button appends its text to $FAKE_DIR/clicked, as a real click on it would be sent.
cat > "$T/bin/page.js" <<'EOF'
const fs = require("fs"), path = require("path");
const dir = process.argv[2];
const page = JSON.parse(fs.readFileSync(path.join(dir, "page.json"), "utf8"));
const expr = fs.readFileSync(path.join(dir, "expr"), "utf8");
const buttons = (page.buttons || []).map(b => ({
  innerText: b.text, disabled: !!b.disabled,
  getAttribute: n => (n === "aria-disabled" && b.ariaDisabled ? "true" : null),
  click: () => fs.appendFileSync(path.join(dir, "clicked"), b.text + "\n"),
}));
global.location = { href: "https://gemini.google.com/app/abc123" };
global.document = {
  querySelector: s =>
    s === "#extended-response-message-content" ? (page.report ? { innerText: page.report } : null)
    : s.startsWith("button[aria-label*=Stop]") ? (page.stop ? {} : null)
    : /contenteditable|SignOutOptions/.test(s) ? {} : null,
  querySelectorAll: s =>
    s === "button" ? buttons
    : s.startsWith("deep-research-immersive-panel") ? [{ href: "https://example.org/source" }] : [],
  evaluate: () => ({ singleNodeValue: null }),
};
try { console.log(JSON.stringify({ ok: true, result: { result: eval(expr) } })); }
catch (e) { console.log(JSON.stringify({ ok: false, error: { message: String(e) } })); }
EOF
cat > "$T/bin/orca" <<'EOF'
echo "$*" >> "$FAKE_DIR/log"
case "$1" in
  tab) echo '{"ok": true, "result": {"browserPageId": "p1"}}' ;;
  eval) while [ "$1" != --expression ]; do shift; done
        printf '%s' "$2" > "$FAKE_DIR/expr"
        node "$FAKE_DIR/bin/page.js" "$FAKE_DIR" ;;
  *) echo "TYPED: $*" >> "$FAKE_DIR/log"; echo '{"ok": true, "result": {}}' ;;
esac
EOF
printf '#!/bin/sh\nexit 0\n' > "$T/bin/sleep"
chmod +x "$T/bin/orca" "$T/bin/sleep"
export FAKE_DIR="$T" ORCA_CLI_COMMAND="$T/bin/orca" PATH="$T/bin:$PATH"

PASS=0 FAIL=0
check() { if eval "$2"; then PASS=$((PASS + 1)); echo "ok   $1"; else FAIL=$((FAIL + 1)); echo "FAIL $1"; fi; }
ask() { bash "$HERE/ask-gemini.sh" --backend orca "$@" > "$T/stdout" 2> "$T/stderr"; }
page() { rm -f "$T/log" "$T/out.md" "$T/clicked"; printf '%s' "$1" > "$T/page.json"; }

START='{"text": "Start research"}'
GREY='{"text": "Start research", "disabled": true, "ariaDisabled": true}'
SHARE='{"text": "Share & Export"}'
REPORT='Findings: the report body is long enough to count as an answer, with sources and conclusions.'

# Argument checks: each exits 1 before any browser is opened.
page '{}'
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

page "{\"buttons\": [$SHARE], \"report\": \"$REPORT\"}"; ask --collect "$URL" "$T/p.txt" "$T/out.md"; rc=$?
check "finished report: exit 0" '[ $rc = 0 ]'
check "finished report: saved with question, answer and sources" 'grep -q "^# Gemini Deep Research report" "$T/out.md" && grep -q "Summarise X." "$T/out.md" && grep -q "Findings:" "$T/out.md" && grep -q "example.org/source" "$T/out.md"'
check "finished report: prints out path and chat url" 'grep -qxF "$T/out.md" "$T/stdout" && grep -qx "chat: $URL" "$T/stdout"'
check "opens the given chat, not a new one" 'grep -q "tab create --url $URL" "$T/log"'
check "never types, fills or presses keys" '! grep -q TYPED "$T/log"'
check "closes its tab" 'grep -q "tab close" "$T/log"'

page "{\"buttons\": [$GREY, $SHARE], \"report\": \"$REPORT\"}"; ask --collect "$URL" "$T/p.txt" "$T/out.md"; rc=$?
check "finished report next to a greyed-out Start research: exit 0, saved" '[ $rc = 0 ] && grep -q "Findings:" "$T/out.md"'
check "finished report next to a greyed-out Start research: no click" '[ ! -e "$T/clicked" ]'

page "{\"buttons\": [$GREY]}"; ask --collect "$URL" "$T/p.txt" "$T/out.md"; rc=$?
check "research running, greyed-out Start research: exit 9, no click" '[ $rc = 9 ] && [ ! -e "$T/clicked" ] && tail -n 1 "$T/stderr" | grep -q "still running"'

page '{"stop": true}'; ask --collect "$URL" "$T/p.txt" "$T/out.md"; rc=$?
check "still researching: exit 9, nothing saved" '[ $rc = 9 ] && [ ! -e "$T/out.md" ]'

page "{\"buttons\": [$START]}"; ask --collect "$URL" "$T/p.txt" "$T/out.md"; rc=$?
check "plan waiting: clicks Start research once, exit 9" '[ $rc = 9 ] && [ "$(cat "$T/clicked")" = "Start research" ] && tail -n 1 "$T/stderr" | grep -q "clicked Start research"'
check "plan waiting: never types" '! grep -q TYPED "$T/log"'

page "{\"buttons\": [$SHARE]}"; ask --collect "$URL" "$T/p.txt" "$T/out.md"; rc=$?
check "finished but empty report never counts as done: exit 9" '[ $rc = 9 ]'

page "{\"buttons\": [$SHARE], \"report\": \"I encountered an error doing what you asked. Please try again.\"}"
ask --collect "$URL" "$T/p.txt" "$T/out.md"; rc=$?
check "short error reply: exit 5, saved" '[ $rc = 5 ] && [ -s "$T/out.md" ]'

echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]

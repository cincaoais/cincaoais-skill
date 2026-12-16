#!/usr/bin/env bash
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin"
echo "Summarise X." > "$T/p.txt"
URL=https://gemini.google.com/app/abc123

cat > "$T/bin/page.js" <<'EOF'
const fs = require("fs"), path = require("path");
const dir = process.argv[2];
const page = JSON.parse(fs.readFileSync(path.join(dir, "page.json"), "utf8"));
const expr = fs.readFileSync(path.join(dir, "expr"), "utf8");
const mark = n => fs.appendFileSync(path.join(dir, "clicked"), n + "\n");
const buttons = (page.buttons || []).map(b => ({
  innerText: b.text, disabled: !!b.disabled,
  getAttribute: n => (n === "aria-disabled" && b.ariaDisabled ? "true" : null),
  click: () => mark(b.text),
}));
let card = null;
if (page.card) card = {
  closest: s => s === "[aria-busy=true]" ? (page.card === "busy" ? card : null) : s === "button" ? card : null,
  querySelector: () => null,
  click: () => { mark("card"); fs.writeFileSync(path.join(dir, "opened"), ""); },
};
const title = "Report title";
const body = () => page.report === undefined || !fs.existsSync(path.join(dir, "opened")) ? null : {
  innerText: title + "\n" + page.report,
  querySelector: s => s === "[data-testid=deep-research-report-title]" ? { innerText: title } : null,
  querySelectorAll: s => s.startsWith("a[href") ? (page.links || []).map(href => ({ href })) : [],
};
let resp = page.reply === undefined ? [] : [{ innerText: page.reply, querySelector: s => s === "[data-test-id=canvas-artifact-card]" ? card : null }];
const unq = s => s.replace(/"/g, "");
const read = f => fs.existsSync(path.join(dir, f)) ? fs.readFileSync(path.join(dir, f), "utf8") : "";
const sent = fs.existsSync(path.join(dir, "sent"));
Object.defineProperty(globalThis, "navigator", { value: { clipboard: {} }, configurable: true, writable: true });
global.window = {
  get __askGeminiCopy() { return read("copied"); },
  set __askGeminiCopy(v) { fs.writeFileSync(path.join(dir, "copied"), v); },
};
const copyButton = { click: () => { if (page.markdown !== undefined) navigator.clipboard.writeText(page.markdown); } };
const turn = text => ({ innerText: text, querySelectorAll: () => [],
  querySelector: s => unq(s) === "button[aria-label=Copy response]" ? copyButton : null });
let queries = [];
if (page.turn !== undefined) {
  resp = [turn("Earlier answer.")].concat(sent ? [turn(page.turn)] : []);
  queries = [{}].concat(sent ? [{}] : []);
}
global.location = { href: "https://gemini.google.com/app/abc123" };
global.document = {
  querySelector: s => s === "[data-testid=side-panel-deep-research-content]" ? body()
    : /contenteditable/.test(s) ? { innerText: read("box") } : /SignOutOptions/.test(s) ? {} : null,
  querySelectorAll: s => unq(s) === "button" ? buttons : unq(s) === "section[data-test-id=model-response]" ? resp
    : unq(s) === "section[data-test-id=user-query]" ? queries : [],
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
  fill) cat > "$FAKE_DIR/box"; echo "TYPED: $*" >> "$FAKE_DIR/log"; echo '{"ok": true, "result": {}}' ;;
  keypress) case "$*" in *Enter*) : > "$FAKE_DIR/sent" ;; esac
            echo "TYPED: $*" >> "$FAKE_DIR/log"; echo '{"ok": true, "result": {}}' ;;
  *) echo "TYPED: $*" >> "$FAKE_DIR/log"; echo '{"ok": true, "result": {}}' ;;
esac
EOF
printf '#!/bin/sh\necho "$*" >> "$FAKE_DIR/chrome_log"\nexit 1\n' > "$T/bin/chrome-devtools"
printf '#!/bin/sh\nexit 0\n' > "$T/bin/curl"
printf '#!/bin/sh\nexit 0\n' > "$T/bin/sleep"
chmod +x "$T/bin/orca" "$T/bin/chrome-devtools" "$T/bin/curl" "$T/bin/sleep"
export FAKE_DIR="$T" ORCA_CLI_COMMAND="$T/bin/orca" GEMINI_LOCK_DIR="$T/lock" PATH="$T/bin:$PATH"

PASS=0 FAIL=0
check() { if eval "$2"; then PASS=$((PASS + 1)); echo "ok   $1"; else FAIL=$((FAIL + 1)); echo "FAIL $1"; fi; }
ask() { bash "$HERE/ask-gemini.sh" --backend orca "$@" > "$T/stdout" 2> "$T/stderr"; }
page() { rm -f "$T/log" "$T/chrome_log" "$T/out.md" "$T/clicked" "$T/opened" "$T/box" "$T/sent" "$T/copied"; rm -rf "$T/lock"; printf '%s' "$1" > "$T/page.json"; }
collect() { ask --collect "$URL" "$T/p.txt" "$T/out.md"; rc=$?; }

START='{"text": "Start research"}'
GREY='{"text": "Start research", "disabled": true, "ariaDisabled": true}'
DONE_REPLY="I've completed your research. Feel free to ask me follow-up questions or request changes."
REPORT=$(printf 'Findings: %.0s the report body is long enough to count as a finished report.' 1 2 3 4 5)

page '{}'
for args in "--deep --no-wait $T/p.txt $T/out.md" \
            "--collect https://example.com/x $T/p.txt $T/out.md" \
            "--collect $URL --deep $T/p.txt $T/out.md" \
            "--collect $URL --chat $URL $T/p.txt $T/out.md" \
            "--collect $URL --task $T/p.txt $T/out.md" \
            "--collect $URL --mode neon $T/p.txt $T/out.md" \
            "--collect $URL $T/p.txt"; do
  rm -f "$T/log"; ask $args; rc=$?
  check "rejects: ${args//$T\//}" '[ $rc = 1 ] && [ ! -e "$T/log" ]'
done
ask --deep --no-wait "$T/p.txt" "$T/out.md"
check "--no-wait says why it was removed" 'grep -q "tab stays open" "$T/stderr"'

page "{\"reply\": \"$DONE_REPLY\", \"card\": \"idle\", \"report\": \"$REPORT\", \"links\": [\"https://example.org/source\", \"https://www.google.com/x\"]}"; collect
check "finished report: exit 0" '[ $rc = 0 ]'
check "finished report: saved with question, answer and sources" 'grep -q "^# Gemini Deep Research report" "$T/out.md" && grep -q "Summarise X." "$T/out.md" && grep -q "Findings:" "$T/out.md" && grep -q "example.org/source" "$T/out.md"'
check "finished report: Google links left out" '! grep -q "www.google.com" "$T/out.md"'
check "finished report: opened the card to read the panel" 'grep -qx card "$T/clicked"'
check "finished report: prints out path and chat url" 'grep -qxF "$T/out.md" "$T/stdout" && grep -qx "chat: $URL" "$T/stdout"'
check "opens the given chat, not a new one" 'grep -q "tab create --url $URL" "$T/log"'
check "never types, fills or presses keys" '! grep -q TYPED "$T/log"'
check "closes its tab" 'grep -q "tab close" "$T/log"'

page "{\"buttons\": [$GREY], \"reply\": \"$DONE_REPLY\", \"card\": \"idle\", \"report\": \"$REPORT\"}"; collect
check "finished report next to a greyed-out Start research: saved, Start research not clicked" '[ $rc = 0 ] && grep -q "Findings:" "$T/out.md" && ! grep -q "Start research" "$T/clicked"'

page "{\"buttons\": [$GREY], \"reply\": \"OK, starting now. Putting your report together may take up to 60 minutes.\", \"card\": \"busy\", \"report\": \"\"}"; collect
check "research running (card busy): exit 9, nothing clicked or saved" '[ $rc = 9 ] && [ ! -e "$T/clicked" ] && [ ! -e "$T/out.md" ] && tail -n 1 "$T/stderr" | grep -q "still running"'

page "{\"buttons\": [$GREY], \"reply\": \"I'm on it. Deep research can take up to an hour.\", \"card\": \"idle\", \"report\": \"\"}"; collect
check "research that never ran (panel holds only the title): exit 10, nothing saved" '[ $rc = 10 ] && [ ! -e "$T/out.md" ] && grep -q "without a report" "$T/stderr"'

page "{\"reply\": \"$DONE_REPLY\", \"card\": \"idle\", \"report\": \"\"}"; collect
check "completed reply but empty panel never counts as done: exit 9, nothing saved" '[ $rc = 9 ] && [ ! -e "$T/out.md" ]'

page "{\"buttons\": [$START], \"reply\": \"Here's my plan to tackle that topic. Let me know if you need to make changes.\"}"; collect
check "plan never started: exit 10, Start research not clicked" '[ $rc = 10 ] && [ ! -e "$T/clicked" ] && grep -q "never started" "$T/stderr"'

page '{"reply": "I seem to be encountering an error. Can I try something else for you?"}'; collect
check "error reply before any plan: exit 5" '[ $rc = 5 ] && grep -q "encountering an error" "$T/stderr"'

LONG=$(printf 'Electron 45.7.0 is the latest stable release. %.0s' 1 2 3 4 5)
page "{\"turn\": \"$LONG\"}"; ask --chat "$URL" "$T/p.txt" "$T/out.md"; rc=$?
check "no Markdown from Copy response: falls back to page text and says so" '[ $rc = 0 ] && grep -q "Electron 45.7.0" "$T/out.md" && grep -q "Copy response gave no Markdown" "$T/stderr"'

MD=$(printf '| Field | Value |\n|---|---|\n| **Latest** | `45.7.0` |\n\n%s' "$LONG")
page "$(jq -n --arg t "flattened $LONG" --arg m "$MD" '{turn: $t, markdown: $m}')"; ask --chat "$URL" "$T/p.txt" "$T/out.md"; rc=$?
check "Copy response Markdown is saved, tables intact" '[ $rc = 0 ] && grep -qxF "|---|---|" "$T/out.md" && grep -qF "| **Latest** | \`45.7.0\` |" "$T/out.md" && ! grep -q flattened "$T/out.md" && ! grep -q "Copy response gave" "$T/stderr"'

for reply in "I seem to be encountering an error. Can I try something else for you?" \
             "I'm having a hard time fulfilling your request. Can I help you with something else instead?" \
             "Something went wrong. Please try again."; do
  page "{\"turn\": \"$reply\"}"; ask --chat "$URL" "$T/p.txt" "$T/out.md"; rc=$?
  check "chat error reply \"${reply:0:40}...\": exit 5" '[ $rc = 5 ] && grep -q "error or refusal" "$T/stderr"'
done

page '{}'; bash "$HERE/ask-gemini.sh" --deep "$T/p.txt" "$T/out.md" > "$T/stdout" 2> "$T/stderr"; rc=$?
check "--deep uses the agent Chrome, never Orca" '[ ! -e "$T/log" ] && grep -q "new_page" "$T/chrome_log" && [ $rc = 6 ]'

page "{\"turn\": \"$LONG\"}"; mkdir -p "$T/lock"; echo $$ > "$T/lock/pid"
ask --chat "$URL" "$T/p.txt" "$T/out.md"; rc=$?
check "live lock: --chat exits 11 and says another ask-gemini call is running" '[ $rc = 11 ] && grep -q "another ask-gemini call" "$T/stderr"'
check "live lock: --chat opens nothing and types nothing" '[ ! -e "$T/log" ]'
check "live lock: pid file still holds the live pid" '[ "$(cat "$T/lock/pid")" = "$$" ]'

page "{\"reply\": \"$DONE_REPLY\", \"card\": \"idle\", \"report\": \"$REPORT\"}"; mkdir -p "$T/lock"; echo $$ > "$T/lock/pid"; collect
check "live lock: --collect still runs (exit 0)" '[ $rc = 0 ] && grep -q "Findings:" "$T/out.md"'

page "{\"turn\": \"$LONG\"}"
sh -c 'exit 0' & dead=$!; wait "$dead"
mkdir -p "$T/lock"; echo "$dead" > "$T/lock/pid"
ask --chat "$URL" "$T/p.txt" "$T/out.md"; rc=$?
check "stale lock with dead pid: --chat exits 0 and lock is gone" '[ $rc = 0 ] && [ ! -e "$T/lock" ]'

page "{\"turn\": \"$LONG\"}"; mkdir -p "$T/lock"
ask --chat "$URL" "$T/p.txt" "$T/out.md"; rc=$?
check "stale lock with no pid file: --chat exits 0 and lock is gone" '[ $rc = 0 ] && [ ! -e "$T/lock" ]'

page "{\"turn\": \"$LONG\"}"; mkdir -p "$T/lock" "$T/lock.reap"; echo "$dead" > "$T/lock/pid"
ask --chat "$URL" "$T/p.txt" "$T/out.md"; rc=$?
check "stale lock while another call takes it over: --chat exits 11 and leaves both locks" '[ $rc = 11 ] && [ "$(cat "$T/lock/pid")" = "$dead" ] && [ -d "$T/lock.reap" ]'
rmdir "$T/lock.reap"

page "{\"turn\": \"$LONG\"}"; mkdir -p "$T/lock" "$T/lock.reap"; echo "$dead" > "$T/lock/pid"; touch -d "10 minutes ago" "$T/lock.reap"
ask --chat "$URL" "$T/p.txt" "$T/out.md"; rc=$?
check "takeover lock left by a crash 10 minutes ago: --chat exits 0 and both locks are gone" '[ $rc = 0 ] && [ ! -e "$T/lock" ] && [ ! -e "$T/lock.reap" ]'

page "{\"turn\": \"$LONG\"}"; ask --chat "$URL" "$T/p.txt" "$T/out.md"; rc=$?
check "normal successful call releases the lock" '[ $rc = 0 ] && [ ! -e "$T/lock" ]'

page "{\"turn\": \"I seem to be encountering an error. Can I try something else for you?\"}"; ask --chat "$URL" "$T/p.txt" "$T/out.md"; rc=$?
check "error reply (exit 5) releases the lock" '[ $rc = 5 ] && [ ! -e "$T/lock" ]'

echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]

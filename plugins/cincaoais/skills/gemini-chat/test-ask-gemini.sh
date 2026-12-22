#!/usr/bin/env bash
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
GROUP="${1:-}"
if [ -z "$GROUP" ]; then
  L="$(mktemp -d)"; trap 'rm -rf "$L"' EXIT
  for g in collect chat lock picker level; do bash "$0" "$g" > "$L/$g" 2>&1 & done
  wait
  cat "$L"/*
  awk '/ passed, / { n++; p += $1; f += $3 } END { print "total: " p " passed, " f " failed"; exit !(n == 5 && f == 0) }' "$L"/*
  exit
fi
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
  querySelector: s => unq(s) === "button[aria-label=Copy response]" && !page.stuck ? copyButton : null });
let queries = [];
if (page.turn !== undefined) {
  resp = [turn("Earlier answer.")].concat(sent ? [turn(page.turn)] : []);
  queries = [{}].concat(sent ? [{}] : []);
}
// The model picker. "menu" holds what is open; the chosen row starts with a tick icon, as on the real page.
const save = (f, v) => fs.writeFileSync(path.join(dir, f), v);
const row = (role, name, about, file, next) => ({ role, name,
  get checked() { return !!file && read(file) === name; },
  get innerText() { return (this.checked ? "check_small " : "") + name + " " + about; },
  click: () => { if (file) save(file, name); save("menu", next); } });
const pickerRows = () => !page.picker || !read("menu") ? [] : [
  row("menuitemradio", "Auto", "Adapts to your needs", "model", ""),
  row("menuitemradio", "Helium", "Everyday help", "model", ""),
  row("menuitemradio", "Neon", "Deeper analysis", "model", ""),
  row("menuitem", "Thinking level", read("level"), "", "sub"),
].concat(read("menu") !== "sub" ? [] : [["Low", "Fast and efficient"], ["Medium", "Balanced depth"], ["High", "Extra thorough"]]
  .map(([name, about]) => row("menuitemradio", name, about, "level", "")));
const byXpath = x => pickerRows().find(r => x.includes(`@role="${r.role}"`)
  && [...x.matchAll(/(contains|starts-with)\(normalize-space\(\.\),"([^"]+)"\)/g)]
    .every(([, how, text]) => how === "contains" ? r.innerText.includes(text) : r.innerText.startsWith(text))) || null;
const pickerButton = { click: () => save("menu", read("menu") ? "" : "main") };
global.location = { href: "https://gemini.google.com/app/abc123" };
global.document = {
  querySelector: s => s === "[data-testid=side-panel-deep-research-content]" ? body()
    : /Deselect Deep/.test(s) ? (page.deepOn && !fs.existsSync(path.join(dir, "deepoff")) ? {} : null)
    : page.picker && /bard-mode-menu-button/.test(s) ? pickerButton
    : page.picker && /role="?menu"?\]/.test(s) ? (read("menu") ? {} : null)
    : /contenteditable/.test(s) ? { innerText: read("box") } : /SignOutOptions/.test(s) ? {} : null,
  querySelectorAll: s => unq(s) === "button" ? buttons : unq(s) === "section[data-test-id=model-response]" ? resp
    : unq(s) === "section[data-test-id=user-query]" ? queries
    : /menuitemradio/.test(s) ? pickerRows().filter(r => r.checked || r.role === "menuitem") : [],
  evaluate: x => ({ singleNodeValue: byXpath(x) }),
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
  click) case "$*" in
           *"Deselect Deep"*) : > "$FAKE_DIR/deepoff" ;;
           *bard-mode-menu-button*) echo 'pickerButton.click()' > "$FAKE_DIR/expr"; node "$FAKE_DIR/bin/page.js" "$FAKE_DIR" > /dev/null ;;
           *menuitemradio*) while [ "$1" != --selector ]; do shift; done
             jq -rn --arg s "${2#xpath=}" '"byXpath(\($s | tojson)).click()"' > "$FAKE_DIR/expr"; node "$FAKE_DIR/bin/page.js" "$FAKE_DIR" > /dev/null ;;
         esac
         echo "TYPED: $*" >> "$FAKE_DIR/log"; echo '{"ok": true, "result": {}}' ;;
  keypress) case "$*" in *Enter*) : > "$FAKE_DIR/sent" ;; *Escape*) rm -f "$FAKE_DIR/menu" ;; esac
            echo "TYPED: $*" >> "$FAKE_DIR/log"; echo '{"ok": true, "result": {}}' ;;
  *) echo "TYPED: $*" >> "$FAKE_DIR/log"; echo '{"ok": true, "result": {}}' ;;
esac
EOF
cat > "$T/bin/chrome-devtools" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$FAKE_DIR/chrome_log"
[ -n "${FAKE_CHROME:-}" ] || exit 1
echo "Update available: 1.15.0 -> 1.16.0" >&2
case "$1" in
  new_page) echo '{"pages": [{"id": 2, "selected": true}]}' ;;
  evaluate_script) e="${2#"() => ("}"; printf '%s' "${e%)}" > "$FAKE_DIR/expr"
                   node "$FAKE_DIR/bin/page.js" "$FAKE_DIR" | jq '{message: ("```json\n" + (.result.result | tojson) + "\n```")}' ;;
esac
EOF
printf '#!/bin/sh\nexit 0\n' > "$T/bin/curl"
printf '#!/bin/sh\nexit 0\n' > "$T/bin/sleep"
chmod +x "$T/bin/orca" "$T/bin/chrome-devtools" "$T/bin/curl" "$T/bin/sleep"
export FAKE_DIR="$T" ORCA_CLI_COMMAND="$T/bin/orca" GEMINI_LOCK_DIR="$T/lock" PATH="$T/bin:$PATH"

PASS=0 FAIL=0
check() { if eval "$2"; then PASS=$((PASS + 1)); echo "ok   $1"; else FAIL=$((FAIL + 1)); echo "FAIL $1"; fi; }
ask() { bash "$HERE/ask-gemini.sh" --backend orca "$@" > "$T/stdout" 2> "$T/stderr"; }
page() { rm -f "$T/log" "$T/chrome_log" "$T/out.md" "$T/clicked" "$T/opened" "$T/box" "$T/sent" "$T/copied" "$T/deepoff" "$T/menu"; rm -rf "$T/lock"; printf '%s' "$1" > "$T/page.json"; }
collect() { ask --collect "$URL" "$T/p.txt" "$T/out.md"; rc=$?; }

START='{"text": "Start research"}'
GREY='{"text": "Start research", "disabled": true, "ariaDisabled": true}'
DONE_REPLY="I've completed your research. Feel free to ask me follow-up questions or request changes."
REPORT=$(printf 'Findings: %.0s the report body is long enough to count as a finished report.' 1 2 3 4 5)

LONG=$(printf 'Electron 45.7.0 is the latest stable release. %.0s' 1 2 3 4 5)

group_collect() {
page '{}'
for args in "--deep --no-wait $T/p.txt $T/out.md" \
            "--collect https://example.com/x $T/p.txt $T/out.md" \
            "--collect $URL --deep $T/p.txt $T/out.md" \
            "--collect $URL --chat $URL $T/p.txt $T/out.md" \
            "--collect $URL --task $T/p.txt $T/out.md" \
            "--collect $URL --mode neon $T/p.txt $T/out.md" \
            "--mode hydrogen $T/p.txt $T/out.md" \
            "--mode carbon $T/p.txt $T/out.md" \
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

export FAKE_CHROME=1; rm -f "$T/out.md"
bash "$HERE/ask-gemini.sh" --collect "$URL" --backend chrome "$T/p.txt" "$T/out.md" > "$T/stdout" 2> "$T/stderr"; rc=$?; unset FAKE_CHROME
check "a chrome-devtools notice on stderr does not break the answer" '[ $rc = 0 ] && grep -q "Findings:" "$T/out.md" && ! grep -q "Update available" "$T/out.md"'

bash "$HERE/ask-gemini.sh" --collect "$URL" --backend chrome "$T/p.txt" "$T/out.md" > "$T/stdout" 2> "$T/stderr"; rc=$?
check "a browser failure prints the chat link when it is known" '[ $rc = 6 ] && grep -qx "chat: $URL" "$T/stderr"'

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

}

# picked <mode now> <level now> <args>...: a new chat on a page that starts with that choice
picked() {
  page "{\"turn\": \"$LONG\", \"picker\": true}"; printf %s "$1" > "$T/model"; printf %s "$2" > "$T/level"; shift 2
  ask "$@" "$T/p.txt" "$T/out.md"; rc=$?; chosen="$(cat "$T/model") $(cat "$T/level")"
}
group_picker() {
picked Auto Low
check "a new chat switches to Neon with High thinking" '[ $rc = 0 ] && [ "$chosen" = "Neon High" ]'
picked Neon High
check "a new chat works when Neon and High are already chosen" '[ $rc = 0 ] && [ "$chosen" = "Neon High" ]'
}

group_level() {
picked Neon Low --mode helium --thinking low
check "a thinking level that is already chosen is accepted" '[ $rc = 0 ] && [ "$chosen" = "Helium Low" ]'
picked Auto Low --mode auto --thinking medium
check "Auto is accepted when it is already chosen" '[ $rc = 0 ] && [ "$chosen" = "Auto Medium" ]'
}

group_chat() {
page "{\"turn\": \"$LONG\"}"; ask --chat "$URL" "$T/p.txt" "$T/out.md"; rc=$?
check "no Markdown from Copy response: falls back to page text and says so" '[ $rc = 0 ] && grep -q "Electron 45.7.0" "$T/out.md" && grep -q "Copy response gave no Markdown" "$T/stderr"'

page "{\"turn\": \"$LONG\", \"deepOn\": true}"; ask --chat "$URL" "$T/p.txt" "$T/out.md"; rc=$?
check "Deep research left on from an earlier chat is switched off before a normal question" '[ $rc = 0 ] && [ "$(grep -n "^click.*Deselect Deep" "$T/log" | head -1 | cut -d: -f1)" -lt "$(grep -n "keypress.*Enter" "$T/log" | head -1 | cut -d: -f1)" ]'

page "{\"turn\": \"Thinking\", \"stuck\": true}"; ask --chat "$URL" "$T/p.txt" "$T/out.md" 10; rc=$?
check "a timeout prints the chat link, so the answer can still be found" '[ $rc = 3 ] && grep -qx "chat: $URL" "$T/stderr"'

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

}

group_lock() {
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

page "{\"turn\": \"$LONG\"}"; mkdir -p "$T/lock"; node -e 'setTimeout(() => {}, 60000)' & other=$!; echo "$other" > "$T/lock/pid"
ask --chat "$URL" "$T/p.txt" "$T/out.md"; rc=$?; kill "$other"
check "stale lock whose pid now belongs to another program: --chat exits 0" '[ $rc = 0 ] && [ ! -e "$T/lock" ]'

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

}

case "$GROUP" in collect|chat|lock|picker|level) "group_$GROUP" ;; *) echo "usage: test-ask-gemini.sh [collect|chat|lock|picker|level]" >&2; exit 1 ;; esac
echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]

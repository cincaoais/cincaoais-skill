#!/usr/bin/env bash
set -uo pipefail

ORCA="${ORCA_CLI_COMMAND:-orca}"
PORT="${GEMINI_CHROME_PORT:-9222}"
export CHROME_DEVTOOLS_SESSION_ID="${CHROME_DEVTOOLS_SESSION_ID:-9e3a1c00-0000-4000-8000-00000000a9e7}"
export CHROME_DEVTOOLS_MCP_NO_UPDATE_CHECKS=1
ORCA_TRIES=5
USAGE="usage: ask-gemini.sh [--chat <url>] [--task] [--deep] [--collect <url>] [--mode <m>] [--thinking <t>] [--backend chrome|orca] <prompt-file> <out.md> [timeout-seconds]"
HOME_URL="https://gemini.google.com/app"

BOX='div[contenteditable="true"][role="textbox"]'
PICKER='button[data-test-id="bard-mode-menu-button"]'
RESP='section[data-test-id="model-response"]'
QUERY='section[data-test-id="user-query"]'
DEEP_ON='button[aria-label="Deselect Deep research"]'
SIGNED_IN='a[href*="accounts.google.com/SignOutOptions"]'
MENU='[role="menu"]'

bname() {
  case "${1:-${B:-}}" in
    chrome) echo "the agent Chrome" ;;
    orca) echo "Orca's browser" ;;
    *) echo "${1:-${B:-}}" ;;
  esac
}
die() {
  if [ -n "${B:-}" ]; then echo "ask-gemini: $(bname) — $2" >&2
  else echo "ask-gemini: $2" >&2; fi
  exit "$1"
}
bfail() {
  local e=""
  [ $# -lt 2 ] || e=$(errmsg "$2")
  if [ -n "$e" ]; then printf '%s: %s' "$1" "$e" > "$ST/${B}_why"
  else printf '%s' "$1" > "$ST/${B}_why"; fi
  exit 7
}

CHAT="" TASK=false DEEP=false COLLECT="" MODE="" THINKING="" ONLY=""
while [ $# -gt 0 ]; do
  case "$1" in
    --chat) CHAT="${2:-}"; [ -n "$CHAT" ] || die 1 "--chat needs a chat URL"; shift 2 ;;
    --task) TASK=true; shift ;;
    --deep) DEEP=true; shift ;;
    --no-wait) die 1 "--no-wait was removed: Deep Research only finishes while its tab stays open; run --deep and wait" ;;
    --collect) COLLECT="${2:-}"; [ -n "$COLLECT" ] || die 1 "--collect needs a chat URL"; shift 2 ;;
    --mode) MODE="${2:-}"; shift 2 ;;
    --thinking) THINKING="${2:-}"; shift 2 ;;
    --backend) ONLY="${2:-}"; shift 2 ;;
    --*) die 1 "$USAGE" ;;
    *) break ;;
  esac
done
PROMPT_FILE="${1:-}"
OUT="${2:-}"
if $DEEP; then TIMEOUT="${3:-3600}"; POLL=15
elif $TASK; then TIMEOUT="${3:-1200}"; POLL=5
else TIMEOUT="${3:-600}"; POLL=5; fi

case "$MODE" in ""|auto|helium|neon) ;; hydrogen) die 1 "Gemini chat no longer offers Hydrogen; use --mode helium for quick facts, or neon" ;; carbon) die 1 "Carbon is locked on this account; use --mode neon" ;; *) die 1 "--mode must be auto, helium or neon" ;; esac
case "$THINKING" in ""|low|medium|high) ;; *) die 1 "--thinking must be low, medium or high" ;; esac
case "$ONLY" in ""|orca|chrome) ;; *) die 1 "--backend must be orca or chrome" ;; esac
case "$CHAT" in ""|https://gemini.google.com/app/*) ;; *) die 1 "--chat must be a https://gemini.google.com/app/... URL" ;; esac
if [ -n "$COLLECT" ]; then
  case "$COLLECT" in https://gemini.google.com/app/*) ;; *) die 1 "--collect must be a https://gemini.google.com/app/... URL" ;; esac
  $DEEP || $TASK || [ -n "$CHAT$MODE$THINKING" ] && die 1 "--collect takes no other chat options; it only reads an existing Deep Research chat"
  DEEP=true
fi
$DEEP && [ -n "$CHAT" ] && die 1 "--deep always starts a new chat; follow up on a report in a new chat with the report pasted in"
$TASK && [ -n "$CHAT" ] && die 1 "--task starts a new chat; a follow-up keeps its chat's mode"
$TASK && $DEEP && die 1 "Task mode has no Deep Research"
$TASK && [ -n "$THINKING" ] && die 1 "Task mode has no thinking level"
$DEEP && [ -z "$COLLECT" ] && [ "$ONLY" = orca ] && die 1 "Deep Research runs only in the agent Chrome"
[ -n "$PROMPT_FILE" ] && [ -n "$OUT" ] || die 1 "$USAGE"
[ -s "$PROMPT_FILE" ] || die 1 "prompt file missing or empty: $PROMPT_FILE"
command -v jq >/dev/null || die 1 "jq is required"

if [ -z "$CHAT" ] && ! $DEEP; then
  [ -n "$MODE" ] || MODE=neon
  $TASK || [ -n "$THINKING" ] || THINKING=high
fi
if $DEEP && [ -z "$COLLECT" ]; then
  [ -n "$MODE" ] || MODE=neon
  [ -n "$THINKING" ] || THINKING=high
  ONLY=chrome
fi

HERE="$(cd "$(dirname "$0")" && pwd)"
CHROME_SH="${GEMINI_AGENT_CHROME:-$HERE/agent-chrome.sh}"
ST="$(mktemp -d)"
[ -z "$COLLECT" ] || echo "$COLLECT" > "$ST/chat_url"
STARTED_CHROME=false
LOCKED=false
REAPING=false
LOCK="${GEMINI_LOCK_DIR:-${TMPDIR:-/tmp}/ask-gemini.lock}"
stop_started_chrome() {
  $STARTED_CHROME || return 0
  STARTED_CHROME=false
  bash "$CHROME_SH" stop >/dev/null 2>&1
}
on_exit() {
  case "$?" in 3|6|12) [ ! -s "$ST/chat_url" ] || echo "chat: $(cat "$ST/chat_url")" >&2 ;; esac
  rm -rf "$ST"
  stop_started_chrome
  if $LOCKED && [ "$(cat "$LOCK/pid" 2>/dev/null)" = "$$" ]; then rm -rf "$LOCK"; fi
  if $REAPING; then rmdir "$LOCK.reap" 2>/dev/null; fi
}
trap on_exit EXIT
take_lock() { mkdir "$LOCK" 2>/dev/null && LOCKED=true && echo $$ > "$LOCK/pid"; }
lock_alive() {
  lock_pid=$(cat "$LOCK/pid" 2>/dev/null)
  [ -n "$lock_pid" ] || { sleep 1; lock_pid=$(cat "$LOCK/pid" 2>/dev/null); }
  # The name check matters: Windows gives the pid of a killed call to other programs.
  [[ "$lock_pid" =~ ^[1-9][0-9]*$ ]] && grep -qa ask-gemini "/proc/$lock_pid/cmdline" 2>/dev/null
}
busy() { die 11 "another ask-gemini call is using Gemini (lock $LOCK); run Gemini calls one after another, and retry when it ends"; }
if [ -z "$COLLECT" ] && ! take_lock; then
  lock_alive && busy
  [ -z "$(find "$LOCK.reap" -maxdepth 0 -mmin +2 2>/dev/null)" ] || rmdir "$LOCK.reap" 2>/dev/null
  mkdir "$LOCK.reap" 2>/dev/null || busy
  REAPING=true
  lock_alive && busy
  rm -rf "$LOCK"
  take_lock || busy
  rmdir "$LOCK.reap"
  REAPING=false
fi

q() { jq -Rn --arg s "$1" '$s'; }
EL='const el = s => s.startsWith("xpath=") ? document.evaluate(s.slice(6), document, null, 9, null).singleNodeValue : document.querySelector(s);'
errmsg() {
  local m=""
  if [ -n "${1:-}" ]; then
    m=$(jq -r 'if (.error | type) == "string" then .error elif (.error | type) == "object" then ([.error.code, .error.message] | map(select(.)) | join(" ")) else (.message // empty) end' <<<"$1" 2>/dev/null)
  fi
  [ -n "$m" ] || m=$(cat "$ST/err" 2>/dev/null)
  [ -n "$m" ] || m="${1:-}"
  tr '\r\n' '  ' <<<"$m" | sed 's/  */ /g; s/^ //; s/ $//' | head -c 240
}
orca_ok() { [ "$(jq -r '.ok' <<<"$1" 2>/dev/null)" = true ]; }

js_raw() {
  local o
  if [ "$B" = orca ]; then
    o=$("$ORCA" eval --page "$PAGE" --expression "$1" --json 2>"$ST/err")
    orca_ok "$o" || { errmsg "$o"; return 1; }
    jq -r '.result.result | if type == "string" then . elif . == null then "" else tojson end' <<<"$o"
  else
    o=$(chrome-devtools evaluate_script "() => ($1)" --pageId "$PAGE" --waitForStableDom false --output-format json 2>"$ST/err") \
      || { errmsg "$o"; return 1; }
    jq -r '.message // empty' <<<"$o" | sed -n '/^```json$/,/^```$/p' | sed '1d;$d' \
      | jq -r 'if type == "string" then . elif . == null then "" else tojson end'
  fi
}
jsv() { local __o; __o=$(js_raw "$2") || bfail "could not talk to the Gemini page" "$__o"; printf -v "$1" '%s' "$__o"; }

has() { local r; jsv r "(() => { $EL return String(!!el($(q "$1"))); })()"; [ "$r" = true ]; }
wait_for() { local i; for i in $(seq 1 "$2"); do has "$1" && return 0; sleep 1; done; return 1; }

open_page() {
  local o
  if [ "$B" = orca ]; then
    o=$("$ORCA" tab create --url "$1" --json 2>"$ST/err")
    PAGE=$(jq -r '.result.browserPageId // empty' <<<"$o" 2>/dev/null)
    [ -n "$PAGE" ] || bfail "could not open a Gemini tab" "$o"
  else
    o=$(chrome-devtools new_page "$1" --background true --output-format json 2>"$ST/err")
    PAGE=$(jq -r '.pages[] | select(.selected) | .id' <<<"$o" 2>/dev/null)
    [ -n "$PAGE" ] || bfail "could not open a Gemini tab" "$o"
  fi
}
close_page() {
  [ -n "${PAGE:-}" ] || return 0
  if [ "$B" = orca ]; then "$ORCA" tab close --page "$PAGE" --json >/dev/null 2>&1
  else chrome-devtools close_page "$PAGE" >/dev/null 2>&1; fi
}

click() {
  has "$1" || return 1
  if [ "$B" = orca ]; then
    local o; o=$("$ORCA" click --page "$PAGE" --selector "$1" --json 2>"$ST/err")
    orca_ok "$o" || bfail "could not click on the Gemini page" "$o"
  else
    page_click "$1"
  fi
}
# A row that is already chosen starts with a tick icon, so match rows with contains(), never starts-with().
# Orca's click moves a real pointer, and a submenu closes or picks another row when the pointer
# crosses it. Click submenu items from the page instead.
page_click() {
  wait_for "$1" 6 || return 1
  local r; jsv r "(() => { $EL el($(q "$1")).click(); return 'true'; })()"
}

key() {
  if [ "$B" = orca ]; then
    local o
    if [ -n "${2:-}" ]; then o=$("$ORCA" keypress --page "$PAGE" --expect-url "$2" --key "$1" --json 2>"$ST/err")
    else o=$("$ORCA" keypress --page "$PAGE" --key "$1" --json 2>"$ST/err"); fi
    orca_ok "$o" || bfail "could not press $1" "$o"
  else
    chrome-devtools press_key "$PAGE" "$1" >/dev/null 2>"$ST/err" || bfail "could not press $1" ""
  fi
}

# Empty the prompt box. Gemini keeps one unsent draft shared by every tab, and only real
# key presses remove it: page scripts and Orca's clear leave the text in place.
clear_box() {
  if [ "$B" = orca ]; then
    local o; o=$("$ORCA" select-all --page "$PAGE" --selector "$BOX" --json 2>"$ST/err")
    orca_ok "$o" || bfail "could not select text in the prompt box" "$o"
  else
    local r; jsv r "(() => { $EL el($(q "$BOX")).focus(); return 'true'; })()"
    key Control+A
  fi
  key Backspace
}

fill_box() {
  if [ "$B" = orca ]; then
    local o; o=$("$ORCA" fill --page "$PAGE" --selector "$BOX" --value-stdin --json 2>"$ST/err" < "$PROMPT_FILE")
    orca_ok "$o" || bfail "could not fill the prompt box" "$o"
  else
    local r; jsv r "(() => { $EL const b = el($(q "$BOX")); b.focus(); document.execCommand('insertText', false, $(jq -Rs . < "$PROMPT_FILE")); return 'true'; })()"
  fi
}

box_text() { jsv "$1" "(() => { $EL return (el($(q "$BOX"))?.innerText || '').replace(/\\s+/g, ' ').trim(); })()"; }

close_menus() {
  local i
  for i in 1 2 3; do has "$MENU" || return 0; key Escape; sleep 0.5; done
  has "$MENU" && die 2 "a Gemini menu would not close"
  return 0
}

open_picker() {
  wait_for "$PICKER" 10 || die 2 "model picker not found"
  has "$MENU" || click "$PICKER"
  sleep 1
  has "$MENU" || die 2 "model picker did not open"
}

setup_new_chat() {
  if has 'button[aria-label="Turn off temporary chat"]'; then
    click 'button[aria-label="Turn off temporary chat"]'; sleep 1
  fi
  local want=Chat r
  $TASK && want=Task
  if has "xpath=//*[@role=\"tab\" and normalize-space(.)=\"$want\"]"; then
    click "xpath=//*[@role=\"tab\" and normalize-space(.)=\"$want\"]"; sleep 1
    jsv r "[...document.querySelectorAll('[role=tab][aria-selected=true]')].map(t => t.innerText.trim()).join()"
    [ "$r" = "$want" ] || die 2 "$want mode did not switch on (selected: $r)"
  elif $TASK; then
    die 2 "Task tab not found"
  fi
}

set_model() {
  local item r
  if [ -n "$MODE" ]; then
    case "$MODE" in
      auto) item='xpath=//*[@role="menuitemradio" and contains(normalize-space(.),"Auto")]' ;;
      helium) item='xpath=//*[@role="menuitemradio" and contains(normalize-space(.),"Helium")]' ;;
      neon) item='xpath=//*[@role="menuitemradio" and contains(normalize-space(.),"Neon")]' ;;
    esac
    open_picker
    click "$item" || die 2 "model $MODE not found in the model picker"
    sleep 1; close_menus
  fi
  if [ -n "$THINKING" ]; then
    open_picker
    page_click 'xpath=//*[@role="menuitem" and contains(normalize-space(.),"Thinking level")]' \
      || die 2 "Thinking level menu not found"
    sleep 1
    page_click "xpath=//*[@role=\"menuitemradio\" and contains(normalize-space(.),\"${THINKING^}\")]" \
      || die 2 "thinking level $THINKING not found"
    sleep 1; close_menus
  fi
  [ -n "$MODE$THINKING" ] || return 0
  open_picker
  jsv r "[...document.querySelectorAll('[role=menuitemradio][aria-checked=true], [role=menuitem]')].map(e => e.innerText.replace(/\\s+/g, ' ').trim()).join(' | ')"
  close_menus
  [ -z "$MODE" ] || grep -qi "$MODE" <<<"$r" || die 2 "model $MODE did not switch on (picker shows: $r)"
  [ -z "$THINKING" ] || grep -qi "Thinking level $THINKING" <<<"$r" || die 2 "thinking $THINKING did not switch on (picker shows: $r)"
}

# Gemini can open a new chat with Deep research still on from the last one. Its menu item is a
# toggle, so click it only when the switch is in the wrong position.
set_deep() {
  local i
  for i in 1 2; do
    has "$DEEP_ON" && return 0
    click 'button[aria-label^="Open input menu"]' || die 2 "tools menu button not found"; sleep 1
    page_click 'xpath=//*[@role="menuitem" and contains(normalize-space(.),"More tools")]' || die 2 "More tools not found in the tools menu"; sleep 1
    page_click 'xpath=//*[@role="menuitemcheckbox" and contains(normalize-space(.),"Deep research")]' \
      || die 2 "Deep research not found in the tools menu"
    wait_for "$DEEP_ON" 10
    close_menus
  done
  has "$DEEP_ON" || die 2 "Deep research did not switch on"
}
unset_deep() {
  has "$DEEP_ON" || return 0
  click "$DEEP_ON"
  local i
  for i in 1 2 3 4 5; do sleep 1; has "$DEEP_ON" || return 0; done
  die 2 "Deep research did not switch off"
}

count() { jsv "$1" "String(document.querySelectorAll($(q "$2")).length)"; }

note_chat_url() {
  [ -s "$ST/chat_url" ] && return 0
  local u; jsv u "location.href"
  case "$u" in https://gemini.google.com/app/[!/?#]*) echo "$u" > "$ST/chat_url"; return 0 ;; esac
  return 1
}

send() {
  local n prev=-1 i t u nq before
  if [ -n "$CHAT" ]; then
    for i in $(seq 1 30); do
      sleep 1; count n "$RESP"
      [ "$n" -gt 0 ] && [ "$n" = "$prev" ] && break
      prev="$n"
    done
    [ "$n" -gt 0 ] || die 2 "chat did not load: $CHAT"
  else
    setup_new_chat
  fi
  set_model
  if $DEEP; then set_deep; else unset_deep; fi
  close_menus

  box_text t
  if [ -n "$t" ]; then
    clear_box; box_text t
    [ -z "$t" ] || die 2 "could not clear old text from the prompt box"
  fi
  fill_box
  jsv t "(() => { $EL const n = s => s.replace(/(?:^|\n)\s*\d+\.\s+/g, '\n').replace(/\s+/g, ' ').trim(), b = n(el($(q "$BOX"))?.innerText || ''), p = n($(jq -Rs . < "$PROMPT_FILE"));
    return b === p || (b.startsWith(p.slice(0, 40)) && b.endsWith(p.slice(-40)) && Math.abs(b.length - p.length) < 20) ? 'ok' : 'box: ' + b.slice(0, 80); })()"
  [ "$t" = ok ] || die 2 "the prompt box does not hold the prompt ($t)"

  count before "$RESP"; echo "$((before + 1))" > "$ST/want"
  count nq "$QUERY"
  jsv u "location.href"
  : > "$ST/sending"
  key Enter "$u"
  for i in $(seq 1 20); do
    sleep 1; count n "$QUERY"
    if [ "$n" -gt "$nq" ]; then
      : > "$ST/sent"
      rm -f "$ST/sending"
      break
    fi
  done
  if [ ! -e "$ST/sent" ]; then
    rm -f "$ST/sending"
    die 2 "the prompt did not appear in the chat within 20s; check Gemini before asking again"
  fi
  for i in $(seq 1 10); do
    note_chat_url && break
    sleep 1
  done
}

STATE_JS='(() => {
  const r = [...document.querySelectorAll("section[data-test-id=model-response]")], last = r[r.length - 1];
  const txt = last?.innerText || "";
  const btns = [...(last?.querySelectorAll("button") || [])].map(b => (b.innerText || "").trim());
  const waitingInput = /Waiting for your input/i.test(txt) || (btns.includes("Allow once") && btns.includes("Don'\''t allow"));
  return JSON.stringify({
    n: r.length,
    waitingInput,
    done: !waitingInput && !!last?.querySelector("button[aria-label=\"Copy response\"]") && !document.querySelector("button[aria-label=\"Stop response\"]"),
    len: txt.length });
})()'
# The report opens in a side panel when its card is clicked. A finished report fills the panel; a
# research that never ran leaves only the report title there.
DEEP_STATE_JS='(() => {
  const r = [...document.querySelectorAll("section[data-test-id=model-response]")], last = r[r.length - 1];
  const reply = (last?.innerText || "").replace(/\s+/g, " ").trim();
  const card = last?.querySelector("[data-test-id=canvas-artifact-card]");
  const busy = !!card && !!(card.closest("[aria-busy=true]") || card.querySelector("[aria-busy=true]"));
  const body = document.querySelector("[data-testid=side-panel-deep-research-content]");
  if (card && !busy && !body) (card.closest("button") || card).click();
  const title = (body?.querySelector("[data-testid=deep-research-report-title]")?.innerText || "").trim();
  const len = body ? Math.max(0, body.innerText.trim().length - title.length) : -1;
  const completed = /completed your research/i.test(reply);
  return JSON.stringify({ n: 1, done: completed && len > 200, empty: !!card && !busy && !completed && len >= 0 && len < 50,
    len, reply: card ? "" : reply.slice(0, 300), rlen: reply.length });
})()'
START_JS='(() => { const b = [...document.querySelectorAll("button")].find(e => /^Start research$/i.test(e.innerText.trim()) && !e.disabled && e.getAttribute("aria-disabled") !== "true"); if (b) b.click(); return String(!!b); })()'
WAITING_JS='String([...document.querySelectorAll("button")].some(e => /^Start research$/i.test(e.innerText.trim()) && !e.disabled && e.getAttribute("aria-disabled") !== "true"))'
GEMINI_ERROR='encountering an error|encountered an error|hard time fulfilling|something went wrong|can.t help with that'
EMPTY_AFTER=300

deep_error() {
  local reply rlen; reply=$(jq -r '.reply // ""' <<<"$1" 2>/dev/null); rlen=$(jq -r '.rlen // 0' <<<"$1" 2>/dev/null)
  [ -n "$reply" ] && [ "$rlen" -lt 300 ] && grep -qiE "$GEMINI_ERROR" <<<"$reply" \
    && die 5 "Gemini replied with an error instead of a research plan: $reply"
}

collect() {
  local i s r done len empty last=-1 empties=0
  for i in $(seq 1 10); do
    sleep 3
    jsv s "$DEEP_STATE_JS"
    done=$(jq -r '.done' <<<"$s" 2>/dev/null); len=$(jq -r '.len' <<<"$s" 2>/dev/null); empty=$(jq -r '.empty' <<<"$s" 2>/dev/null)
    if [ "$done" = true ] && [ "$len" = "$last" ]; then save; return; fi
    last="$len"
    deep_error "$s"
    if [ "$empty" = true ]; then empties=$((empties + 1)); else empties=0; fi
    [ "$empties" -ge 5 ] && die 10 "Deep Research ended without a report (its panel holds only the title); ask again with --deep"
  done
  jsv r "$WAITING_JS"
  [ "$r" = true ] && die 10 "the research plan was never started; ask again with --deep"
  echo "ask-gemini: $(bname) — Deep Research is still running" >&2; exit 9
}

wait_answer() {
  local want s n done len last=-1 begun=$SECONDS elapsed=0 started=false r empty empty_for=0
  want=$(cat "$ST/want")
  while :; do
    # Browser calls can take longer than the pause, so count whichever is more.
    sleep "$POLL"; elapsed=$((elapsed + POLL))
    [ "$elapsed" -ge $((SECONDS - begun)) ] || elapsed=$((SECONDS - begun))
    note_chat_url
    if $DEEP; then
      if ! $started; then jsv r "$START_JS"; [ "$r" = true ] && started=true; fi
      jsv s "$DEEP_STATE_JS"
    else
      jsv s "$STATE_JS"
    fi
    n=$(jq -r '.n' <<<"$s" 2>/dev/null); done=$(jq -r '.done' <<<"$s" 2>/dev/null); len=$(jq -r '.len' <<<"$s" 2>/dev/null)
    if ! $DEEP && [ "${n:-0}" -ge "$want" ] && [ "$(jq -r '.waitingInput // false' <<<"$s" 2>/dev/null)" = true ]; then
      die 12 "Gemini is waiting for your input (permission card); open the chat to approve"
    fi
    # Gemini sometimes stays on "Thinking…" for minutes, then drops the request and puts the
    # prompt back in the box as an unsent draft. Clear it so it does not reach the next tab.
    if ! $DEEP && [ "${n:-0}" -lt "$want" ]; then
      box_text r
      if [ -n "$r" ]; then
        clear_box
        die 3 "Gemini dropped the request after ${elapsed}s and put the prompt back in the box (cleared); ask again in a new call"
      fi
    fi
    if [ "${n:-0}" -ge "$want" ] && [ "$done" = true ] && [ "${len:-0}" -gt 0 ] && [ "$len" = "$last" ]; then
      return 0
    fi
    last="$len"
    if $DEEP; then
      deep_error "$s"
      empty=$(jq -r '.empty' <<<"$s" 2>/dev/null)
      if [ "$empty" = true ]; then empty_for=$((empty_for + POLL)); else empty_for=0; fi
      [ "$empty_for" -ge "$EMPTY_AFTER" ] && die 10 "Deep Research ended without a report (its panel held only the title for ${EMPTY_AFTER}s); ask again in a new call"
    fi
    if $DEEP && ! $started && [ "$done" != true ] && [ "$elapsed" -ge 1200 ]; then
      die 3 "Gemini showed no research plan to start within 1200s"
    fi
    [ "$elapsed" -ge "$TIMEOUT" ] && die 3 "no finished answer after ${TIMEOUT}s"
  done
}

ICONS='thumb_up|thumb_down|content_copy|more_horiz|refresh|share|edit|volume_up|check_circle|check_small|keyboard_arrow_(up|down|right)'
# Gemini's "Copy response" button writes the answer as Markdown; innerText flattens tables.
COPY_JS='(() => {
  window.__askGeminiCopy = "";
  const c = navigator.clipboard;
  c.writeText = async t => { window.__askGeminiCopy = String(t); };
  c.write = async items => { for (const it of items) if (it.types.includes("text/plain")) window.__askGeminiCopy = await (await it.getType("text/plain")).text(); };
  const b = [...document.querySelectorAll("section[data-test-id=model-response]")].pop()?.querySelector("button[aria-label=\"Copy response\"]");
  if (!b) return "no copy button";
  b.click();
  return "clicked";
})()'

copied_answer() {
  local r i
  jsv r "$COPY_JS"
  [ "$r" = clicked ] || return 1
  for i in 1 2 3 4 5; do
    jsv r 'window.__askGeminiCopy || ""'
    [ -n "$r" ] && { printf -v "$1" '%s' "$r"; return 0; }
    sleep 1
  done
  return 1
}

save() {
  local answer sources chat
  if $DEEP; then
    jsv answer 'document.querySelector("[data-testid=side-panel-deep-research-content]")?.innerText || ""'
    jsv sources '[...new Set([...(document.querySelector("[data-testid=side-panel-deep-research-content]")?.querySelectorAll("a[href^=http]") || [])].map(a => a.href).filter(h => !/google\.com$/.test(new URL(h).hostname)))].map(h => "- " + h).join("\n")'
  else
    if ! copied_answer answer; then
      echo "ask-gemini: $(bname) — Copy response gave no Markdown; saving the page text instead (tables lose their layout)" >&2
      jsv answer '([...document.querySelectorAll("section[data-test-id=model-response]")].pop()?.innerText || "").replace(/^Gemini said\s*/, "")'
      answer=$(grep -vxE "[[:space:]]*($ICONS)[[:space:]]*" <<<"$answer")
    fi
    jsv sources '(() => { const r = [...document.querySelectorAll("section[data-test-id=model-response]")].pop(); if (!r) return ""; return [...new Set([...r.querySelectorAll("a[href^=http]")].map(a => a.href).filter(h => !/google\.com$/.test(new URL(h).hostname)))].map(h => "- " + h).join("\n"); })()'
  fi
  [ -n "$answer" ] || die 4 "answer was empty"
  chat=$(cat "$ST/chat_url" 2>/dev/null); [ -n "$chat" ] || jsv chat "location.href"

  mkdir -p "$(dirname "$OUT")" || die 1 "cannot create $(dirname "$OUT")"
  {
    if $DEEP; then echo "# Gemini Deep Research report"; else echo "# Gemini answer"; fi
    echo
    echo "- Chat: $chat"
    echo "- Asked: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "- Browser: $B"
    echo
    echo "## Question"
    echo
    cat "$PROMPT_FILE"
    echo
    echo
    echo "## Answer"
    echo
    echo "$answer"
    if [ -n "$sources" ]; then
      echo
      echo "## Sources"
      echo
      echo "$sources"
    fi
  } > "$OUT"
  exclude_run_folder
  echo "$OUT"
  echo "chat: $chat"

  if [ "${#answer}" -lt 200 ] && grep -qiE "$GEMINI_ERROR|try again" <<<"$answer"; then
    die 5 "Gemini replied with an error or refusal (saved to $OUT); reword as a fuller question and retry once"
  fi
  if grep -q '^Thinking Process:' <<<"$answer"; then
    die 5 "Gemini replied with its internal reasoning instead of an answer (saved to $OUT); ask again in a new chat"
  fi
}

exclude_run_folder() {
  local dir prefix ex
  dir="$(cd "$(dirname "$OUT")" && pwd)"
  prefix=$(git -C "$dir" rev-parse --show-prefix 2>/dev/null) || return 0
  case "$prefix" in .cincaoais/*) ;; *) return 0 ;; esac
  ex=$(cd "$dir" && git rev-parse --path-format=absolute --git-path info/exclude 2>/dev/null) || return 0
  mkdir -p "$(dirname "$ex")"
  grep -qxF '/.cincaoais/' "$ex" 2>/dev/null || echo '/.cincaoais/' >> "$ex"
}

attempt() {
  B="$1"; PAGE=""
  trap close_page EXIT
  local url
  url=$(cat "$ST/chat_url" 2>/dev/null); [ -n "$url" ] || url="${CHAT:-$HOME_URL}"
  if [ -e "$ST/sending" ] || { [ -e "$ST/sent" ] && [ ! -s "$ST/chat_url" ]; }; then
    die 3 "cannot tell whether the question was sent (or its chat link is unknown); check your Gemini chats before asking again"
  fi
  open_page "$url"
  wait_for "$BOX" 30
  if ! wait_for "$SIGNED_IN" 5; then
    if [ "$B" = chrome ]; then
      printf '%s' "Gemini is signed out (run agent-chrome.sh start and sign in to Google)" > "$ST/chrome_why"
    else
      printf '%s' "Gemini is signed out (open gemini.google.com in Orca and sign in to Google)" > "$ST/orca_why"
    fi
    exit 8
  fi
  has "$BOX" || die 2 "prompt box not found; Gemini's page may have changed"
  if [ -n "$COLLECT" ]; then collect; return; fi
  [ -e "$ST/sent" ] || send
  wait_answer
  save
}

check_uncertain_send() {
  local name why
  name=$(bname "$1")
  why=$(cat "$ST/${1}_why" 2>/dev/null)
  if [ -e "$ST/sending" ]; then
    die 3 "$name failed while sending the question (${why:-browser error}), so ask-gemini cannot tell whether it was sent; check your Gemini chats before asking again"
  fi
  if [ -e "$ST/sent" ] && [ ! -s "$ST/chat_url" ]; then
    die 3 "$name failed right after sending the question (${why:-browser error}) before Gemini gave a chat link, so ask-gemini cannot open that chat in another browser; check your Gemini chats before asking again"
  fi
}

rc=6
if [ "$ONLY" != orca ]; then
  rc=0
  if ! command -v chrome-devtools >/dev/null; then
    printf '%s' 'chrome-devtools is not installed (in PowerShell run: npm i -g --prefix "$env:APPDATA\npm" chrome-devtools-mcp)' > "$ST/chrome_why"
    rc=7
  elif ! curl -s --max-time 2 "http://127.0.0.1:$PORT/json/version" >/dev/null; then
    STARTED_CHROME=true
    if ! bash "$CHROME_SH" start >/dev/null 2>"$ST/err"; then
      e=$(errmsg "" | sed 's/^agent-chrome: //')
      printf 'could not start%s' "${e:+ ($e)}" > "$ST/chrome_why"
      rc=7
    fi
  fi
  if [ "$rc" = 0 ]; then
    ( attempt chrome ); rc=$?
  fi
  [ "$rc" = 7 ] && check_uncertain_send chrome
  case "$rc" in 7|8) ;; *) exit "$rc" ;; esac
  stop_started_chrome
  why=$(cat "$ST/chrome_why" 2>/dev/null)
  [ "$ONLY" = chrome ] && die 6 "the agent Chrome — ${why:-browser failed}"
  if [ -e "$ST/sent" ]; then
    echo "ask-gemini: the agent Chrome failed after sending the question (${why:-browser failed}); opening the same chat in Orca's browser to read the answer" >&2
  elif [ "$rc" = 8 ]; then
    echo "ask-gemini: Gemini is signed out in the agent Chrome; trying Orca's browser instead" >&2
  else
    echo "ask-gemini: the agent Chrome failed (${why:-browser failed}); trying Orca's browser instead" >&2
  fi
fi

for t in $(seq 1 "$ORCA_TRIES"); do
  ( attempt orca ); rc=$?
  [ "$rc" = 7 ] || break
  check_uncertain_send orca
  echo "ask-gemini: Orca's browser try $t of $ORCA_TRIES failed ($(cat "$ST/orca_why" 2>/dev/null))" >&2
  [ "$t" -lt "$ORCA_TRIES" ] && sleep 3
done
case "$rc" in 7|8) ;; *) exit "$rc" ;; esac
orca_why=$(cat "$ST/orca_why" 2>/dev/null)
[ "$ONLY" = orca ] && die 6 "Orca's browser — ${orca_why:-browser failed}"
die 6 "both browsers failed — the agent Chrome: $(cat "$ST/chrome_why" 2>/dev/null); Orca's browser: ${orca_why:-browser failed}"

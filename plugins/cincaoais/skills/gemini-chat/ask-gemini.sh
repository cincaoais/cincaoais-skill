#!/usr/bin/env bash
# Ask Gemini chat one question and save the answer as Markdown.
# Runs in Orca's built-in browser. When Orca fails on its own side 5 times (not running, browser error),
# or its Gemini page is signed out, it falls back to the agent Chrome (agent-chrome.sh).
# A prompt is never sent twice: once sent, a retry only reopens the chat and reads the answer.
#
# Usage: ask-gemini.sh [options] <prompt-file> <out.md> [timeout-seconds]
#   --chat <url>     follow up in an existing chat; the chat keeps its mode
#   --task           new chat in Task mode (Task has no thinking level and no Deep Research)
#   --deep           Deep Research in a new chat (default timeout 3600s, else 600s)
#   --no-wait        with --deep: print "chat: <url>" and exit 0 once the prompt is sent; --collect
#                    (or deep-watch.sh) clicks "Start research" when the plan shows
#   --collect <url>  read a Deep Research chat without typing: exit 0 with the report saved, or 9 while
#                    it is still running (clicks "Start research" first if the plan is still waiting)
#   --mode <m>       auto | hydrogen | neon   (new Chat-mode chats default to neon)
#   --thinking <t>   low | medium | high      (new Chat-mode chats default to high)
#   --backend <b>    orca | chrome: use only that browser
# Prints the output path, then "chat: <url>" for follow-ups.
# Exit codes: 0 ok, 1 usage or tool error, 2 a Gemini control was not found or did not respond,
# 3 timed out, 4 empty answer, 5 Gemini replied with an error, refusal or its internal reasoning,
# 6 no usable browser: Orca and the agent Chrome both failed or are signed out,
# 9 (--collect only) Deep Research is still running.
set -uo pipefail

ORCA="${ORCA_CLI_COMMAND:-orca}"
PORT="${GEMINI_CHROME_PORT:-9222}"
export CHROME_DEVTOOLS_SESSION_ID="${CHROME_DEVTOOLS_SESSION_ID:-9e3a1c00-0000-4000-8000-00000000a9e7}"
ORCA_TRIES=5
USAGE="usage: ask-gemini.sh [--chat <url>] [--task] [--deep [--no-wait]] [--collect <url>] [--mode <m>] [--thinking <t>] [--backend orca|chrome] <prompt-file> <out.md> [timeout-seconds]"
HOME_URL="https://gemini.google.com/app"

BOX='div[contenteditable="true"][role="textbox"]'
PICKER='button[data-test-id="bard-mode-menu-button"]'
RESP='section[data-test-id="model-response"]'
QUERY='section[data-test-id="user-query"]'
SIGNED_IN='a[href*="accounts.google.com/SignOutOptions"]'
MENU='[role="menu"]'

die() { echo "ask-gemini: $2" >&2; exit "$1"; }
# The browser itself failed (not Gemini's page): exit 7 so the caller retries or falls back.
bfail() { echo "ask-gemini: [$B] $1" >&2; exit 7; }

CHAT="" TASK=false DEEP=false NO_WAIT=false COLLECT="" MODE="" THINKING="" ONLY=""
while [ $# -gt 0 ]; do
  case "$1" in
    --chat) CHAT="${2:-}"; [ -n "$CHAT" ] || die 1 "--chat needs a chat URL"; shift 2 ;;
    --task) TASK=true; shift ;;
    --deep) DEEP=true; shift ;;
    --no-wait) NO_WAIT=true; shift ;;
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
if $DEEP; then TIMEOUT="${3:-3600}"; POLL=15; else TIMEOUT="${3:-600}"; POLL=5; fi

case "$MODE" in ""|auto|hydrogen|neon) ;; carbon) die 1 "Gemini no longer offers Carbon; use --mode neon" ;; *) die 1 "--mode must be auto, hydrogen or neon" ;; esac
case "$THINKING" in ""|low|medium|high) ;; *) die 1 "--thinking must be low, medium or high" ;; esac
case "$ONLY" in ""|orca|chrome) ;; *) die 1 "--backend must be orca or chrome" ;; esac
case "$CHAT" in ""|https://gemini.google.com/app/*) ;; *) die 1 "--chat must be a https://gemini.google.com/app/... URL" ;; esac
$NO_WAIT && ! $DEEP && die 1 "--no-wait only works with --deep"
if [ -n "$COLLECT" ]; then
  case "$COLLECT" in https://gemini.google.com/app/*) ;; *) die 1 "--collect must be a https://gemini.google.com/app/... URL" ;; esac
  $DEEP || $TASK || [ -n "$CHAT$MODE$THINKING" ] && die 1 "--collect takes no other chat options; it only reads an existing Deep Research chat"
  DEEP=true
fi
$DEEP && [ -n "$CHAT" ] && die 1 "--deep always starts a new chat; follow up on a report in a new chat with the report pasted in"
$TASK && [ -n "$CHAT" ] && die 1 "--task starts a new chat; a follow-up keeps its chat's mode"
$TASK && $DEEP && die 1 "Task mode has no Deep Research"
$TASK && [ -n "$THINKING" ] && die 1 "Task mode has no thinking level"
[ -n "$PROMPT_FILE" ] && [ -n "$OUT" ] || die 1 "$USAGE"
[ -s "$PROMPT_FILE" ] || die 1 "prompt file missing or empty: $PROMPT_FILE"
command -v jq >/dev/null || die 1 "jq is required"

if [ -z "$CHAT" ] && ! $DEEP; then
  [ -n "$MODE" ] || MODE=neon
  $TASK || [ -n "$THINKING" ] || THINKING=high
fi

HERE="$(cd "$(dirname "$0")" && pwd)"
ST="$(mktemp -d)"
[ -z "$COLLECT" ] || echo "$COLLECT" > "$ST/chat_url"
STARTED_CHROME=false
on_exit() {
  rm -rf "$ST"
  if $STARTED_CHROME; then bash "$HERE/agent-chrome.sh" stop >/dev/null; fi
}
trap on_exit EXIT

# ---------------------------------------------------------------- browser layer
# Every page action goes through these functions. B is "orca" or "chrome", PAGE the page id.

q() { jq -Rn --arg s "$1" '$s'; }   # a JavaScript string literal
EL='const el = s => s.startsWith("xpath=") ? document.evaluate(s.slice(6), document, null, 9, null).singleNodeValue : document.querySelector(s);'
errmsg() { jq -r '(.error.code // "") + " " + (.error.message // "")' <<<"$1" 2>/dev/null || head -c 300 <<<"$1"; }
orca_ok() { [ "$(jq -r '.ok' <<<"$1" 2>/dev/null)" = true ]; }

# Evaluate a JavaScript expression and print its value as text; returns 1 when the browser failed.
js_raw() {
  local o
  if [ "$B" = orca ]; then
    o=$("$ORCA" eval --page "$PAGE" --expression "$1" --json 2>&1)
    orca_ok "$o" || { echo "eval failed: $(errmsg "$o")"; return 1; }
    jq -r '.result.result | if type == "string" then . elif . == null then "" else tojson end' <<<"$o"
  else
    o=$(chrome-devtools evaluate_script "() => ($1)" --pageId "$PAGE" --waitForStableDom false --output-format json 2>&1) \
      || { echo "evaluate_script failed: $(head -c 300 <<<"$o")"; return 1; }
    jq -r '.message // empty' <<<"$o" | sed -n '/^```json$/,/^```$/p' | sed '1d;$d' \
      | jq -r 'if type == "string" then . elif . == null then "" else tojson end'
  fi
}
# jsv VAR EXPR: like js_raw, but stores the value in VAR and ends this attempt on a browser failure.
jsv() { local __o; __o=$(js_raw "$2") || bfail "$__o"; printf -v "$1" '%s' "$__o"; }

has() { local r; jsv r "(() => { $EL return String(!!el($(q "$1"))); })()"; [ "$r" = true ]; }
wait_for() { local i; for i in $(seq 1 "$2"); do has "$1" && return 0; sleep 1; done; return 1; }

open_page() {
  local o
  if [ "$B" = orca ]; then
    o=$("$ORCA" tab create --url "$1" --json 2>&1)
    PAGE=$(jq -r '.result.browserPageId // empty' <<<"$o" 2>/dev/null)
    [ -n "$PAGE" ] || bfail "could not open an Orca browser tab: $(errmsg "$o")"
  else
    o=$(chrome-devtools new_page "$1" --background true --output-format json 2>&1)
    PAGE=$(jq -r '.pages[] | select(.selected) | .id' <<<"$o" 2>/dev/null)
    [ -n "$PAGE" ] || bfail "could not open a page in the agent Chrome: $(head -c 300 <<<"$o")"
  fi
}
close_page() {
  [ -n "${PAGE:-}" ] || return 0
  if [ "$B" = orca ]; then "$ORCA" tab close --page "$PAGE" --json >/dev/null 2>&1
  else chrome-devtools close_page "$PAGE" >/dev/null 2>&1; fi
}

# Click the element a CSS or xpath= selector names; returns 1 when it is not on the page.
click() {
  has "$1" || return 1
  if [ "$B" = orca ]; then
    local o; o=$("$ORCA" click --page "$PAGE" --selector "$1" --json 2>&1)
    orca_ok "$o" || bfail "click failed: $(errmsg "$o")"
  else
    local r; jsv r "(() => { $EL el($(q "$1")).click(); return 'true'; })()"
  fi
}

# Press a key with real input events. Enter takes the expected page URL so it cannot land in another chat.
key() {
  if [ "$B" = orca ]; then
    local o
    if [ -n "${2:-}" ]; then o=$("$ORCA" keypress --page "$PAGE" --expect-url "$2" --key "$1" --json 2>&1)
    else o=$("$ORCA" keypress --page "$PAGE" --key "$1" --json 2>&1); fi
    orca_ok "$o" || bfail "key $1 failed: $(errmsg "$o")"
  else
    chrome-devtools press_key "$PAGE" "$1" >/dev/null 2>&1 || bfail "key $1 failed"
  fi
}

# Empty the prompt box. Gemini keeps one unsent draft shared by every tab, and only real
# key presses remove it: page scripts and Orca's clear leave the text in place.
clear_box() {
  if [ "$B" = orca ]; then
    local o; o=$("$ORCA" select-all --page "$PAGE" --selector "$BOX" --json 2>&1)
    orca_ok "$o" || bfail "select-all failed: $(errmsg "$o")"
  else
    local r; jsv r "(() => { $EL el($(q "$BOX")).focus(); return 'true'; })()"
    key Control+A
  fi
  key Backspace
}

fill_box() {
  if [ "$B" = orca ]; then
    local o; o=$("$ORCA" fill --page "$PAGE" --selector "$BOX" --value-stdin --json 2>&1 < "$PROMPT_FILE")
    orca_ok "$o" || bfail "fill failed: $(errmsg "$o")"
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

# ---------------------------------------------------------------- Gemini steps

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
      auto) item='xpath=//*[@role="menuitemradio" and starts-with(normalize-space(.),"Auto")]' ;;
      hydrogen) item='xpath=//*[@role="menuitemradio" and contains(normalize-space(.),"Hydrogen")]' ;;
      neon) item='xpath=//*[@role="menuitemradio" and contains(normalize-space(.),"Neon")]' ;;
    esac
    open_picker
    click "$item" || die 2 "model $MODE not found in the model picker"
    sleep 1; close_menus
  fi
  if [ -n "$THINKING" ]; then
    open_picker
    click 'xpath=//*[@role="menuitem" and contains(normalize-space(.),"Thinking level")]' \
      || die 2 "Thinking level menu not found"
    sleep 1
    click "xpath=//*[@role=\"menuitemradio\" and starts-with(normalize-space(.),\"${THINKING^}\")]" \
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

set_deep() {
  click 'button[aria-label^="Open input menu"]' || die 2 "tools menu button not found"; sleep 1
  click 'xpath=//*[@role="menuitem" and contains(normalize-space(.),"More tools")]' || die 2 "More tools not found in the tools menu"; sleep 1
  click 'xpath=//*[@role="menuitemcheckbox" and contains(normalize-space(.),"Deep research")]' \
    || die 2 "Deep research not found in the tools menu"
  wait_for 'button[aria-label="Deselect Deep research"]' 20 || die 2 "Deep research did not switch on"
  close_menus
}

count() { jsv "$1" "String(document.querySelectorAll($(q "$2")).length)"; }

note_chat_url() {
  [ -s "$ST/chat_url" ] && return 0
  local u; jsv u "location.href"
  case "$u" in https://gemini.google.com/app/*) echo "$u" > "$ST/chat_url" ;; esac
}

send() {
  local n prev=-1 i t u nq before
  if [ -n "$CHAT" ]; then
    # Wait until the earlier turns have loaded, so the new answer is counted correctly.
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
  $DEEP && set_deep
  close_menus

  box_text t
  if [ -n "$t" ]; then
    clear_box; box_text t
    [ -z "$t" ] || die 2 "could not clear old text from the prompt box"
  fi
  fill_box
  # The box must hold exactly the prompt (whitespace aside): no old draft before or after it.
  jsv t "(() => { $EL const n = s => s.replace(/\\s+/g, ' ').trim(), b = n(el($(q "$BOX"))?.innerText || ''), p = n($(jq -Rs . < "$PROMPT_FILE"));
    return b === p || (b.startsWith(p.slice(0, 40)) && b.endsWith(p.slice(-40)) && Math.abs(b.length - p.length) < 20) ? 'ok' : 'box: ' + b.slice(0, 80); })()"
  [ "$t" = ok ] || die 2 "the prompt box does not hold the prompt ($t)"

  count before "$RESP"; echo "$((before + 1))" > "$ST/want"
  count nq "$QUERY"
  jsv u "location.href"
  : > "$ST/sent"   # from here on, never send again
  key Enter "$u"
  for i in $(seq 1 20); do
    sleep 1; count n "$QUERY"
    [ "$n" -gt "$nq" ] && break
  done
  [ "$n" -gt "$nq" ] || die 2 "the prompt did not appear in the chat within 20s"
  note_chat_url
}

STATE_JS='(() => {
  const r = [...document.querySelectorAll("section[data-test-id=model-response]")], last = r[r.length - 1];
  return JSON.stringify({
    n: r.length,
    done: !!last?.querySelector("button[aria-label=\"Copy response\"]") && !document.querySelector("button[aria-label=\"Stop response\"]"),
    len: (last?.innerText || "").length });
})()'
DEEP_STATE_JS='(() => JSON.stringify({
  n: 1,
  done: [...document.querySelectorAll("button")].some(e => /Share & Export/.test(e.innerText)) && !document.querySelector("button[aria-label*=Stop]"),
  len: (document.querySelector("#extended-response-message-content")?.innerText || "").length }))()'
# The "Start research" button stays in the chat, greyed out, after the research starts: skip it then.
START_JS='(() => { const b = [...document.querySelectorAll("button")].find(e => /^Start research$/i.test(e.innerText.trim()) && !e.disabled && e.getAttribute("aria-disabled") !== "true"); if (b) b.click(); return String(!!b); })()'

# --deep --no-wait: hand back the chat URL once the prompt is sent. The plan can take 10+ minutes to
# show, so clicking "Start research" is left to --collect.
print_chat_url() {
  local i chat
  for i in $(seq 1 60); do
    note_chat_url; [ -s "$ST/chat_url" ] && break; sleep 1
  done
  chat=$(cat "$ST/chat_url" 2>/dev/null)
  [ -n "$chat" ] || die 3 "the prompt was sent, but its chat URL is unknown; find it in Gemini's history"
  echo "chat: $chat"
}

# --collect: one look at a running Deep Research chat. Never touches the prompt box.
collect() {
  local i s r done len last=-1
  for i in $(seq 1 10); do
    sleep 3
    jsv s "$DEEP_STATE_JS"
    done=$(jq -r '.done' <<<"$s" 2>/dev/null); len=$(jq -r '.len' <<<"$s" 2>/dev/null)
    if [ "$done" = true ] && [ "${len:-0}" -gt 0 ] && [ "$len" = "$last" ]; then save; return; fi
    last="$len"
    [ "$done" = true ] && continue   # finished: read again to confirm, never click
    jsv r "$START_JS"
    if [ "$r" = true ]; then echo "ask-gemini: the research plan was still waiting; clicked Start research" >&2; exit 9; fi
  done
  echo "ask-gemini: Deep Research is still running" >&2; exit 9
}

wait_answer() {
  local want s n done len last=-1 elapsed=0 started=false r
  want=$(cat "$ST/want")
  while :; do
    sleep "$POLL"; elapsed=$((elapsed + POLL))
    note_chat_url
    if $DEEP; then
      if ! $started; then jsv r "$START_JS"; [ "$r" = true ] && started=true; fi
      jsv s "$DEEP_STATE_JS"
    else
      jsv s "$STATE_JS"
    fi
    n=$(jq -r '.n' <<<"$s" 2>/dev/null); done=$(jq -r '.done' <<<"$s" 2>/dev/null); len=$(jq -r '.len' <<<"$s" 2>/dev/null)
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
    if $DEEP && ! $started && [ "$done" != true ] && [ "$elapsed" -ge 1200 ]; then
      die 3 "Gemini showed no research plan to start within 1200s"
    fi
    [ "$elapsed" -ge "$TIMEOUT" ] && die 3 "no finished answer after ${TIMEOUT}s"
  done
}

ICONS='thumb_up|thumb_down|content_copy|more_horiz|refresh|share|edit|volume_up|check_circle|check_small|keyboard_arrow_(up|down|right)'

save() {
  local answer sources chat
  if $DEEP; then
    jsv answer 'document.querySelector("#extended-response-message-content")?.innerText || ""'
    jsv sources '[...new Set([...document.querySelectorAll("deep-research-immersive-panel a[href^=http]")].map(a => a.href).filter(h => !/google\.com$/.test(new URL(h).hostname)))].map(h => "- " + h).join("\n")'
  else
    jsv answer '([...document.querySelectorAll("section[data-test-id=model-response]")].pop()?.innerText || "").replace(/^Gemini said\s*/, "")'
    jsv sources '(() => { const r = [...document.querySelectorAll("section[data-test-id=model-response]")].pop(); if (!r) return ""; return [...new Set([...r.querySelectorAll("a[href^=http]")].map(a => a.href).filter(h => !/google\.com$/.test(new URL(h).hostname)))].map(h => "- " + h).join("\n"); })()'
    answer=$(grep -vxE "[[:space:]]*($ICONS)[[:space:]]*" <<<"$answer")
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

  if [ "${#answer}" -lt 200 ] && grep -qiE "encountered an error|hard time fulfilling|try again|can't help with that" <<<"$answer"; then
    die 5 "Gemini replied with an error or refusal (saved to $OUT); reword as a fuller question and retry once"
  fi
  if grep -q '^Thinking Process:' <<<"$answer"; then
    die 5 "Gemini replied with its internal reasoning instead of an answer (saved to $OUT); ask again in a new chat"
  fi
}

# Keep the run folder out of git without touching the repo's .gitignore: .git/info/exclude is
# local to this clone and shared by its worktrees.
exclude_run_folder() {
  local dir prefix ex
  dir="$(cd "$(dirname "$OUT")" && pwd)"
  prefix=$(git -C "$dir" rev-parse --show-prefix 2>/dev/null) || return 0
  case "$prefix" in .cincaoais/*) ;; *) return 0 ;; esac
  ex=$(cd "$dir" && git rev-parse --path-format=absolute --git-path info/exclude 2>/dev/null) || return 0
  mkdir -p "$(dirname "$ex")"
  grep -qxF '/.cincaoais/' "$ex" 2>/dev/null || echo '/.cincaoais/' >> "$ex"
}

# One try in one browser. Exits 7 when the browser failed, 8 when Gemini is signed out there.
attempt() {
  B="$1"; PAGE=""
  trap close_page EXIT
  local url
  url=$(cat "$ST/chat_url" 2>/dev/null); [ -n "$url" ] || url="${CHAT:-$HOME_URL}"
  if [ -e "$ST/sent" ] && [ "$url" = "$HOME_URL" ]; then
    die 3 "the prompt may have been sent, but its chat URL is unknown; look in Gemini's history before asking again"
  fi
  open_page "$url"
  wait_for "$BOX" 30
  if ! wait_for "$SIGNED_IN" 5; then
    echo "ask-gemini: [$B] Gemini is signed out in this browser" >&2; exit 8
  fi
  has "$BOX" || die 2 "prompt box not found; Gemini's page may have changed"
  if [ -n "$COLLECT" ]; then collect; return; fi
  [ -e "$ST/sent" ] || send
  if $NO_WAIT; then print_chat_url; return; fi
  wait_answer
  save
}

# ---------------------------------------------------------------- main

rc=6
if [ "$ONLY" != chrome ]; then
  for t in $(seq 1 "$ORCA_TRIES"); do
    ( attempt orca ); rc=$?
    [ "$rc" = 7 ] || break
    echo "ask-gemini: Orca try $t of $ORCA_TRIES failed" >&2
    [ "$t" -lt "$ORCA_TRIES" ] && sleep 3
  done
  case "$rc" in 7|8) ;; *) exit "$rc" ;; esac
  [ "$ONLY" = orca ] && exit 6
  echo "ask-gemini: the Orca browser is not usable; falling back to the agent Chrome" >&2
fi

command -v chrome-devtools >/dev/null || die 6 "fallback needs chrome-devtools: npm i -g chrome-devtools-mcp"
if ! curl -s --max-time 2 "http://127.0.0.1:$PORT/json/version" >/dev/null; then
  STARTED_CHROME=true
  bash "$HERE/agent-chrome.sh" start >/dev/null || die 6 "could not start the agent Chrome"
fi
( attempt chrome ); rc=$?
case "$rc" in
  7) die 6 "the agent Chrome failed too" ;;
  8) die 6 "Gemini is signed out in the agent Chrome; ask the user to sign in (agent-chrome.sh start)" ;;
  *) exit "$rc" ;;
esac

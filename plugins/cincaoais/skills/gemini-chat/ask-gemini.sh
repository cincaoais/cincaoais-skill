#!/usr/bin/env bash
# Ask Gemini chat one question in the agent Chrome and save the answer as Markdown.
# If the agent Chrome is not running, this call starts it and closes it again when done.
# Usage: ask-gemini.sh [--deep] [--chat <url>] [--mode <m>] [--thinking <t>] <prompt-file> <out.md> [timeout-seconds]
#   --deep             run Deep Research in a new chat and save the report (default timeout 3600s, else 600s)
#   --chat <url>       send a follow-up in an existing chat instead of starting a new one
#   --mode <m>         auto | hydrogen | neon | carbon
#   --thinking <t>     low | medium | high
# Prints the output path, then "chat: <url>" for follow-ups.
# Exit codes: 0 ok, 1 usage or tool error, 2 prompt box, mode or Deep Research control not found,
# 3 timed out, 4 empty answer, 5 Gemini replied with an error or refusal, 6 agent Chrome would not start.
set -uo pipefail

PORT="${GEMINI_CHROME_PORT:-9222}"
export CHROME_DEVTOOLS_SESSION_ID="${CHROME_DEVTOOLS_SESSION_ID:-9e3a1c00-0000-4000-8000-00000000a9e7}"
USAGE="usage: ask-gemini.sh [--deep] [--chat <url>] [--mode <m>] [--thinking <t>] <prompt-file> <out.md> [timeout-seconds]"
DEEP=false
CHAT=""
MODE=""
THINKING=""
die() { echo "ask-gemini: $2" >&2; exit "$1"; }
while [ $# -gt 0 ]; do
  case "$1" in
    --deep) DEEP=true; shift ;;
    --chat) CHAT="${2:-}"; [ -n "$CHAT" ] || die 1 "--chat needs a chat URL"; shift 2 ;;
    --mode) MODE="${2:-}"; shift 2 ;;
    --thinking) THINKING="${2:-}"; shift 2 ;;
    --*) die 1 "$USAGE" ;;
    *) break ;;
  esac
done
PROMPT_FILE="${1:-}"
OUT="${2:-}"
if $DEEP; then TIMEOUT="${3:-3600}"; POLL=15; else TIMEOUT="${3:-600}"; POLL=5; fi
BOX='div[contenteditable="true"][role="textbox"]'
PICKER='button[aria-label^="Open mode picker"]'
RADIO='gem-menu-item[role=menuitemradio]'

case "$MODE" in ""|auto|hydrogen|neon|carbon) ;; *) die 1 "--mode must be auto, hydrogen, neon or carbon" ;; esac
case "$THINKING" in ""|low|medium|high) ;; *) die 1 "--thinking must be low, medium or high" ;; esac
case "$CHAT" in ""|https://gemini.google.com/app/*) ;; *) die 1 "--chat must be a https://gemini.google.com/app/... URL" ;; esac
$DEEP && [ -n "$CHAT" ] && die 1 "--deep always starts a new chat; follow up on a report in a new chat with the report pasted in"

[ -n "$PROMPT_FILE" ] && [ -n "$OUT" ] || die 1 "$USAGE"
[ -s "$PROMPT_FILE" ] || die 1 "prompt file missing or empty: $PROMPT_FILE"
command -v jq >/dev/null || die 1 "jq is required"
command -v chrome-devtools >/dev/null || die 1 "chrome-devtools is required: npm i -g chrome-devtools-mcp"

# Start the agent Chrome when it is not running, and close it again on exit if this call started it.
HERE="$(cd "$(dirname "$0")" && pwd)"
PAGE=""
STARTED_CHROME=false
cleanup() {
  [ -n "$PAGE" ] && chrome-devtools close_page "$PAGE" >/dev/null 2>&1
  $STARTED_CHROME && bash "$HERE/agent-chrome.sh" stop >/dev/null
}
trap cleanup EXIT
if ! curl -s --max-time 2 "http://127.0.0.1:$PORT/json/version" >/dev/null; then
  STARTED_CHROME=true
  bash "$HERE/agent-chrome.sh" start >/dev/null || die 6 "could not start the agent Chrome"
fi

# Run a function in the page and print what it returned, as a plain string.
js() {
  chrome-devtools evaluate_script "$1" --pageId "$PAGE" --waitForStableDom false --output-format json 2>/dev/null \
    | jq -r '.message // empty' | sed -n '/^```json$/,/^```$/p' | sed '1d;$d' | jq -r '.'
}

# Click the first button or menu item whose text matches a regex; prints true or false.
click_text() {
  js "() => { const b = [...document.querySelectorAll('$1')].find(e => $2.test((e.innerText || '').trim())); if (b) b.click(); return !!b; }"
}

# Pick a radio item in the mode picker whose text matches a regex; prints true or false.
pick() {
  js "() => { const p = document.querySelector('$PICKER'); if (p.getAttribute('aria-expanded') !== 'true') p.click(); return true; }" >/dev/null
  sleep 1
  click_text "$RADIO" "$1"
  sleep 1
}

PAGE=$(chrome-devtools new_page "${CHAT:-https://gemini.google.com/app}" --background true --output-format json 2>/dev/null \
  | jq -r '.pages[] | select(.selected) | .id')
[ -n "$PAGE" ] || die 1 "could not open a page in the agent Chrome"

for _ in $(seq 1 20); do
  [ "$(js "() => !!document.querySelector('$BOX')")" = "true" ] && break
  sleep 1
done
[ "$(js "() => !!document.querySelector('$BOX')")" = "true" ] \
  || die 2 "prompt box not found; Gemini's page may have changed or need sign-in"

if [ -n "$CHAT" ]; then
  # Wait until the earlier turns have loaded, so the new answer is counted correctly.
  PREV=-1
  for _ in $(seq 1 30); do
    sleep 1
    N=$(js "() => document.querySelectorAll('model-response').length")
    [ "${N:-0}" -gt 0 ] && [ "$N" = "$PREV" ] && break
    PREV="$N"
  done
  [ "${N:-0}" -gt 0 ] || die 2 "chat did not load: $CHAT"
fi

if [ -n "$MODE$THINKING" ]; then
  for _ in $(seq 1 20); do
    [ "$(js "() => !!document.querySelector('$PICKER')")" = "true" ] && break
    sleep 1
  done
  [ "$(js "() => !!document.querySelector('$PICKER')")" = "true" ] || die 2 "mode picker not found"
fi
if [ -n "$MODE" ]; then
  case "$MODE" in auto) RE='/^Auto/' ;; *) RE="/${MODE^}/" ;; esac
  [ "$(pick "$RE")" = "true" ] || die 2 "mode $MODE not found in the mode picker"
fi
if [ -n "$THINKING" ]; then
  [ "$(pick "/^${THINKING^}/")" = "true" ] || die 2 "thinking level $THINKING not found in the mode picker"
fi
if [ -n "$MODE$THINKING" ]; then
  js "() => { const p = document.querySelector('$PICKER'); if (p.getAttribute('aria-expanded') !== 'true') p.click(); return true; }" >/dev/null
  sleep 1
  CHECKED=$(js "() => [...document.querySelectorAll('$RADIO')].filter(e => e.getAttribute('aria-checked') === 'true').map(e => e.innerText.trim().replace(/\\s+/g, ' ')).join(' | ')")
  chrome-devtools press_key "$PAGE" Escape >/dev/null 2>&1
  [ -z "$MODE" ] || grep -qi "${MODE}" <<<"$CHECKED" || die 2 "mode $MODE did not switch on (checked: $CHECKED)"
  [ -z "$THINKING" ] || grep -qi "^${THINKING}\| ${THINKING}" <<<"$CHECKED" || die 2 "thinking $THINKING did not switch on (checked: $CHECKED)"
fi

if $DEEP; then
  MENU='.cdk-overlay-container button, .cdk-overlay-container [role^=menuitem]'
  js "() => { document.querySelector('button[aria-label=\"Upload & tools\"]').click(); return true; }" >/dev/null
  sleep 1
  click_text "$MENU" '/More tools/' >/dev/null
  sleep 1
  [ "$(click_text "$MENU" '/^Deep research/i')" = "true" ] || die 2 "Deep research tool not found in the tools menu"
  ON=false
  for _ in $(seq 1 20); do
    sleep 1
    [ "$(js "() => !!document.querySelector('button[aria-label=\"Deselect Deep research\"]')")" = "true" ] && { ON=true; break; }
  done
  $ON || die 2 "Deep research did not switch on"
fi

BEFORE=$(js "() => document.querySelectorAll('model-response').length")
Q=$(jq -Rs . < "$PROMPT_FILE")
TYPED=$(js "() => { const b = document.querySelector('$BOX'); b.focus(); document.execCommand('insertText', false, $Q); return b.innerText.trim().length; }")
[ "${TYPED:-0}" -gt 0 ] || die 2 "could not type into the prompt box"
chrome-devtools press_key "$PAGE" Enter >/dev/null 2>&1 || die 1 "could not send the prompt"

if $DEEP; then
  STARTED=false
  for _ in $(seq 1 36); do
    sleep 5
    [ "$(click_text 'button' '/^Start research$/i')" = "true" ] && { STARTED=true; break; }
  done
  $STARTED || die 3 "Gemini showed no research plan to start within 180s"
fi

if $DEEP; then
  STATE='() => JSON.stringify({done: [...document.querySelectorAll("button")].some(e => /Share & Export/.test(e.innerText)) && !document.querySelector("button[aria-label*=Stop]"), len: (document.querySelector("#extended-response-message-content")?.innerText || "").length})'
else
  STATE='() => JSON.stringify({done: document.querySelectorAll("model-response").length > '"${BEFORE:-0}"' && !document.querySelector("button[aria-label*=Stop]"), len: ([...document.querySelectorAll("model-response")].pop()?.innerText || "").length})'
fi
LAST_LEN=-1
ELAPSED=0
while :; do
  sleep "$POLL"
  ELAPSED=$((ELAPSED + POLL))
  S=$(js "$STATE")
  DONE=$(jq -r '.done' <<<"$S" 2>/dev/null)
  LEN=$(jq -r '.len' <<<"$S" 2>/dev/null)
  if [ "$DONE" = "true" ] && [ "${LEN:-0}" -gt 0 ] && [ "$LEN" = "$LAST_LEN" ]; then
    break
  fi
  LAST_LEN="$LEN"
  [ "$ELAPSED" -ge "$TIMEOUT" ] && die 3 "no finished answer after ${TIMEOUT}s"
done

if $DEEP; then
  ANSWER=$(js '() => document.querySelector("#extended-response-message-content").innerText')
  SOURCES=$(js '() => [...new Set([...document.querySelectorAll("deep-research-immersive-panel a[href^=http]")].map(a => a.href).filter(h => !/google\.com/.test(new URL(h).hostname)))].map(h => "- " + h).join("\n")')
else
  ANSWER=$(js '() => [...document.querySelectorAll("model-response")].pop().innerText.replace(/^Gemini said\s*/, "")')
  SOURCES=""
fi
[ -n "$ANSWER" ] || die 4 "answer was empty"
CHAT_URL=$(js '() => location.href')

mkdir -p "$(dirname "$OUT")"
{
  if $DEEP; then echo "# Gemini Deep Research report"; else echo "# Gemini answer"; fi
  echo
  echo "- Chat: $CHAT_URL"
  echo "- Asked: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo
  echo "## Question"
  echo
  cat "$PROMPT_FILE"
  echo
  echo "## Answer"
  echo
  echo "$ANSWER"
  if [ -n "$SOURCES" ]; then
    echo
    echo "## Sources"
    echo
    echo "$SOURCES"
  fi
} > "$OUT"
echo "$OUT"
echo "chat: $CHAT_URL"

if [ "${#ANSWER}" -lt 200 ] && grep -qiE "encountered an error|hard time fulfilling|try again|can't help with that" <<<"$ANSWER"; then
  die 5 "Gemini replied with an error or refusal (saved to $OUT); reword as a fuller question and retry once"
fi
if grep -q '^Thinking Process:' <<<"$ANSWER"; then
  die 5 "Gemini replied with its internal reasoning instead of an answer (saved to $OUT); ask again in a new chat"
fi

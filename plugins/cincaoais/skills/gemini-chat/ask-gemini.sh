#!/usr/bin/env bash
# Ask Gemini chat one question in the agent Chrome and save the answer as Markdown.
# Start the agent Chrome first: agent-chrome.sh start
# Usage: ask-gemini.sh [--deep] <prompt-file> <out.md> [timeout-seconds]
#   --deep  run Deep Research and save the report (default timeout 3600s, else 600s)
# Exit codes: 0 ok, 1 usage or tool error, 2 prompt box or Deep Research control not found,
# 3 timed out, 4 empty answer, 5 Gemini replied with an error or refusal, 6 agent Chrome not running.
set -uo pipefail

PORT="${GEMINI_CHROME_PORT:-9222}"
export CHROME_DEVTOOLS_SESSION_ID="${CHROME_DEVTOOLS_SESSION_ID:-9e3a1c00-0000-4000-8000-00000000a9e7}"
DEEP=false
[ "${1:-}" = "--deep" ] && { DEEP=true; shift; }
PROMPT_FILE="${1:-}"
OUT="${2:-}"
if $DEEP; then TIMEOUT="${3:-3600}"; POLL=15; else TIMEOUT="${3:-600}"; POLL=5; fi
BOX='div[contenteditable="true"][role="textbox"]'

die() { echo "ask-gemini: $2" >&2; exit "$1"; }

[ -n "$PROMPT_FILE" ] && [ -n "$OUT" ] || die 1 "usage: ask-gemini.sh [--deep] <prompt-file> <out.md> [timeout-seconds]"
[ -s "$PROMPT_FILE" ] || die 1 "prompt file missing or empty: $PROMPT_FILE"
command -v jq >/dev/null || die 1 "jq is required"
command -v chrome-devtools >/dev/null || die 1 "chrome-devtools is required: npm i -g chrome-devtools-mcp"
curl -s --max-time 2 "http://127.0.0.1:$PORT/json/version" >/dev/null \
  || die 6 "agent Chrome is not running; run agent-chrome.sh start"

# Run a function in the page and print what it returned, as a plain string.
js() {
  chrome-devtools evaluate_script "$1" --pageId "$PAGE" --waitForStableDom false --output-format json 2>/dev/null \
    | jq -r '.message // empty' | sed -n '/^```json$/,/^```$/p' | sed '1d;$d' | jq -r '.'
}

# Click the first button or menu item whose text matches a regex; prints true or false.
click_text() {
  js "() => { const b = [...document.querySelectorAll('$1')].find(e => $2.test((e.innerText || '').trim())); if (b) b.click(); return !!b; }"
}

PAGE=$(chrome-devtools new_page "https://gemini.google.com/app" --background true --output-format json 2>/dev/null \
  | jq -r '.pages[] | select(.selected) | .id')
[ -n "$PAGE" ] || die 1 "could not open a page in the agent Chrome"
trap 'chrome-devtools close_page "$PAGE" >/dev/null 2>&1' EXIT

for _ in $(seq 1 20); do
  [ "$(js "() => !!document.querySelector('$BOX')")" = "true" ] && break
  sleep 1
done
[ "$(js "() => !!document.querySelector('$BOX')")" = "true" ] \
  || die 2 "prompt box not found; Gemini's page may have changed or need sign-in"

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

if [ "${#ANSWER}" -lt 200 ] && grep -qiE "encountered an error|hard time fulfilling|try again|can't help with that" <<<"$ANSWER"; then
  die 5 "Gemini replied with an error or refusal (saved to $OUT); reword as a fuller question and retry once"
fi

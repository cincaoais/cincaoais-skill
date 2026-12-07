#!/usr/bin/env bash
# Ask Gemini chat one question in Orca's built-in browser and save the answer as Markdown.
# Usage: ask-gemini.sh <prompt-file> <out.md> [timeout-seconds]
# Exit codes: 0 ok, 1 usage or Orca error, 2 prompt box not found, 3 timed out, 4 empty answer,
# 5 Gemini replied with an error or refusal.
set -uo pipefail

ORCA="${ORCA_CLI_COMMAND:-orca}"
PROMPT_FILE="${1:-}"
OUT="${2:-}"
TIMEOUT="${3:-600}"
POLL=5
BOX='div[contenteditable="true"][role="textbox"]'

die() { echo "ask-gemini: $2" >&2; exit "$1"; }

[ -n "$PROMPT_FILE" ] && [ -n "$OUT" ] || die 1 "usage: ask-gemini.sh <prompt-file> <out.md> [timeout-seconds]"
[ -s "$PROMPT_FILE" ] || die 1 "prompt file missing or empty: $PROMPT_FILE"
command -v jq >/dev/null || die 1 "jq is required"

PAGE=$("$ORCA" tab create --url https://gemini.google.com/app --json | jq -r '.result.browserPageId // empty')
[ -n "$PAGE" ] || die 1 "could not open a browser tab (is Orca running? run this inside an Orca worktree)"
trap '"$ORCA" tab close --page "$PAGE" --json >/dev/null 2>&1' EXIT

js() {
  "$ORCA" eval --page "$PAGE" --expression "$1" --json | jq -r '.result.result // empty'
}

"$ORCA" wait --page "$PAGE" --load load --json >/dev/null
"$ORCA" wait --page "$PAGE" --selector "$BOX" --json >/dev/null 2>&1 \
  || die 2 "prompt box not found; Gemini's page may have changed or need sign-in"

URL=$(js 'location.href')
BEFORE=$(js "document.querySelectorAll('model-response').length")

"$ORCA" fill --page "$PAGE" --selector "$BOX" --value-stdin --json < "$PROMPT_FILE" \
  | jq -e '.ok' >/dev/null || die 2 "could not type into the prompt box"
"$ORCA" keypress --page "$PAGE" --expect-url "$URL" --key Enter --json \
  | jq -e '.ok' >/dev/null || die 1 "could not send the prompt"

STATE='JSON.stringify({n: document.querySelectorAll("model-response").length, busy: !!document.querySelector("button[aria-label*=Stop]"), len: ([...document.querySelectorAll("model-response")].pop()?.innerText || "").length})'
LAST_LEN=-1
ELAPSED=0
while :; do
  sleep "$POLL"
  ELAPSED=$((ELAPSED + POLL))
  S=$(js "$STATE")
  N=$(jq -r '.n' <<<"$S" 2>/dev/null)
  BUSY=$(jq -r '.busy' <<<"$S" 2>/dev/null)
  LEN=$(jq -r '.len' <<<"$S" 2>/dev/null)
  if [ "${N:-0}" -gt "$BEFORE" ] && [ "$BUSY" = "false" ] && [ "${LEN:-0}" -gt 0 ] && [ "$LEN" = "$LAST_LEN" ]; then
    break
  fi
  LAST_LEN="$LEN"
  [ "$ELAPSED" -ge "$TIMEOUT" ] && die 3 "no finished answer after ${TIMEOUT}s"
done

ANSWER=$(js '[...document.querySelectorAll("model-response")].pop().innerText.replace(/^Gemini said\s*/, "")')
[ -n "$ANSWER" ] || die 4 "answer was empty"
CHAT_URL=$(js 'location.href')

mkdir -p "$(dirname "$OUT")"
{
  echo "# Gemini answer"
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
} > "$OUT"
echo "$OUT"

if [ "${#ANSWER}" -lt 200 ] && grep -qiE "encountered an error|hard time fulfilling|try again|can't help with that" <<<"$ANSWER"; then
  die 5 "Gemini replied with an error or refusal (saved to $OUT); reword as a fuller question and retry once"
fi

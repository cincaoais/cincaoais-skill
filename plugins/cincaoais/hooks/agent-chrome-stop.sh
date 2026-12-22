#!/usr/bin/env bash
set -uo pipefail
input=$(cat)
PROFILE="${GEMINI_CHROME_PROFILE:-$HOME/.gemini-agent-chrome}"
[ -e "$PROFILE/lockfile" ] || exit 0
# A running ask-gemini call needs this Chrome, and its worker closes it afterwards.
lock_pid=$(cat "${GEMINI_LOCK_DIR:-${TMPDIR:-/tmp}/ask-gemini.lock}/pid" 2>/dev/null)
[[ "$lock_pid" =~ ^[1-9][0-9]*$ ]] && grep -qa ask-gemini "/proc/$lock_pid/cmdline" 2>/dev/null && exit 0
CHROME_SH="$(cd "$(dirname "$0")/.." && pwd)/skills/gemini-chat/agent-chrome.sh"
status=$(bash "$CHROME_SH" status 2>/dev/null) || exit 0
# Another session's Chrome may be in use, so only the session that started it is told to stop it.
owner=$(cat "$PROFILE/agent-owner" 2>/dev/null)
if { [ -n "$owner" ] && ! grep -qF "\"$owner\"" <<<"$input"; } \
  || grep -Eq '"stop_hook_active"[[:space:]]*:[[:space:]]*true' <<<"$input"; then
  printf '{"systemMessage": "Warning: the agent Chrome is still %s with the user'"'"'s Google sign-in and an open debug port. Run: bash \\"%s\\" stop"}\n' "$status" "$CHROME_SH"
  exit 0
fi
echo "The agent Chrome is still $status. It holds the user's Google sign-in and an open debug port, so it must not stay open. Run: bash \"$CHROME_SH\" stop. If that exits 1, tell the user which processes or port remain." >&2
exit 2

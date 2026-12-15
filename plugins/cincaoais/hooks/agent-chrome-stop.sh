#!/usr/bin/env bash
set -uo pipefail
input=$(cat)
[ -e "${GEMINI_CHROME_PROFILE:-$HOME/.gemini-agent-chrome}/lockfile" ] || exit 0
CHROME_SH="$(cd "$(dirname "$0")/.." && pwd)/skills/gemini-chat/agent-chrome.sh"
status=$(bash "$CHROME_SH" status 2>/dev/null) || exit 0
if grep -Eq '"stop_hook_active"[[:space:]]*:[[:space:]]*true' <<<"$input"; then
  printf '{"systemMessage": "Warning: the agent Chrome is still %s with the user'"'"'s Google sign-in and an open debug port. Run: bash \\"%s\\" stop"}\n' "$status" "$CHROME_SH"
  exit 0
fi
echo "The agent Chrome is still $status. It holds the user's Google sign-in and an open debug port, so it must not stay open. Run: bash \"$CHROME_SH\" stop. If that exits 1, tell the user which processes or port remain." >&2
exit 2

#!/usr/bin/env bash
# Start or stop the agent Chrome: a separate Chrome profile with a debugging port on 127.0.0.1,
# open only while research runs.
# Usage: agent-chrome.sh start | stop | status
set -uo pipefail

PORT="${GEMINI_CHROME_PORT:-9222}"
PROFILE="${GEMINI_CHROME_PROFILE:-$HOME/.gemini-agent-chrome}"
CHROME="${GEMINI_CHROME_EXE:-/c/Program Files/Google/Chrome/Application/chrome.exe}"
export CHROME_DEVTOOLS_SESSION_ID="${CHROME_DEVTOOLS_SESSION_ID:-9e3a1c00-0000-4000-8000-00000000a9e7}"

up() { curl -s --max-time 2 "http://127.0.0.1:$PORT/json/version" >/dev/null; }

case "${1:-}" in
  start)
    if ! up; then
      [ -x "$CHROME" ] || { echo "agent-chrome: Chrome not found at $CHROME" >&2; exit 1; }
      mkdir -p "$PROFILE"
      "$CHROME" --user-data-dir="$(cygpath -w "$PROFILE")" --remote-debugging-port="$PORT" \
        --no-first-run --no-default-browser-check https://gemini.google.com/app >/dev/null 2>&1 &
      for _ in $(seq 1 30); do up && break; sleep 1; done
      up || { echo "agent-chrome: Chrome did not open port $PORT" >&2; exit 1; }
    fi
    chrome-devtools start --browserUrl "http://127.0.0.1:$PORT" --no-usage-statistics --no-performance-crux >/dev/null 2>&1 \
      || { echo "agent-chrome: chrome-devtools could not connect" >&2; exit 1; }
    echo "agent Chrome running on 127.0.0.1:$PORT"
    ;;
  stop)
    chrome-devtools stop >/dev/null 2>&1
    WIN_PROFILE="$(cygpath -w "$PROFILE")"
    powershell -NoProfile -Command "Get-CimInstance Win32_Process -Filter \"Name='chrome.exe'\" | Where-Object { \$_.CommandLine -and \$_.CommandLine.Contains('--user-data-dir=$WIN_PROFILE') } | ForEach-Object { Stop-Process -Id \$_.ProcessId -Force -ErrorAction SilentlyContinue }"
    sleep 1
    if up; then echo "agent-chrome: port $PORT still open" >&2; exit 1; fi
    echo "agent Chrome stopped"
    ;;
  status)
    if up; then echo "running on 127.0.0.1:$PORT"; else echo "stopped"; exit 1; fi
    ;;
  *)
    echo "usage: agent-chrome.sh start | stop | status" >&2; exit 1
    ;;
esac

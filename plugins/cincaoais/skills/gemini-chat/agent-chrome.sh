#!/usr/bin/env bash
# Start or stop the agent Chrome: the fallback browser for ask-gemini.sh when Orca's browser fails.
# A separate Chrome profile with a debugging port on 127.0.0.1, open only while it is needed.
# stop closes Chrome the way closing its window does, forces it only after 15s, stops the
# chrome-devtools daemon, and exits 1 if any of their processes or the port remain.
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
      # A forced stop leaves the profile marked as crashed, and Chrome then offers to restore old tabs.
      PREFS="$PROFILE/Default/Preferences"
      if [ -s "$PREFS" ] && jq -e . "$PREFS" >/dev/null 2>&1; then
        jq -c '.profile.exit_type = "Normal" | .profile.exited_cleanly = true' "$PREFS" > "$PREFS.tmp" && mv "$PREFS.tmp" "$PREFS"
      fi
      "$CHROME" --user-data-dir="$(cygpath -w "$PROFILE")" --remote-debugging-port="$PORT" \
        --no-first-run --no-default-browser-check --hide-crash-restore-bubble \
        --disable-backgrounding-occluded-windows --disable-renderer-backgrounding \
        --disable-background-timer-throttling \
        https://gemini.google.com/app >/dev/null 2>&1 &
      for _ in $(seq 1 30); do up && break; sleep 1; done
      up || { echo "agent-chrome: Chrome did not open port $PORT" >&2; exit 1; }
    fi
    chrome-devtools start --browserUrl "http://127.0.0.1:$PORT" --no-usage-statistics --no-performance-crux >/dev/null 2>&1 \
      || { echo "agent-chrome: chrome-devtools could not connect" >&2; exit 1; }
    echo "agent Chrome running on 127.0.0.1:$PORT"
    ;;
  stop)
    # Close the signed-in agent Chrome and its chrome-devtools daemon, then prove nothing is left.
    chrome-devtools stop >/dev/null 2>&1
    export AGENT_PROFILE="$(cygpath -w "$PROFILE")" AGENT_PORT="$PORT"
    LEFT=$(powershell -NoProfile -Command '
      function Get-Agent {
        Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -and (
          ($_.Name -eq "chrome.exe" -and $_.CommandLine.Contains($env:AGENT_PROFILE)) -or
          ($_.Name -eq "node.exe" -and $_.CommandLine.Contains("chrome-devtools-mcp") -and
            $_.CommandLine.Contains("--browser-url=http://127.0.0.1:" + $env:AGENT_PORT))) }
      }
      Get-Agent | Where-Object { $_.Name -eq "chrome.exe" -and $_.CommandLine -notmatch "--type=" } |
        ForEach-Object { taskkill /PID $_.ProcessId *> $null }
      for ($i = 0; $i -lt 15 -and (Get-Agent | Where-Object { $_.Name -eq "chrome.exe" }); $i++) { Start-Sleep -Seconds 1 }
      Get-Agent | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
      Start-Sleep -Seconds 1
      Get-Agent | ForEach-Object { "$($_.ProcessId) $($_.Name)" }
    ')
    if [ -n "$LEFT" ]; then echo "agent-chrome: processes still running: $LEFT" >&2; exit 1; fi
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

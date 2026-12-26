#!/usr/bin/env bash
set -uo pipefail
input=$(cat)
case "$input" in *worker-start*) ;; *) exit 0 ;; esac
cmd=$(jq -r '.tool_input.command // ""' <<<"$input" 2>/dev/null) || cmd="$input"
ps=$(jq -r 'if .tool_name == "PowerShell" then 1 else 0 end' <<<"$input" 2>/dev/null) || ps=0
problems=""
while IFS= read -r line; do
  read -ra w <<<"$line"
  n=${#w[@]} i=-1
  exe="${w[0]:-}"
  case "$exe" in '$'*) ;; *) case "${exe##*[/\\]}" in orca|orca.exe|orca.cmd) ;; *) continue ;; esac ;; esac
  for ((k = 1; k < n - 1; k++)); do
    if [ "${w[k]}" = orchestration ] && [ "${w[k+1]}" = worker-start ]; then i=$k; break; fi
  done
  [ "$i" -ge 1 ] || continue
  agent="" model=0 spec=0 help=0
  for ((k = i + 2; k < n; k++)); do
    case "${w[k]}" in
      --help|-h) help=1 ;;
      --agent) agent="${w[k+1]:-}" ;;
      --agent=*) agent="${w[k]#--agent=}" ;;
      --model|--model=*) model=1 ;;
      --spec-file|--spec-file=*|--task|--task=*) spec=1 ;;
    esac
  done
  [ "$help" = 1 ] && continue
  if [ "$agent" = antigravity ] && [ "$model" = 0 ]; then
    problems+="orca worker-start with --agent antigravity needs --model <id>: Antigravity's default model may sit in the wrong quota bucket. Run 'agy models' and pass one of its ids, such as --model gemini-4-neon-high for a reviewer."$'\n'
  fi
  if [ "$spec" = 0 ]; then
    problems+="orca worker-start needs --spec-file <path>: write the spec (goal, out of scope, target, change, files owned, acceptance) to a file and pass the file instead of --spec text."$'\n'
  fi
done < <(printf '%s' "$cmd" | awk -v ps="$ps" -f "$(dirname "$0")/segments.awk")
[ -z "$problems" ] && exit 0
printf '%s' "$problems" >&2
exit 2

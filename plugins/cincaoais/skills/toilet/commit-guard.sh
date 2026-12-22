#!/usr/bin/env bash
set -uo pipefail
input=$(cat)
case "$input" in *commit*) ;; *) exit 0 ;; esac
cmd=$(jq -r '.tool_input.command // ""' <<<"$input" 2>/dev/null) || cmd="$input"
ps=$(jq -r 'if .tool_name == "PowerShell" then 1 else 0 end' <<<"$input" 2>/dev/null) || ps=0
dir=$(jq -r '.cwd // ""' <<<"$input" 2>/dev/null)
[ -n "$dir" ] && [ -d "$dir" ] || dir=$PWD
SEGMENTS="$(cd "$(dirname "$0")/../../hooks" && pwd)/segments.awk"
resolve() {
  local t="${2//$'\001'/ }"
  case "$t" in "~"*) t="$HOME${t#\~}" ;; esac
  case "$t" in /*|[A-Za-z]:*) printf '%s' "$t" ;; *) printf '%s/%s' "$1" "$t" ;; esac
}
problems=""
check() {
  local root branch wt start
  root=$(git -C "$1" rev-parse --show-toplevel 2>/dev/null) || return 0
  branch=$(git -C "$root" branch --show-current 2>/dev/null)
  if [ -e "$root/.toilet/active" ]; then
    [ "$branch" = toilet-audit ] && return 0
    problems+="A toilet run at high or max is active ($root/.toilet/active exists), so commits go only on branch toilet-audit, never on '${branch:-a detached HEAD}'. Run 'git switch toilet-audit' (or 'git switch -c toilet-audit' if it does not exist yet), then commit. Toilet step 13 deletes .toilet/active when the run ends; if no toilet run is going on, the marker is stale, so delete it."$'\n'
    return 0
  fi
  while IFS= read -r wt; do
    [ -e "$wt/.toilet/active" ] || continue
    start=$(head -n 1 "$wt/.toilet/active" | tr -d '\r')
    [ -n "$start" ] && [ "$branch" = "$start" ] || continue
    problems+="A toilet run at high or max is active in $wt and started from branch '$start', so no worktree of this repo may commit on '$start'. Commit on a branch of your own; the run merges it into toilet-audit. If no toilet run is going on, the marker is stale, so delete $wt/.toilet/active."$'\n'
  done < <(git -C "$root" worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p')
}
while IFS= read -r line; do
  read -ra w <<<"$line"
  n=${#w[@]}
  [ "$n" -gt 0 ] || continue
  case "${w[0]##*[/\\]}" in
    cd|pushd|Set-Location|sl)
      k=1; while [[ "${w[k]:-}" == -?* ]]; do k=$((k + 1)); done
      dir=$(resolve "$dir" "${w[k]:-$HOME}"); continue ;;
    git|git.exe) ;;
    *) continue ;;
  esac
  gdir=$dir k=1 repo=""
  while [ "$k" -lt "$n" ]; do
    case "${w[k]}" in
      -C) gdir=$(resolve "$gdir" "${w[k+1]:-.}"); k=$((k + 2)) ;;
      --git-dir) repo=$(resolve "$gdir" "${w[k+1]:-.}"); k=$((k + 2)) ;;
      --git-dir=*) repo=$(resolve "$gdir" "${w[k]#*=}"); k=$((k + 1)) ;;
      -c|--work-tree|--namespace|--config-env) k=$((k + 2)) ;;
      -*) k=$((k + 1)) ;;
      *) break ;;
    esac
  done
  [ "${w[k]:-}" = commit ] || continue
  case " ${w[*]:k} " in *" --help "*|*" -h "*) continue ;; esac
  repo=${repo%[/\\]}
  case "$repo" in *[/\\].git) gdir=${repo%[/\\].git} ;; esac
  check "$gdir"
done < <(printf '%s' "$cmd" | awk -v ps="$ps" -f "$SEGMENTS")
[ -z "$problems" ] && exit 0
printf '%s' "$problems" | sort -u >&2
exit 2

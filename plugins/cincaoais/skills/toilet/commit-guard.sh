#!/usr/bin/env bash
set -uo pipefail
input=$(cat)
case "$input" in *commit*) ;; *) exit 0 ;; esac
cmd=$(jq -r '.tool_input.command // ""' <<<"$input" 2>/dev/null) || cmd="$input"
dir=$(jq -r '.cwd // ""' <<<"$input" 2>/dev/null)
[ -n "$dir" ] && [ -d "$dir" ] || dir=.
grep -Eq '(^|[^[:alnum:]_-])git([[:space:]][^;&|]*)?[[:space:]]commit([[:space:]]|$)' <<<"$cmd" || exit 0
root=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || exit 0
[ -e "$root/.toilet/active" ] || exit 0
branch=$(git -C "$root" branch --show-current 2>/dev/null)
[ "$branch" = toilet-audit ] && exit 0
echo "A toilet run at high or max is active ($root/.toilet/active exists), so commits go only on branch toilet-audit, never on '${branch:-a detached HEAD}'. Run 'git switch toilet-audit' (or 'git switch -c toilet-audit' if it does not exist yet), then commit. Toilet step 13 deletes .toilet/active when the run ends." >&2
exit 2

#!/usr/bin/env bash
set -uo pipefail
input=$(cat)
case "$input" in *worker-start*) ;; *) exit 0 ;; esac
cmd=$(jq -r '.tool_input.command // ""' <<<"$input" 2>/dev/null) || cmd="$input"
problems=""
while IFS= read -r seg; do
  grep -Eq 'orchestration[[:space:]]+worker-start' <<<"$seg" || continue
  if grep -Eq -- "--agent[[:space:]=]+[\"']?antigravity" <<<"$seg" && ! grep -Eq -- '--model([[:space:]=]|$)' <<<"$seg"; then
    problems+="orca worker-start with --agent antigravity needs --model <id>: Antigravity's default model may sit in the wrong quota bucket. Run 'agy models' and pass one of its ids, such as --model gemini-4-neon-high for a reviewer."$'\n'
  fi
  if ! grep -Eq -- '--(spec-file|task)([[:space:]=]|$)' <<<"$seg"; then
    problems+="orca worker-start needs --spec-file <path>: write the spec (target, change, files owned, acceptance) to a file and pass the file instead of --spec text."$'\n'
  fi
done < <(sed -e ':a' -e '/\\$/N; s/\\\n/ /; ta' <<<"$cmd" | sed -e 's/[&|;]/\n/g')
[ -z "$problems" ] && exit 0
printf '%s' "$problems" >&2
exit 2

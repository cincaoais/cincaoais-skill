#!/usr/bin/env bash
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
GUARD="$HERE/../skills/toilet/commit-guard.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
PASS=0 FAIL=0
expect() {
  local want="$1" name="$2" script="$3" json="$4" rc
  printf '%s' "$json" | bash "$script" > "$T/out" 2> "$T/err"; rc=$?
  if [ "$rc" = "$want" ]; then PASS=$((PASS + 1)); echo "ok   $name"; else FAIL=$((FAIL + 1)); echo "FAIL $name (rc $rc, want $want): $(head -c 200 "$T/err")"; fi
}
bashcall() { jq -n --arg c "$1" --arg d "${2:-$T}" '{tool_name: "Bash", cwd: $d, tool_input: {command: $c}}'; }

W="$HERE/orca-worker-start.sh"
for c in 'ls -la' \
         'orca orchestration worker-start --environment local --spec-file s.md --worktree current --agent antigravity --model gemini-4-neon-high' \
         'orca orchestration worker-start --task task_1 --agent pi' \
         'orca orchestration worker-start --help' \
         'git commit -m "fix orca orchestration worker-start hook"' \
         'grep "orchestration worker-start" hooks/orca-worker-start.sh' \
         'echo orca orchestration worker-start --agent antigravity' \
         'orca orchestration worker-start --task-title "A & B; C | D" --model gemini-4-neon-high --agent antigravity --spec-file spec.md' \
         $'orca orchestration worker-start --spec-file a.md `\n  --agent antigravity `\n  --model gemini-4-neon-high' \
         $'orca orchestration worker-start --spec-file a.md \\\n  --agent antigravity \\\n  --model gemini-4-neon-high' \
         'orca orchestration worker-start --spec-file a.md --agent antigravity --model x > o.json 2>&1 && echo done'; do
  expect 0 "worker-start allows: ${c//$'\n'/ }" "$W" "$(bashcall "$c")"
done
for c in 'orca orchestration worker-start --environment local --spec-file s.md --agent antigravity' \
         'orca orchestration worker-start --spec "do x" --agent pi' \
         'orca orchestration worker-start --agent antigravity --spec "read --spec-file and --model first"' \
         'orca orchestration worker-start --spec-file a.md --agent pi --model x & orca orchestration worker-start --spec-file b.md --agent antigravity' \
         '& orca orchestration worker-start --spec-file a.md --agent=antigravity'; do
  expect 2 "worker-start blocks: $c" "$W" "$(bashcall "$c")"
done

M="$T/main-repo" A="$T/audit-repo"
for r in "$M" "$A"; do git init -q -b main "$r"; git -C "$r" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init; mkdir "$r/.toilet"; touch "$r/.toilet/active"; done
git -C "$A" switch -q -c toilet-audit
for c in 'git log --grep="fix commit bug" -n 5' 'git status # check before commit' 'echo "never run git commit on main"' 'git help commit' 'git commit --help'; do
  expect 0 "commit-guard allows on main: $c" "$GUARD" "$(bashcall "$c" "$M")"
done
for c in "git -C \"$A\" commit -m x" "cd \"$A\" && git commit -m x"; do
  expect 0 "commit-guard allows a commit aimed at the toilet-audit repo: $c" "$GUARD" "$(bashcall "$c" "$M")"
done
expect 0 "commit-guard allows a commit on toilet-audit" "$GUARD" "$(bashcall 'git commit -m x' "$A")"
for c in 'git commit -m x' 'git.exe commit -m x' 'git commit -m x; echo done' $'git -C . \\\n  commit -m x' '(git commit -m x)'; do
  expect 2 "commit-guard blocks on main: ${c//$'\n'/ }" "$GUARD" "$(bashcall "$c" "$M")"
done
for c in "git -C \"$M\" commit -m x" "cd \"$M\" && git commit -m x"; do
  expect 2 "commit-guard blocks a commit aimed at the main repo from toilet-audit: $c" "$GUARD" "$(bashcall "$c" "$A")"
done
rm "$M/.toilet/active"
expect 0 "commit-guard allows when no .toilet/active" "$GUARD" "$(bashcall 'git commit -m x' "$M")"

R="$T/run-repo"
git init -q -b main "$R"; git -C "$R" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
git -C "$R" worktree add -q -b feat "$T/feat-wt"
mkdir "$R/.toilet"; git -C "$R" branch --show-current > "$R/.toilet/active"; git -C "$R" switch -q -c toilet-audit
git -C "$R" worktree add -q "$T/main-wt" main
expect 2 "commit-guard blocks a linked worktree on the branch the run started from" "$GUARD" "$(bashcall 'git commit -m x' "$T/main-wt")"
expect 0 "commit-guard allows a linked worktree on its own branch" "$GUARD" "$(bashcall 'git commit -m x' "$T/feat-wt")"
expect 0 "commit-guard allows the run's own worktree on toilet-audit" "$GUARD" "$(bashcall 'git commit -m x' "$R")"
: > "$R/.toilet/active"
expect 0 "commit-guard allows linked worktrees when the marker names no branch" "$GUARD" "$(bashcall 'git commit -m x' "$T/main-wt")"

S="$HERE/agent-chrome-stop.sh" P="$T/profile"
mkdir -p "$P"
export GEMINI_CHROME_PROFILE="$P" GEMINI_CHROME_PORT=9337
expect 0 "stop hook allows when the agent profile has no lockfile" "$S" '{"stop_hook_active": false}'
node -e 'require("http").createServer((q, r) => r.end("{}")).listen(9337)' & SRV=$!
sleep 1
expect 0 "stop hook ignores another program on the port when the agent profile is not running" "$S" '{"stop_hook_active": false}'
touch "$P/lockfile"
expect 2 "stop hook blocks while the agent Chrome runs" "$S" '{"stop_hook_active": false}'
expect 0 "stop hook allows a repeat stop with a warning" "$S" '{"stop_hook_active": true}'
grep -q systemMessage "$T/out" && { PASS=$((PASS + 1)); echo "ok   stop hook prints a warning on a repeat stop"; } || { FAIL=$((FAIL + 1)); echo "FAIL stop hook prints a warning on a repeat stop"; }
kill "$SRV"
start=$(date +%s%N); rm "$P/lockfile"; printf '{}' | bash "$S"; ms=$(( ($(date +%s%N) - start) / 1000000 ))
[ "$ms" -lt 1000 ] && { PASS=$((PASS + 1)); echo "ok   stop hook returns in ${ms}ms when the agent Chrome is off"; } || { FAIL=$((FAIL + 1)); echo "FAIL stop hook took ${ms}ms when the agent Chrome is off"; }

echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]

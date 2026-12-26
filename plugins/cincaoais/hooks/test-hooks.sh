#!/usr/bin/env bash
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
GROUP="${1:-}"
if [ -z "$GROUP" ]; then
  L="$(mktemp -d)"; trap 'rm -rf "$L"' EXIT
  for g in start commit chrome review; do bash "$0" "$g" > "$L/$g" 2>&1 & done
  wait
  cat "$L"/*
  awk '/ passed, / { n++; p += $1; f += $3 } END { print "total: " p " passed, " f " failed"; exit !(n == 4 && f == 0) }' "$L"/*
  exit
fi
GUARD="$HERE/../skills/toilet/commit-guard.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
PASS=0 FAIL=0
expect() {
  local want="$1" name="$2" script="$3" json="$4" rc
  printf '%s' "$json" | bash "$script" > "$T/out" 2> "$T/err"; rc=$?
  if [ "$rc" = "$want" ]; then PASS=$((PASS + 1)); echo "ok   $name"; else FAIL=$((FAIL + 1)); echo "FAIL $name (rc $rc, want $want): $(head -c 200 "$T/err")"; fi
}
check() { if eval "$2"; then PASS=$((PASS + 1)); echo "ok   $1"; else FAIL=$((FAIL + 1)); echo "FAIL $1"; fi; }
bashcall() { jq -n --arg c "$1" --arg d "${2:-$T}" '{tool_name: "Bash", cwd: $d, tool_input: {command: $c}}'; }
pscall() { bashcall "$@" | jq '.tool_name = "PowerShell"'; }

group_start() {
W="$HERE/orca-worker-start.sh"
for c in 'ls -la' \
         'orca orchestration worker-start --environment local --spec-file s.md --worktree current --agent antigravity --model gemini-4-neon-high' \
         'orca orchestration worker-start --task task_1 --agent pi' \
         'orca orchestration worker-start --help' \
         'git commit -m "fix orca orchestration worker-start hook"' \
         'grep "orchestration worker-start" hooks/orca-worker-start.sh' \
         'echo orca orchestration worker-start --agent antigravity' \
         'orca orchestration worker-start --task-title "A & B; C | D" --model gemini-4-neon-high --agent antigravity --spec-file spec.md' \
         $'orca orchestration worker-start --spec-file a.md \\\n  --agent antigravity \\\n  --model gemini-4-neon-high' \
         'orca orchestration worker-start --spec-file a.md --agent antigravity --model x > o.json 2>&1 && echo done' \
         'for s in a b; do timeout 60 orca orchestration worker-start --spec-file $s.md --agent pi; done' \
         '"$O" orchestration worker-start --spec-file a.md --agent antigravity --model x' \
         'timeout 60 echo orca orchestration worker-start --agent antigravity' \
         $'cat <<END-FILE\norca orchestration worker-start --agent antigravity\nEND-FILE' \
         $'cat <<EOF\n\tEOF\norca orchestration worker-start --agent antigravity\nEOF' \
         $'gh pr create --body "$(cat <<\'EOF\'\nit\'s "quoted"\norca orchestration worker-start --agent antigravity\nEOF\n)"' \
         'echo "$(date) orca orchestration worker-start --agent antigravity"' \
         'orca orchestration worker-start --spec-file a.md --agent antigravity --task-title $(date +%F) --model gemini-4-neon-high' \
         'orca orchestration worker-start --spec-file a.md --agent antigravity --task-title `date +%F` --model gemini-4-neon-high' \
         'echo "use \`orca orchestration worker-start --agent antigravity\`"' \
         'ls # then orca orchestration worker-start --agent antigravity; orca orchestration worker-start' \
         $'cat > notes.md <<\'EOF\'\norca orchestration worker-start --agent antigravity\nEOF' \
         $'cat <<-EOF > n.md\n\torca orchestration worker-start --agent antigravity\n\tEOF\necho ok'; do
  expect 0 "worker-start allows: ${c//$'\n'/ }" "$W" "$(bashcall "$c")"
done
for c in 'orca orchestration worker-start --environment local --spec-file s.md --agent antigravity' \
         'orca orchestration worker-start --spec "do x" --agent pi' \
         'orca orchestration worker-start --agent antigravity --spec "read --spec-file and --model first"' \
         'orca orchestration worker-start --spec-file a.md --agent pi --model x & orca orchestration worker-start --spec-file b.md --agent antigravity' \
         '& orca orchestration worker-start --spec-file a.md --agent=antigravity' \
         'for s in a b; do orca orchestration worker-start --spec-file $s.md --agent antigravity; done' \
         'if true; then orca orchestration worker-start --spec-file a.md --agent antigravity; fi' \
         'timeout -k 5 60 orca orchestration worker-start --spec-file a.md --agent antigravity' \
         'ORCA_ENVIRONMENT=local orca orchestration worker-start --spec-file a.md --agent antigravity' \
         'out=$(orca orchestration worker-start --spec-file a.md --agent antigravity)' \
         '$r = orca orchestration worker-start --spec-file a.md --agent antigravity' \
         '"$O" orchestration worker-start --spec-file a.md --agent antigravity' \
         '"${ORCA_CLI_COMMAND:-orca}" orchestration worker-start --spec-file a.md --agent antigravity' \
         $'cat > a.md <<EOF\nit\'s a spec\nEOF\norca orchestration worker-start --spec-file a.md --agent antigravity' \
         $'# don\'t wait\norca orchestration worker-start --spec-file a.md --agent antigravity' \
         $'ls # writes cat <<EOF\norca orchestration worker-start --spec-file a.md --agent antigravity\nEOF' \
         $'x=$((1<<shift))\norca orchestration worker-start --spec-file a.md --agent antigravity\nshift' \
         'echo a#b; orca orchestration worker-start --spec-file a.md --agent antigravity' \
         $'cat <<\'END-FILE\'\nhi\nEND-FILE\norca orchestration worker-start --spec-file a.md --agent antigravity' \
         $'cat <<EOF\nhi\n\tEOF\nEOF\norca orchestration worker-start --spec-file a.md --agent antigravity' \
         $'x=$(( (1+2) << shift ))\norca orchestration worker-start --spec-file a.md --agent antigravity\nshift' \
         'echo "\\" && orca orchestration worker-start --spec-file a.md --agent antigravity' \
         'out="$(orca orchestration worker-start --spec-file a.md --agent antigravity)"' \
         'echo "a $(echo ")" "$(orca orchestration worker-start --spec-file a.md --agent antigravity)") b"' \
         $'echo "$(cat <<EOF\nit\'s\nEOF\n)"; orca orchestration worker-start --spec-file a.md --agent antigravity' \
         'nice -n 5 orca orchestration worker-start --spec-file a.md --agent antigravity' \
         'out=`orca orchestration worker-start --spec-file a.md --agent antigravity`' \
         'echo "a `orca orchestration worker-start --spec-file a.md --agent antigravity` b"' \
         "msg=\"\$(echo 'test case ok')\" && orca orchestration worker-start --spec-file a.md --agent antigravity" \
         $'bash -s <<\'EOF\'\norca orchestration worker-start --spec-file a.md --agent antigravity\nEOF' \
         'timeout -s KILL 60 orca orchestration worker-start --spec-file a.md --agent antigravity' \
         'env -u FOO orca orchestration worker-start --spec-file a.md --agent antigravity'; do
  expect 2 "worker-start blocks: $c" "$W" "$(bashcall "$c")"
done

for c in $'orca orchestration worker-start --spec-file a.md `\n  --agent antigravity `\n  --model gemini-4-neon-high' \
         $'Set-Content n.md @\'\nIt\'s a note.\norca orchestration worker-start --agent antigravity\n\'@' \
         'Write-Output "use `"orca orchestration worker-start --agent antigravity`""'; do
  expect 0 "worker-start allows in PowerShell: $c" "$W" "$(pscall "$c")"
done
for c in $'orca orchestration worker-start --spec-file a.md `\r\n  --agent antigravity' \
         '& "C:\Orca App\orca.exe" orchestration worker-start --spec-file a.md --agent antigravity' \
         'C:\Orca\orca.cmd orchestration worker-start --spec-file a.md --agent antigravity' \
         '$o = orca orchestration worker-start --spec-file a.md --agent antigravity' \
         $'Set-Content s.md @\'\r\nIt\'s a spec.\r\n\'@\r\norca orchestration worker-start --spec-file a.md --agent antigravity' \
         'Set-Location "C:\work\"; orca orchestration worker-start --spec-file a.md --agent antigravity'; do
  expect 2 "worker-start blocks in PowerShell: $c" "$W" "$(pscall "$c")"
done
}

group_commit() {
M="$T/main-repo" A="$T/audit-repo"
for r in "$M" "$A"; do git init -q -b main "$r"; git -C "$r" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init; mkdir "$r/.toilet"; touch "$r/.toilet/active"; done
git -C "$A" switch -q -c toilet-audit
for c in $'cat > n.md <<EOF\ngit commit -m x\nEOF' 'git log --grep="fix commit bug" -n 5' 'git status # check before commit' 'echo "never run git commit on main"' 'git help commit' 'git commit --help'; do
  expect 0 "commit-guard allows on main: $c" "$GUARD" "$(bashcall "$c" "$M")"
done
for c in "git -C \"$A\" commit -m x" "cd \"$A\" && git commit -m x"; do
  expect 0 "commit-guard allows a commit aimed at the toilet-audit repo: $c" "$GUARD" "$(bashcall "$c" "$M")"
done
expect 0 "commit-guard allows a commit on toilet-audit" "$GUARD" "$(bashcall 'git commit -m x' "$A")"
for c in 'git commit -m x' $'# don\'t push\ngit commit -m x' \
         'GIT_AUTHOR_NAME=a git commit -m x' 'timeout 60 git commit -m x' 'if true; then git commit -m x; fi' \
         'echo "`git commit -m x`"' 'env FOO=1 git commit -m x' '{ git commit -m x; }' 'echo "\\" && git commit -m x' 'out="$(git commit -m x)"' "msg=\"\$(echo 'fix edge case in parser')\" && git commit -m x" \
         $'git commit -m "$(cat <<\'EOF\'\nit\'s done\nEOF\n)"' \
         'git.exe commit -m x' 'git commit -m x; echo done' $'git -C . \\\n  commit -m x' '(git commit -m x)'; do
  expect 2 "commit-guard blocks on main: ${c//$'\n'/ }" "$GUARD" "$(bashcall "$c" "$M")"
done
for c in "git --git-dir \"$M/.git\" --work-tree \"$M\" commit -m x" "git --git-dir=\"$M/.git\" commit -m x" \
         "git --git-dir \"$M/.git/\" commit -m x" "git --git-dir \"$M/.git\" --work-tree \"$A\" commit -m x" "cd -P \"$M\" && git commit -m x" \
         "git -C \"$M\" commit -m x" "cd \"$M\" && git commit -m x"; do
  expect 2 "commit-guard blocks a commit aimed at the main repo from toilet-audit: $c" "$GUARD" "$(bashcall "$c" "$A")"
done
X="$(cygpath -w "$M" 2>/dev/null || echo "$M")"
for c in "git --git-dir \"$X\\.git\" commit -m x" "Set-Location -Path \"$X\"; git commit -m x"; do
  expect 2 "commit-guard blocks a PowerShell commit aimed at the main repo: $c" "$GUARD" "$(pscall "$c" "$A")"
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

}

group_chrome() {
bash -c "$(jq -r '.hooks.SessionStart[] | select(.matcher == "compact") | .hooks[0].command' "$HERE/hooks.json")" > "$T/out" 2>&1
check "after a compaction Claude is told to read the run's goal again" '[ $? = 0 ] && grep -q "RUN.md or frame.md" "$T/out"'
S="$HERE/agent-chrome-stop.sh" P="$T/profile"
mkdir -p "$P"
export GEMINI_CHROME_PROFILE="$P" GEMINI_CHROME_PORT=9337 GEMINI_LOCK_DIR="$T/lock"
expect 0 "stop hook allows when the agent profile has no lockfile" "$S" '{"stop_hook_active": false}'
node -e 'require("http").createServer((q, r) => r.end("{}")).listen(9337)' & SRV=$!
sleep 1
expect 0 "stop hook ignores another program on the port when the agent profile is not running" "$S" '{"stop_hook_active": false}'
touch "$P/lockfile"
expect 2 "stop hook blocks while the agent Chrome runs" "$S" '{"stop_hook_active": false}'
expect 0 "stop hook allows a repeat stop with a warning" "$S" '{"stop_hook_active": true}'
grep -q systemMessage "$T/out" && { PASS=$((PASS + 1)); echo "ok   stop hook prints a warning on a repeat stop"; } || { FAIL=$((FAIL + 1)); echo "FAIL stop hook prints a warning on a repeat stop"; }
bash -c 'sleep 60; :' ask-gemini.sh & CALL=$!
mkdir "$GEMINI_LOCK_DIR"; echo "$CALL" > "$GEMINI_LOCK_DIR/pid"
expect 0 "stop hook leaves Chrome alone while an ask-gemini call is running" "$S" '{"stop_hook_active": false}'
kill "$CALL"; echo $$ > "$GEMINI_LOCK_DIR/pid"
expect 2 "stop hook blocks when the lock's pid belongs to another program" "$S" '{"stop_hook_active": false}'
echo 999999 > "$GEMINI_LOCK_DIR/pid"
expect 2 "stop hook blocks when the ask-gemini lock is stale" "$S" '{"stop_hook_active": false}'
rm -r "$GEMINI_LOCK_DIR"; echo s-1 > "$P/agent-owner"
expect 2 "stop hook blocks the session that started Chrome" "$S" '{"session_id": "s-1", "stop_hook_active": false}'
expect 0 "stop hook does not block another session" "$S" '{"session_id": "s-2", "stop_hook_active": false}'
check "stop hook warns another session's user" 'jq -e .systemMessage "$T/out" >/dev/null'
kill "$SRV"
start=$(date +%s%N); rm "$P/lockfile"; printf '{}' | bash "$S"; ms=$(( ($(date +%s%N) - start) / 1000000 ))
[ "$ms" -lt 1000 ] && { PASS=$((PASS + 1)); echo "ok   stop hook returns in ${ms}ms when the agent Chrome is off"; } || { FAIL=$((FAIL + 1)); echo "FAIL stop hook took ${ms}ms when the agent Chrome is off"; }

}

group_review() {
C="$HERE/../skills/build/check-review.sh"
review() { printf "$2" > "$T/review.md"; bash "$C" "$T/review.md" > "$T/out" 2> "$T/err"; rc=$?; check "check-review $3: $1" "[ $rc = $4 ]"; }
RUN='## Commands run\n- pytest, output in out/t.txt\n'
review "clean pass" "Verdict: PASS\n## Findings\nNone\n$RUN" accepts 0
review "pass with a low finding" "Verdict: PASS\n## Findings\n- low a.py:3 typo\n$RUN" accepts 0
review "fail with a numbered finding" "Verdict: FAIL\n## Findings\n1. high a.py:3 wrong sign\n$RUN" accepts 0
review "medium finding that mentions high load" "Verdict: PASS\n## Findings\n- medium a.py:3 slow under high load\n$RUN" accepts 0
review "pass with a critical finding" "Verdict: PASS\n## Findings\n- critical a.py:3 deletes data\n$RUN" rejects 1
review "pass with a numbered high finding" "Verdict: PASS\n## Findings\n2) High: a.py:3 wrong sign\n$RUN" rejects 1
review "pass with an indented critical finding" "Verdict: PASS\\n## Findings\\n  - critical a.py:3 deletes data\\n$RUN" rejects 1
review "pass with a bold critical finding" "Verdict: PASS\\n## Findings\\n**Critical** a.py:3 deletes data\\n$RUN" rejects 1
review "pass with a high finding in a table" "Verdict: PASS\\n## Findings\\n| high | a.py:3 | wrong sign |\\n$RUN" rejects 1
review "pass with a critical finding under a subheading" "Verdict: PASS\\n## Findings\\n### Critical\\n- critical a.py:3 deletes data\\n$RUN" rejects 1
review "pass with a finding that takes its severity from a subheading" "Verdict: PASS\\n## Findings\\n### High\\n- a.py:3 deletes data\\n$RUN" rejects 1
review "pass with [critical]" "Verdict: PASS\\n## Findings\\n- [critical] a.py:3 deletes data\\n$RUN" rejects 1
review "pass with a severity in backticks" "Verdict: PASS\\n## Findings\\n- \`high\` a.py:3 wrong sign\\n$RUN" rejects 1
review "pass with a severity in underscores" "Verdict: PASS\\n## Findings\\n- __critical__ a.py:3 deletes data\\n$RUN" rejects 1
review "pass with a severity in a later table column" "Verdict: PASS\\n## Findings\\n| a.py:3 | high | wrong sign |\\n$RUN" rejects 1
review "pass with a finding that is not a bullet" "Verdict: PASS\\n## Findings\\nCritical: a.py:3 deletes data\\n$RUN" rejects 1
review "pass with a severity after the location" "Verdict: PASS\\n## Findings\\n- a.py:3 (high): wrong sign\\n$RUN" rejects 1
review "pass with an empty High subheading" "Verdict: PASS\\n## Findings\\n### High\\nNone\\n### Low\\n- low a.py:3 typo\\n$RUN" rejects 1
review "low finding with a Windows path" "Verdict: PASS\\n## Findings\\n- low D:/Desktop/repo/a.py:3 typo\\n$RUN" accepts 0
review "low finding with a backslash path" "Verdict: PASS\\n## Findings\\n- low D:\\\\repo\\\\a.py:3 typo\\n$RUN" accepts 0
review "low finding with an absolute path" "Verdict: PASS\\n## Findings\\n- low /srv/repo/a.py:3 typo\\n$RUN" accepts 0
review "medium finding with a note about high load" "Verdict: PASS\\n## Findings\\n- medium a.py:3 slow\\n  - high load makes it worse\\n  high load at b.py:9 too\\n$RUN" rejects 1
review "low finding about a high-level module" "Verdict: PASS\\n## Findings\\n- low high.py:3 high-level docs are thin\\n$RUN" accepts 0
review "finding with only a web address" "Verdict: PASS\\n## Findings\\n- low http://localhost:8080 is down\\n$RUN" rejects 1
review "fail with findings under subheadings" "Verdict: FAIL\\n## Findings\\n### High\\n- high a.py:3 wrong sign\\n$RUN" rejects 1
review "commands under a subheading" "Verdict: PASS\\n## Findings\\nNone\\n## Commands run\\n### Unit tests\\n- pytest -> out.txt\\n" accepts 0
review "only an empty subheading under commands run" "Verdict: PASS\\n## Findings\\nNone\\n## Commands run\\n### Unit tests\\n" rejects 1
review "low finding with its details as bullets" "Verdict: PASS\\n## Findings\\n### 1. [Low] Missing test\\n- **Location**: a.py:3\\n- **Evidence**: high.py:4 has no test under high load\\n- **Impact**: none\\n$RUN" rejects 1
review "pass with a severity as a detail bullet" "Verdict: PASS\\n## Findings\\n### 1. Data loss\\n- **Severity**: High\\n- **Location**: a.py:3\\n$RUN" rejects 1
review "pass with a high finding as a subheading" "Verdict: PASS\\n## Findings\\n### 1. [High] Data loss\\nThe table is dropped.\\n$RUN" rejects 1
review "pass with a high finding that is only a heading" "Verdict: PASS\\n## Findings\\n### 1. [High] a.py:3 deletes data\\n$RUN" rejects 1
review "pass with a severity after other words" "Verdict: PASS\\n## Findings\\n### Security\\n- Finding 1 (high) a.py:3 deletes data\\n$RUN" rejects 1
review "pass with a high table row without a location" "Verdict: PASS\\n## Findings\\n| high | deletes data |\\n$RUN" rejects 1
review "fail with only an empty High subheading" "Verdict: FAIL\\n## Findings\\n### High\\nNone\\n$RUN" rejects 1
review "pass with a table that counts no high findings" "Verdict: PASS\\n## Findings\\n| Critical | 0 |\\n| High | none |\\n### High severity findings\\n- None\\n$RUN" rejects 1
review "pass with details that mention high load" "Verdict: PASS\\n## Findings\\n### Missing test\\n- **Severity**: low\\n- **Evidence**: b.py:4 has no test under high load\\n$RUN" rejects 1
review "pass with a high table row under a plain subheading" "Verdict: PASS\\n## Findings\\n### Security\\n| # | File | Severity | Issue |\\n|---|---|---|---|\\n| 1 | a.py:3 | high | deletes data |\\n$RUN" rejects 1
review "pass with a nested high bullet under a plain subheading" "Verdict: PASS\\n## Findings\\n### Security\\n  - Finding 1 (high) a.py:3 deletes data\\n$RUN" rejects 1
review "pass with a critical bullet without a location under a subheading" "Verdict: PASS\\n## Findings\\n### Security\\n- Auth bypass (critical): missing check\\n$RUN" rejects 1
review "pass with a table row marked [high]" "Verdict: PASS\\n## Findings\\n| [high] | deletes data |\\n$RUN" rejects 1
review "pass with an indented critical bullet without a location" "Verdict: PASS\\n## Findings\\n  - critical deletes data\\n$RUN" rejects 1
review "pass with High-severity in a heading" "Verdict: PASS\\n## Findings\\n### High-severity: a.py:3 deletes data\\n$RUN" rejects 1
review "pass with a titled high heading and nothing below it" "Verdict: PASS\\n## Findings\\n### [High] Data loss\\n$RUN" rejects 1
review "pass with a nested high finding below a low one" "Verdict: PASS\\n## Findings\\n- low a.py:3 typo\\n  - high b.py:9 deletes data\\n$RUN" rejects 1
review "pass with a high finding that says no and none" "Verdict: PASS\\n## Findings\\n- high: a.py:3 has no high availability, none at all\\n$RUN" rejects 1
review "summary table with notes" "Verdict: PASS\\n## Findings\\n| Severity | Count | Notes |\\n|---|---|---|\\n| Critical | 0 | all passed |\\n| High | 0 | all passed |\\n| Low | 1 | minor typo |\\n$RUN" rejects 1
review "empty High items subheading" "Verdict: PASS\\n## Findings\\n### High items\\nNone\\n$RUN" rejects 1
review "High: nothing" "Verdict: PASS\\n## Findings\\n### High: nothing\\n$RUN" rejects 1
review "no critical or high findings in words" "Verdict: PASS\\n## Findings\\nNo critical or high findings.\\n- low a.py:3 typo\\n$RUN" rejects 1
review "low finding about high latency" "Verdict: PASS\\n## Findings\\n### 1. High latency on cold start (low)\\n- **Location**: a.py:3\\n$RUN" rejects 1
review "low finding that mentions a (high) load" "Verdict: PASS\\n## Findings\\n- low a.py:3 is slow under (high) load\\n$RUN" accepts 0
review "pass with high and words before the location" "Verdict: PASS\\n## Findings\\n- high deletes data in a.py:3\\n$RUN" rejects 1
review "pass with a nested high finding and words before the location" "Verdict: PASS\\n## Findings\\n- low a.py:3 typo\\n  - high deletes data in b.py:9\\n$RUN" rejects 1
review "low finding with a note that says no high impact" "Verdict: PASS\\n## Findings\\n- low typo in a.py:3 (no high impact)\\n$RUN" accepts 0
review "low finding with indented details" "Verdict: PASS\\n## Findings\\n- low a.py:3 typo\\n  - Evidence: high.py:4 under high load\\n\\n  More text about it.\\n$RUN" accepts 0
review "low finding wrapped without an indent" "Verdict: PASS\\n## Findings\\n- low a.py:3 is a typo that\\ngoes on here\\n$RUN" accepts 0
review "pass with a high finding right below a low one" "Verdict: PASS\\n## Findings\\n- low a.py:3 typo\\nHigh: b.py:9 deletes data\\n$RUN" rejects 1
review "text before the findings" "Verdict: PASS\\n## Findings\\nTwo small things.\\n- low a.py:3 typo\\n$RUN" rejects 1
review "table in the findings" "Verdict: PASS\\n## Findings\\n| low | a.py:3 | typo |\\n$RUN" rejects 1
check "check-review says how to write a finding" "grep -q 'write each finding on its own line as' '$T/err'"
review "low finding wrapped onto a line that starts with a plus" "Verdict: PASS\\n## Findings\\n- low a.py:3 adds 1 R\\n  + 2 R, as REPORT.md:7 says\\n$RUN" accepts 0
review "medium finding wrapped onto a line that starts with high" "Verdict: PASS\\n## Findings\\n- medium a.py:3 slow under\\n  high load\\n$RUN" accepts 0
review "numbered finding without a location" "Verdict: FAIL\n## Findings\n1. high wrong sign\n$RUN" rejects 1
review "fail without findings" "Verdict: FAIL\n$RUN" rejects 1
review "None as the commands run" "Verdict: PASS\n## Commands run\n- None.\n" rejects 1
review "empty commands section" "Verdict: PASS\n## Commands run\n" rejects 1

}

case "$GROUP" in start|commit|chrome|review) "group_$GROUP" ;; *) echo "usage: test-hooks.sh [start|commit|chrome|review]" >&2; exit 1 ;; esac
echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]

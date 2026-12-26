#!/usr/bin/env bash
# old-runs.sh [repo] [days]: lists what may be deleted from finished runs in <repo>/.cincaoais that have not
# changed for that many days (default 7). Deletes nothing.
# Tab separated: SKIP <MB> <run> <reason> | KEEP <MB> <path> <reason> | DELETE <MB> <path> | TOTAL <MB> <files>
set -u
export LC_ALL=C
DAYS="${2:-7}"
[[ "$DAYS" =~ ^[0-9]+$ ]] || { echo "old-runs: days must be a number, not '$DAYS'" >&2; exit 1; }
cd "${1:-.}/.cincaoais" 2>/dev/null || { echo "old-runs: no .cincaoais folder in ${1:-.}"; exit 0; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
CLI="${ORCA_CLI_COMMAND:-orca}"

jobs_known=1; : > "$T/jobs"
if command -v "$CLI" >/dev/null 2>&1; then
  timeout 30 "$CLI" automations list --json > "$T/jobs" 2>/dev/null && grep -q '"automations"' "$T/jobs" || jobs_known=
fi
ls -d "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/projects/*/memory/*.md "$HOME"/.claude/projects/*/memory/*.md \
  "${APPDATA:-/nonexistent}"/orca/claude-profiles/*/home/projects/*/memory/*.md 2>/dev/null | sort -u > "$T/notes"

mb() { awk '{ s += $1 } END { printf "%.1f", s / 1048576 }'; }

for dir in */; do
  run="${dir%/}"; [ -d "$run" ] && [ ! -L "$run" ] || continue
  find "$run" -type f -printf '%s\t%p\n' > "$T/files"
  size="$(mb < "$T/files")"
  skip() { printf 'SKIP\t%s\t%s\t%s\n' "$size" "$run" "$1"; }
  [ -s "$run/REPORT.md" ] || { skip "no REPORT.md, so it may not be finished"; continue; }
  [ -z "$(find "$run" -newermt "$DAYS days ago" -print -quit)" ] || { skip "changed in the last $DAYS days"; continue; }
  [ -e "$run/done" ] || ! grep -q '^START=' "$run/RUN.md" 2>/dev/null || { skip "a night-shift run that never finished"; continue; }
  [ -n "$jobs_known" ] || { skip "could not read Orca's scheduled jobs"; continue; }
  ! grep -qF -- "$run" "$T/jobs" || { skip "a scheduled job names it"; continue; }
  [ -z "$(find "$run" -name .git -print -quit)" ] || { skip "holds a git checkout, which may have unsaved work"; continue; }

  # The run's report, and everything outside the run that mentions it. A file is still in use when its name
  # appears there, or when a path there leads to its folder.
  { tr '\n' '\0' < "$T/notes" | xargs -0 -r grep -lZF -- "$run"
    git grep -lzF -e "$run" -- :/
    grep -rlZF -I --exclude='*.csv' --exclude-dir="$run" -- "$run" .
  } 2>/dev/null | xargs -0 -r cat > "$T/mentions" 2>/dev/null
  # One path or word per line. Windows paths count too, so add each with its backslashes turned round.
  words() { cat "$@" | tr -s ' \t\r"'"'"'`|<>*,;()[]' '\n' | grep -a '[/\\]' | sort -u | sed -E 'p; s|\\+|/|g'; }
  {
    words "$T/mentions" "$run/REPORT.md" | grep -aoE "(^|/)$(sed 's/[][\.*^$+?(){}|]/\\&/g' <<<"$run")/.+" | sed 's|^/||'
    # In its own report a run names its folders without the run in front: "raw/" or "out/raw".
    words "$run/REPORT.md" | sed -E 's|^([.]/)+||; s|[.:]+$||' | while IFS= read -r p; do
      [ ! -d "$run/$p" ] || printf '%s/%s\n' "$run" "$p"
    done
  } | sed -E 's/[.:]+$//' | sort -u > "$T/paths"
  cat "$run/REPORT.md" >> "$T/mentions"
  sed 's|.*/||' "$T/files" | sort -u > "$T/names"
  grep -oFf "$T/names" "$T/mentions" | sort -u > "$T/used"
  awk -F'\t' -v run="$run" -v used="$T/used" -v paths="$T/paths" '
    BEGIN { while ((getline line < used) > 0) in_use[line] = 1
            while ((getline line < paths) > 0) prefix[line] = 1 }
    { name = $2; sub(/.*\//, "", name); why = ""
      if ($2 ~ "^[^/]+/((RUN|RUNBOOK|REPORT|frame|answer)[.]md|log[.]tsv|done)$") why = "run record"
      else if (name in in_use) why = "named in a report or note"
      else for (k in prefix) if (index($2, k) == 1) why = "in a folder a report or note points to"
      printf "%s\t%.1f\t%s%s\n", why ? "KEEP" : "DELETE", $1 / 1048576, $2, why ? "\t" why : ""
      if (!why) print $1 > "/dev/stderr"
    }' "$T/files" 2>> "$T/deleted"
done
[ ! -s "$T/deleted" ] || printf 'TOTAL\t%s\t%s files\n' "$(mb < "$T/deleted")" "$(wc -l < "$T/deleted")"

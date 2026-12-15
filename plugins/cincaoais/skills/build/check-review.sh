#!/usr/bin/env bash
set -uo pipefail
if [ "$#" -lt 1 ] || [ ! -f "$1" ]; then
  printf 'usage: check-review.sh <review-file>\n' >&2
  exit 2
fi
file="$1"
problems=0
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
sed 's/\r//g' < "$file" > "$tmp"
line1="$(sed -n '1p' "$tmp")"
if [ "$line1" != "Verdict: PASS" ] && [ "$line1" != "Verdict: FAIL" ]; then
  printf 'check-review: %s:1: line 1 must be "Verdict: PASS" or "Verdict: FAIL", found "%s"\n' "$file" "$line1" >&2
  problems=1
fi
if ! grep -Eq '^#{1,6} +Commands run *$' "$tmp"; then
  printf 'check-review: %s: add a "## Commands run" section listing each command run and where its output is saved\n' "$file" >&2
  problems=1
fi
if ! awk -v f="$file" '
BEGIN { in_findings = 0; rc = 0 }
{
  line = $0
  if (line ~ /^#{1,6} /) {
    in_findings = 0
  }
  if (in_findings && line ~ /^[-*] /) {
    if (tolower(line) !~ /(^|[^a-z0-9_])(critical|high|medium|low)([^a-z0-9_]|$)/) {
      printf "check-review: %s:%d: finding has no severity; add one of critical, high, medium, low\n", f, NR > "/dev/stderr"
      rc = 1
    }
    if (line !~ /[A-Za-z0-9_./-]+\.[A-Za-z0-9]+:[0-9]+/) {
      printf "check-review: %s:%d: finding has no file:line location; add the path and line it is about, such as src/app.py:42\n", f, NR > "/dev/stderr"
      rc = 1
    }
  }
  if (line ~ /^#{1,6} +Findings *$/) {
    in_findings = 1
  }
}
END { exit rc }
' "$tmp"; then
  problems=1
fi
if [ "$problems" -ne 0 ]; then
  exit 1
fi
printf 'check-review: ok %s\n' "$file"
exit 0

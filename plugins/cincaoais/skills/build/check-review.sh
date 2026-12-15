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
sed -e '1s/^\xEF\xBB\xBF//' -e 's/\r//g' < "$file" > "$tmp"
line1="$(sed -n '1p' "$tmp")"
if [ "$line1" != "Verdict: PASS" ] && [ "$line1" != "Verdict: FAIL" ]; then
  printf 'check-review: %s:1: line 1 must be "Verdict: PASS" or "Verdict: FAIL", found "%s"\n' "$file" "$line1" >&2
  problems=1
fi
if ! CHECK_REVIEW_FILE="$file" awk '
BEGIN { in_cmd = 0; nonempty = 0; cmdline = 0; found = 0; fence = 0; rc = 0 }
{
  line = $0
  if (line ~ /^```/) {
    fence = !fence
    if (in_cmd && line !~ /^[ \t]*$/) nonempty = 1
    next
  }
  if (fence) {
    if (in_cmd && line !~ /^[ \t]*$/) nonempty = 1
    next
  }
  if (line ~ /^#{1,6} /) {
    if (in_cmd) {
      if (!nonempty) {
        printf "check-review: %s:%d: the \"Commands run\" section is empty; list each command run and where its output is saved\n", ENVIRON["CHECK_REVIEW_FILE"], cmdline > "/dev/stderr"
        rc = 1
      }
      in_cmd = 0
    }
    if (line ~ /^#{1,6} +Commands run *$/) {
      in_cmd = 1; nonempty = 0; cmdline = NR; found = 1
    }
    next
  }
  if (in_cmd && line !~ /^[ \t]*$/) nonempty = 1
}
END {
  if (in_cmd && !nonempty) {
    printf "check-review: %s:%d: the \"Commands run\" section is empty; list each command run and where its output is saved\n", ENVIRON["CHECK_REVIEW_FILE"], cmdline > "/dev/stderr"
    rc = 1
  }
  if (!found) {
    printf "check-review: %s: add a \"## Commands run\" section listing each command run and where its output is saved\n", ENVIRON["CHECK_REVIEW_FILE"] > "/dev/stderr"
    rc = 1
  }
  exit rc
}
' "$tmp"; then
  problems=1
fi
if ! CHECK_REVIEW_FILE="$file" CHECK_REVIEW_VERDICT="$line1" awk '
BEGIN { in_findings = 0; fence = 0; rc = 0; real = 0; has_section = 0 }
{
  line = $0
  if (line ~ /^```/) { fence = !fence; next }
  if (fence) next
  if (line ~ /^#{1,6} /) {
    if (line ~ /^#{1,6} +Findings *$/) { in_findings = 1; has_section = 1 } else { in_findings = 0 }
    next
  }
  if (in_findings && line ~ /^[-*] /) {
    rest = substr(line, 3)
    if (tolower(rest) ~ /^none\.?[ \t]*$/) next
    real++
    if (tolower(line) !~ /(^|[^a-z0-9_])(critical|high|medium|low)([^a-z0-9_]|$)/) {
      printf "check-review: %s:%d: finding has no severity; add one of critical, high, medium, low\n", ENVIRON["CHECK_REVIEW_FILE"], NR > "/dev/stderr"
      rc = 1
    }
    if (line !~ /(^|[^\/:A-Za-z0-9_.-])[A-Za-z0-9_.][A-Za-z0-9_.\/-]*:[0-9]+/) {
      printf "check-review: %s:%d: finding has no file:line location; add the path and line it is about, such as src/app.py:42\n", ENVIRON["CHECK_REVIEW_FILE"], NR > "/dev/stderr"
      rc = 1
    }
  }
}
END {
  if (ENVIRON["CHECK_REVIEW_VERDICT"] == "Verdict: FAIL" && (!has_section || real == 0)) {
    printf "check-review: %s: a FAIL verdict needs a \"## Findings\" section with at least one finding (severity and file:line)\n", ENVIRON["CHECK_REVIEW_FILE"] > "/dev/stderr"
    rc = 1
  }
  exit rc
}
' "$tmp"; then
  problems=1
fi
if [ "$problems" -ne 0 ]; then
  exit 1
fi
printf 'check-review: ok %s\n' "$file"
exit 0

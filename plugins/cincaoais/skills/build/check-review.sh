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
function empty_section() {
  printf "check-review: %s:%d: the \"Commands run\" section is empty; list each command run and where its output is saved\n", ENVIRON["CHECK_REVIEW_FILE"], cmdline > "/dev/stderr"
  rc = 1
}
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
    level = index(line, " ") - 1
    if (in_cmd && level > cmdlevel) next
    if (in_cmd) {
      if (!nonempty) empty_section()
      in_cmd = 0
    }
    if (line ~ /^#{1,6} +Commands run *$/) {
      in_cmd = 1; nonempty = 0; cmdline = NR; cmdlevel = level; found = 1
    }
    next
  }
  if (in_cmd && tolower(line) !~ /^[ \t]*([-*]|[0-9]+[.)])?[ \t]*(none|n\/a)?\.?[ \t]*$/) nonempty = 1
}
END {
  if (in_cmd && !nonempty) empty_section()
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
# Every finding is "- high src/a.py:3 what is wrong". Lines right below it, or indented, are its details.
# Headings, tables and other text in the section are refused rather than guessed at.
function complain(text) {
  printf "check-review: %s:%d: %s\n", ENVIRON["CHECK_REVIEW_FILE"], NR, text > "/dev/stderr"
  rc = 1
}
BEGIN {
  pass = ENVIRON["CHECK_REVIEW_VERDICT"] == "Verdict: PASS"
  in_findings = 0; fence = 0; rc = 0; real = 0; has_section = 0
  mark = "([-*+]|[0-9]+[.)])[ \t]+"
  severity = "[^a-z0-9]*(critical|high|medium|low)([^a-z0-9]|$)"
  # A path and line: src/a.py:3, /srv/a.py:3, D:/repo/a.py:3 or D:\repo\a.py:3, but not http://host:80.
  location = "(^|[^/:A-Za-z0-9_.-])([A-Za-z]:)?[/\\\\]?[A-Za-z0-9_.][A-Za-z0-9_./\\\\-]*:[0-9]+"
  format = "write each finding on its own line as \"- high src/app.py:42 what is wrong\", or write None; indent its details"
}
{
  line = $0; text = tolower(line)
  if (line ~ /^```/) { fence = !fence; next }
  if (fence) next
  if (line ~ /^#{1,6} /) {
    level = index(line, " ") - 1
    if (line ~ /^#{1,6} +Findings *$/) { in_findings = 1; has_section = 1; top = level }
    else if (in_findings && level > top) complain("no headings inside Findings; " format)
    else in_findings = 0
    open = 0
    next
  }
  if (!in_findings) next
  if (line ~ /^[ \t]*$/) { open = 0; next }
  if (text ~ /^[ \t]*([-*]|[0-9]+[.)])?[ \t]*none\.?[ \t]*$/) next

  if (text ~ "^" mark) {
    real++; open = 1
    if (text !~ "^" mark severity) { complain("the finding does not start with critical, high, medium or low; " format); next }
    if (line !~ location) complain("finding has no file:line location; add the path and line it is about, such as src/app.py:42")
    if (pass && text ~ "^" mark "[^a-z0-9]*(critical|high)")
      complain("a PASS verdict cannot list a critical or high finding; make the verdict FAIL, or start the finding with a lower severity and say why")
  } else if (real && text ~ "^[ \t]+" mark severity) {
    complain("a detail line starts with a severity; make it a finding of its own, or start it with another word")
  } else if (!(real && line ~ /^[ \t]/) && !(open && line !~ /^[ \t]*[|]/ && text !~ "^" severity)) {
    complain(format)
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

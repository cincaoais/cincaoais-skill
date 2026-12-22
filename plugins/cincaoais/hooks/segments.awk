# Splits a shell command into simple commands, one per line, for the hooks that guard commands. Quoted spaces come
# out as \001. Heredoc text, comments and words before the command (then, timeout 60, VAR=x) are left out.
# Pass -v ps=1 for PowerShell, where a backtick, not a backslash, is the escape character.
BEGIN { RS = "\001\001\001"; ORS = "" }
function flush(   w, k, cnt) {
  cnt = split(seg, w, / +/); seg = ""
  for (k = 1; k <= cnt; k++) {
    if (w[k] ~ /^(|do|then|else|elif|if|while|until|time|env|nohup|nice|exec|command|timeout|!|[{]|[0-9].*|[A-Za-z_][A-Za-z0-9_]*=.*)$/) continue
    if (w[k] ~ /^-[skun]$/) { k++; continue }
    if (w[k] ~ /^-/) continue
    if (w[k] ~ /^[$]/ && w[k + 1] == "=") { k++; continue }
    break
  }
  if (k > cnt) return
  for (; k <= cnt; k++) if (w[k] != "") print w[k] (k < cnt ? " " : "")
  print "\n"
}
# True inside an open "((", where "<<" is a shift.
function arithmetic(   t) {
  t = substr(s, bol, i - bol)
  if (!index(t, "((")) return 0
  while (gsub(/\([^()]*\)/, "", t)) { }
  return index(t, "((")
}
# i is at "<<". Remember the end word, so the newline that ends this line can skip the heredoc's text.
# A shell runs that text, so after "bash" it is not skipped.
function heredoc(   rest, m) {
  rest = substr(s, i, 200)
  if (unended || seg ~ /(^|[ \/])(ba|z|da)?sh( -[a-z]+)* *$/ || substr(rest, 1, 3) == "<<<" || !match(rest, /^<<-?[ \t]*('[^'\n]+'|"[^"\n]+"|[^ \t\r\n;&|<>()'"]+)/) || arithmetic()) return 0
  m = substr(rest, 1, RLENGTH); i += RLENGTH - 1
  tabs[++waiting] = m ~ /^<<-/
  sub(/^<<-?[ \t]*/, "", m); gsub(/["'\\]/, "", m); ends[waiting] = m
  return 1
}
function skip_heredocs(   k, p, e, line) {
  for (k = 1; k <= waiting; k++) {
    unended = 1
    for (p = i + 1; p <= n; p = e + 1) {
      e = index(substr(s, p), "\n"); e = e ? p + e - 1 : n + 1
      line = substr(s, p, e - p); sub(/\r$/, "", line)
      if (tabs[k]) sub(/^\t+/, "", line)
      if (line == ends[k]) { i = k < waiting ? e : e - 1; unended = 0; break }
    }
  }
  waiting = 0
}
# "$(...)" and `...` run a command inside another one. Read it on its own, then go back to the text around it.
# open counts its brackets, or is 0 for backticks.
function enter(brackets) { outer[++nested] = seg "$()"; quote[nested] = q; open[nested] = brackets; seg = ""; q = "" }
function leave() { flush(); seg = outer[nested]; q = quote[nested--] }
# A PowerShell here-string, from @ and a quote at the end of a line to the same quote and @ at the start of one.
function here_string(   e) {
  if (!match(substr(s, i, 4), /^@["\047]\r?\n/)) return 0
  e = index(substr(s, i + 2), "\n" d "@")
  if (e) { seg = seg "\001"; i += e + 3 }
  return e
}
function backtick() { if (nested && !open[nested]) leave(); else enter(0) }
{
  s = $0; n = length(s); q = ""; seg = ""; waiting = 0; bol = 1; nested = 0
  for (i = 1; i <= n; i++) {
    c = substr(s, i, 1); d = substr(s, i + 1, 1)
    if (q == "'") { if (c == "'") q = ""; else seg = seg (c ~ /[ \t\n]/ ? "\001" : c); continue }
    if (q == "\"") {
      if (c == (ps ? "`" : "\\") && d ~ /["\\$`]/) { seg = seg d; i++; continue }
      if (c == "$" && d == "(") { enter(1); i++; continue }
      if (c == "`" && !ps) { backtick(); continue }
      if (c == "\"") q = ""; else seg = seg (c ~ /[ \t\n]/ ? "\001" : c)
      continue
    }
    if (c == (ps ? "`" : "\\") && (d == "\n" || (d == "\r" && substr(s, i + 2, 1) == "\n"))) { seg = seg " "; i += (d == "\r") ? 2 : 1; continue }
    if (c == (ps ? "`" : "\\") && d != "") { seg = seg d; i++; continue }
    if (c == "`") { backtick(); continue }
    if (c == "$" && d == "(") { enter(1); i++; continue }
    if (ps && c == "@" && here_string()) continue
    if (c == "'" || c == "\"") { q = c; continue }
    if (c == "#" && (i == 1 || substr(s, i - 1, 1) ~ /[ \t\n;&|()]/)) {
      while (i < n && substr(s, i + 1, 1) != "\n") i++
      continue
    }
    if (c == "<" && d == "<" && heredoc()) continue
    if (c == "\n") { flush(); if (waiting) skip_heredocs(); bol = i + 1; continue }
    if (nested && open[nested] && c == "(") open[nested]++
    if (nested && open[nested] && c == ")" && --open[nested] == 0) { leave(); continue }
    if (c ~ /[;&|()]/) { flush(); continue }
    if (c ~ /[ \t\r]/) { seg = seg " "; continue }
    seg = seg c
  }
  while (nested) leave()
  flush()
}

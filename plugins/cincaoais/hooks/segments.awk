BEGIN { RS = "\001\001\001"; ORS = "" }
function flush() { sub(/^ +/, "", seg); sub(/ +$/, "", seg); if (seg != "") print seg "\n"; seg = "" }
{
  s = $0; n = length(s); q = ""; seg = ""
  for (i = 1; i <= n; i++) {
    c = substr(s, i, 1); d = substr(s, i + 1, 1)
    if (q == "'") { if (c == "'") q = ""; else seg = seg (c ~ /[ \t\n]/ ? "\001" : c); continue }
    if (q == "\"") {
      if (c == "\\" && d == "\"") { seg = seg d; i++; continue }
      if (c == "\"") q = ""; else seg = seg (c ~ /[ \t\n]/ ? "\001" : c)
      continue
    }
    if ((c == "\\" || c == "`") && (d == "\n" || (d == "\r" && substr(s, i + 2, 1) == "\n"))) { seg = seg " "; i += (d == "\r") ? 2 : 1; continue }
    if (c == "\\" && d != "") { seg = seg d; i++; continue }
    if (c == "'" || c == "\"") { q = c; continue }
    if (c ~ /[;&|()\n]/) { flush(); continue }
    if (c ~ /[ \t\r]/) { seg = seg " "; continue }
    seg = seg c
  }
  flush()
}

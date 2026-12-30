# Both inputs are canonical, with one function per line, sorted by ID.
# Read complete parts at depth two. Local names can be part names too.
BEGIN { print "(change " base " (task " task ")" }
FNR == 1 { next }
NR == FNR { id[FNR] = $2; last = FNR }
{
    if ($1 != "(fn" || $2 != id[FNR]) { bad = 1; exit }
    depth = part = 0
    for (i = 1; i <= length($0); i++) {
        c = substr($0, i, 1)
        if (c == "(" && ++depth == 2) start = i
        if (c == ")" && --depth == 1) {
            value = substr($0, start, i-start+1)
            part++
            if (NR == FNR) old[FNR,part] = value
            else if (old[FNR,part] != value) print "  (set " $2 " " value ")"
        }
    }
    if (depth || part != 4) { bad = 1; exit }
}
END {
    if (bad || FNR != last) exit 1
    print ")"
}

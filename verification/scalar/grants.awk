# Issued tasks refer to resolved IDs. Check a definition only once, using
# its signature to select the proof if any grant changes its behavior.
FILENAME == ARGV[1] { method[$1] = ($4 == "compare" ? "s" : "p"); next }
{
    for (i = 1; i <= NF; i++) if ($i == "(write") {
        id = $(i+1)
        if (!(id in method)) { bad = 1; exit 1 }
        if (!(id in selected)) order[++n] = id
        if (!selected[id]) selected[id] = "l"
        if ($(i+2) != "label)") selected[id] = method[id]
    }
}
END {
    if (!n || bad) exit 1
    for (i = 1; i <= n; i++) print order[i], selected[order[i]]
}

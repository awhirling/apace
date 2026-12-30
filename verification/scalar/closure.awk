# Compiler B already checked the canonical records, bindings and acyclicity.
# Collect only actual calls. The Apace worker resolves each call again by ID.
$1 == "(fn" { source[$2] = $0 }
function visit(id,    i, n, w, name, dst) {
    if (seen[id]) return
    if (!length(source[id]) || ++size > 32) exit 1
    seen[id] = 1
    n = split(source[id], w, " ")
    for (i = 1; i <= n; i++) {
        if (w[i] == "(use") {
            dst = w[i+2]
            sub(/\)$/, "", dst)
            bound[id,w[i+1]] = dst
        } else if (w[i] == "(call") {
            name = w[i+1]
            sub(/\)+$/, "", name)
            visit(bound[id,name])
        }
    }
    order[++count] = id
}
END {
    visit(target)
    print source[target]
    for (i = 1; i < count; i++) print source[order[i]]
}

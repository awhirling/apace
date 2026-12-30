# The Apace worker resolves each call again by ID.
$1 == "(fn" { source[$2] = $0 }
function visit(id,    i, n, dst) {
    if (seen[id]) return
    if (!length(source[id]) || ++size > 32) exit 1
    seen[id] = 1
    n = dependencies(source[id], dst, 0)
    for (i = 1; i <= n; i++) visit(dst[i])
    order[++count] = id
}
END {
    visit(target)
    print source[target]
    for (i = 1; i < count; i++) print source[order[i]]
}

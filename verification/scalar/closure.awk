# The Apace checker resolves each call again by ID. Batch planning starts
# with an ordered selection followed by a single compiler-checked program.
batch && FILENAME == ARGV[1] {
    if ($4 == "compare") {
        selected[++requests] = $1
        queued[$1] = 1
    }
    next
}
$1 == "(fn" || $1 == "(type" {
    if ($1 == "(fn") {
        source[$2] = $0
        label[$2] = substr($4, 1, length($4)-1)
    }
    if (!batch && ($2 == target || $4 == target ")")) {
        chosen = $2
        matches++
    }
}
function visit(id,    i, n, dst) {
    if (seen[id] == target) return 1
    if (!(id in source) || ++size > 32) return 0
    seen[id] = target
    if (!(id in degree)) {
        n = degree[id] = dependencies(source[id], dst, 0)
        for (i = 1; i <= n; i++) edge[id,i] = dst[i]
    }
    for (i = 1; i <= degree[id]; i++) if (!visit(edge[id,i])) return 0
    order[++count] = id
    return 1
}
function emit(id) {
    print source[id]
    if (heading) print id, label[id] > heading
}
END {
    if (!batch) {
        if (!matches) exit 3
        if (matches > 1) exit 4
        if (!(chosen in source)) exit 5
        target = chosen
        if (!visit(target)) exit 6
        emit(target)
        for (i = 1; i < count; i++) emit(order[i])
        exit
    }
    for (r = 1; r <= requests; r++) {
        target = selected[r]
        if (!(target in source)) exit 2
        count = size = 0
        # A closure over the size limit falls back to a single check.
        if (!visit(target)) continue
        printf "%s %s %s", plan, target, label[target]
        for (i = 1; i < count; i++) {
            printf " %s", order[i]
            if (!queued[order[i]]) {
                queued[order[i]] = 1
                selected[++requests] = order[i]
            }
        }
        print ""
    }
}

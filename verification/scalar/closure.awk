# The Apace worker resolves each call again by ID. A batch supplies the
# ordered selection first, followed by one compiler-checked canonical file.
batch && FILENAME == ARGV[1] {
    if ($4 == "compare" || (!plan && ($4 == "product" || (side == "draft" && $3 == "extracted")))) {
        selected[++requests] = $1
        queued[$1] = 1
    }
    next
}
$1 == "(fn" { source[$2] = $0; label[$2] = $4 }
function visit(id,    i, n, dst) {
    if (seen[id] == target) return 1
    if (!length(source[id]) || ++size > 32) return 0
    seen[id] = target
    if (!(id in degree)) {
        n = degree[id] = dependencies(source[id], dst, 0)
        for (i = 1; i <= n; i++) edge[id,i] = dst[i]
    }
    for (i = 1; i <= degree[id]; i++) if (!visit(edge[id,i])) return 0
    order[++count] = id
    return 1
}
# Write each referenced definition once, even when a large helper has
# hundreds of callers. The request lists contain only canonical IDs.
function store(id) {
    if (saved[id]) return
    if (id !~ /^@[0-9a-f]+$/ || length(id) != 33) exit 2
    print source[id] > id
    close(id)
    saved[id] = 1
}
END {
    if (!batch) {
        if (!visit(target)) exit 1
        print source[target]
        for (i = 1; i < count; i++) print source[order[i]]
        exit
    }
    for (r = 1; r <= requests; r++) {
        target = selected[r]
        if (!(target in source)) exit 2
        count = size = 0
        # The same traversal supplies the batch worker with each root
        # and the complete, ordered closure of every reachable helper.
        if (plan) {
            if (!visit(target)) continue
            printf "%s %s %s", plan, target, substr(label[target], 1, length(label[target])-1)
            for (i = 1; i < count; i++) {
                printf " %s", order[i]
                if (!queued[order[i]]) {
                    queued[order[i]] = 1
                    selected[++requests] = order[i]
                }
            }
            print ""
            continue
        }
        file = target ".list"
        if (!visit(target)) print "limit" > file
        else {
            store(target)
            list = target
            for (i = 1; i < count; i++) {
                store(order[i])
                list = list " " order[i]
            }
            print label[target], list > file
        }
        close(file)
    }
}

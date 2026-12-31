# Read the two compiler-checked canonical streams. A changed function is
# already a root, so a path that switches snapshots at one adds no extra
# callers. Unchanged definitions have identical edges on both sides.
FNR == 1 {
    if ($0 != "(apace 0)") exit 2
    side++
    next
}
{
    if ($1 != "(fn" && $1 != "(type") exit 2
    id = $2
    present[id] = 1
    record[side,id] = $0
    if ($1 == "(fn" && substr($0, 1, index($0, " (require ")) ~ /\((array|pair|option) | @[^ ]+\)/)
        product[id] = 1
    kind[side,id] = $1
    label[id] = substr($4, 1, length($4)-1)
    export_name[side,id] = ($5 == "(export" ? $6 : "")
    n = dependencies($0, dst, 1)
    for (i = 1; i <= n; i++) {
        d = dst[i]
        if (!linked[d,id]++) back[d,++degree[d]] = id
    }
}
function reason(id,    a,b) {
    if (!length(record[1,id])) {
        # Only private functions called from the draft qualify. The compiler
        # rejects cycles, so a chain of extracted functions ends at an old ID.
        if (preserve && kind[2,id] == "(fn" && !export_name[2,id] && degree[id]) {
            role[id] = "extracted"
            return product[id] ? "prove" : "check"
        }
        return "new_definition"
    }
    if (!length(record[2,id])) return "removed_definition"
    if (kind[1,id] != kind[2,id]) return "definition_kind"
    if (preserve && role[id] == "edited") {
        a = record[1,id]
        b = record[2,id]
        # Strip only the leading display label. Keep every resolved use,
        # export, contract, shape and body byte in the comparison.
        sub(/ \(label [^ ]+\)/, "", a)
        sub(/ \(label [^ ]+\)/, "", b)
        if (a == b) return "label"
    }
    if (kind[1,id] == "(type") return "record"
    if (export_name[1,id] != export_name[2,id]) return "export"
    if (product[id]) return "product"
    return "compare"
}
END {
    if (side != 2) exit 2
    for (id in present) if (record[1,id] != record[2,id]) {
        role[id] = "edited"
        queue[++last] = id
    }
    for (first = 1; first <= last; first++) {
        d = queue[first]
        for (i = 1; i <= degree[d]; i++) {
            id = back[d,i]
            if (id in role) continue
            role[id] = "dependent"
            queue[++last] = id
        }
    }
    for (id in role) {
        action = reason(id)
        print id, label[id], role[id], action
    }
}

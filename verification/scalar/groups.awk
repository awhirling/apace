# Every plan lists the target first, then all reachable helpers in
# dependency order. Keep base and draft independent even for identical IDs.
FILENAME == "states" {
    verdict[$1] = $2
    if ($2 == "blocked") evidence[$1] = substr($0, length($1) + length($2) + 3)
    next
}
FILENAME == "plans" {
    key = $1 "." $2
    name[key] = $3
    degree[key] = NF - 3
    for (i = 4; i <= NF; i++) {
        helper = $1 "." $i
        edge[key,i-3] = helper
        if (!needed[helper]++) pending[++total] = helper
    }
    next
}
FILENAME != "ordered" {
    if ($1 == "(fn") {
        side = FILENAME == "base.canon" ? "base" : "draft"
        source[side "." $2] = $0
    }
    next
}
$4 == "compare" {
    left = "base." $1
    right = "draft." $1
    # As in a single check, select both closures before checking any
    # helpers. Report the first failed base dependency before the draft.
    if (left in name && (!both || right in name)) {
        problem = ""
        a = group(left)
        b = both && length(a) ? group(right) : ""
        if (problem != "") {
            print $1, problem, name[problem], evidence[problem] > "blocked"
            $4 = "blocked"
        } else if (length(a) && (!both || length(b)) &&
                send($1, name[left], a b, degree[left] || (both && degree[right])))
            $4 = "ready"
    }
}
{print}
function group(key,    i, text, helper) {
    if (!(key in name) || !(key in source)) return ""
    text = source[key] "\n"
    if (!degree[key]) return text
    for (i = 1; i <= degree[key]; i++) {
        helper = edge[key,i]
        if (verdict[helper] != "established") {
            if (verdict[helper] == "blocked") problem = helper
            return ""
        }
        text = text source[helper] "\n"
        if (length(text) > 65536) return ""
    }
    return "(\n" text ")\n"
}
function send(id, label, body, calls,    extra, text) {
    extra = calls ? " call" : ""
    if (index(body, "(loop ")) extra = " call loop range next stop finish"
    text = "(" keywords extra ")\n" body
    if (length(text) > 65536 || index(text, "\036")) return 0
    if (n == 64 || size + 1 + length(text) > 65536) flush()
    if (n) { printf "%c", 30 > request; size++ }
    if (!n) {
        request = "request." ++chunk
        keys = "keys." chunk
    }
    printf "%s", text > request
    print id, label > keys
    size += length(text)
    n++
    return 1
}
function flush() {
    if (!n) return
    close(request)
    close(keys)
    print chunk, n > "chunks"
    size = n = 0
}
END {
    if (proofs) {
        for (j = 1; j <= total; j++) {
            key = pending[j]
            if (verdict[key] != "") continue
            body = group(key)
            if (length(body)) send(key, name[key], body, 1)
        }
    }
    flush()
}

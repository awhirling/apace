# Compiler-checked leaf functions can share a worker process. Preserve the
# base name in the nested report even when the draft renamed a definition.
FILENAME != ARGV[ARGC-1] {
    if ($1 == "(fn" && !index($0,"(call ")) {
        if (FILENAME == ARGV[1]) {
            base[$2] = $0
            name[$2] = substr($4, 1, length($4)-1)
        } else draft[$2] = $0
    }
    next
}
$4 == "compare" && ($1 in base) && (!both || ($1 in draft)) {
    body = base[$1] "\n"
    if (both) body = body draft[$1] "\n"
    extra = index(body,"(loop ") ? " call loop range next stop finish" : ""
    text = "(" keywords extra ")\n" body
    if (length(text) <= 65536 && !index(text, "\036")) {
        if (n == 64 || size + 1 + length(text) > 65536) flush()
        if (n) { printf "%c", 30 > request; size++ }
        if (!n) {
            request = "request." ++chunk
            keys = "keys." chunk
        }
        printf "%s", text > request
        print $1, name[$1] > keys
        size += length(text)
        n++
        $4 = "ready"
    }
}
{print}
function flush() {
    if (!n) return
    close(request)
    close(keys)
    print chunk, n > "chunks"
    size = n = 0
}
END {flush()}

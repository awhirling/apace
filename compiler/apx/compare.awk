# Reconstruct the expected image from the original Linux expansion.
# Read one revision 0 row at a time. Never interpret the candidate bytes.
function fail() {
    failed = 1
    exit 1
}
function word(n,    i, h) {
    if (n < 0) n += 4294967296
    for (i = 0; i < 4; ++i) {
        h = h sprintf("%02x", n % 256)
        n = int(n / 256)
    }
    return h
}
function take(n,    chunk, value) {
    while (length(buf) < 2*n) {
        if ((getline chunk < elf) != 1) fail()
        buf = buf chunk
    }
    value = substr(buf, 1, 2*n)
    buf = substr(buf, 1 + 2*n)
    return value
}
# A template's fault branch ends at byte end relative to this row.
# ELF file offset 321 corresponds to text+10. All non-fault displacements
# stay unchanged because the function bodies move together.
function relocate(end, status,    i, p, old, replacement) {
    i = status - 67
    p = 2*(end - 4) + 1
    old = word(271 + 10*i - (311 + pc + end))
    if (i < 0 || i > 4 || ("x" substr(code, p, 8)) != ("x" old)) fail()
    replacement = word(2*i - (pc + end))
    code = substr(code, 1, p - 1) replacement substr(code, p + 8)
}
BEGIN {
    sizes["set"]=10; sizes["guard"]=14; sizes["ifz"]=14; sizes["ifnz"]=14
    sizes["jump"]=5; sizes["call"]=5; sizes["r"]=1; sizes["not"]=15
    sizes["eq"]=26; sizes["le"]=26; sizes["gt"]=26
    sizes["add32"]=26; sizes["sub32"]=26; sizes["mul32"]=26
    sizes["add8"]=37; sizes["sub8"]=37; sizes["mul8"]=37
    sizes["fill32"]=19; sizes["at8"]=32; sizes["at32"]=31
    sizes["check"]=18; sizes["write8"]=19; sizes["write32"]=19
    sizes["head"]=20; sizes["inc"]=6
    pc=10; first=0; stack=8
}
NR == 1 {
    if ($1 != "plan" || $2 != 0 || NF != 7 || length(id) != 32) fail()
    n=$3; m=$4; workspace=$5; base=$6; run=$7
    if (substr(take(321), 1, 8) != "7f454c46") fail()
    next
}
{
    row = NR - 2
    if (row == run) entry = pc
    op = $1
    size = sizes[op]
    if (op == "copy") size = ($4 == 1 ? 12 : 19)
    if (op == "fill8") size = ($3 % 4 ? 29 : 19)
    if (!size) fail()
    code = take(size)
    if (op == "guard") relocate(14, $3)
    if (op == "check" || op == "at8" || op == "at32") relocate(18, 71)
    if (op ~ /^(add|sub|mul)(8|32)$/) {
        relocate(20, 70)
        if (size == 37) relocate(31, 70)
    }
    if (op == "call") {
        if (!($2 in costs)) fail()
        if (costs[$2] + 8 > stack) stack = costs[$2] + 8
    }
    if (op == "r") {
        costs[first] = stack
        first = row + 1
        stack = 8
    }
    print code > body
    pc += size
}
END {
    if (failed || !(run in costs) || entry < 10 || costs[run] > 8192) exit 1
    adapter = take(149)
    # The adapter call starts at byte 65. Its target must be the run row.
    call = "e8" word(entry - (pc + 70))
    if (substr(adapter, 131, 10) != call || length(buf) || (getline extra < elf) != 0) exit 1
    print "41505800" word(0) word(1) word(1) word(pc) word(entry) word(workspace) word(costs[run])
    print word(base) word(n) word(m) word(0) id "0f0b0f0b0f0b0f0b0f0b"
}

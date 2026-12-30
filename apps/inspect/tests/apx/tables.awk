# Construct a declaration from the requested dimensions and predict the
# entire report. Each entry has a single byte of inert data after the traps.
function word(n) {
    printf "%c%c%c%c", n%256, int(n/256)%256, int(n/65536)%256, int(n/16777216) > image
}
function bytes(n) { return sprintf("%.0f %s", n, n == 1 ? "byte" : "bytes") }
BEGIN {
    message = 268435432
    text = 10 + 2 + sites
    printf "APX%c", 0 > image
    word(1); word(1); word(2); word(text)
    word(message); word(slots); word(sites); word(1); word(0)
    print "APX 1   x86-64   service/0   prefix/0"
    print "message " bytes(message) "   text " bytes(text)

    for (i = 0; i < slots; i++) {
        limit = i == slots-1 ? 4294967295 : i+1
        word(1); word(limit)
        print "slot " i "   write/0   up to " bytes(limit) " per request"
    }
    # Reverse the slot order. With fewer sites, leave early slots unused.
    for (i = 0; i < sites; i++) {
        slot = slots-1 - i%slots
        limit = slot == slots-1 ? message : slot+1
        word(slot); word(limit)
        print "site " i "   slot " slot "   up to " bytes(limit) "   resume row " (2+i)
    }
    print ""
    for (i = 0; i < 2+sites; i++) {
        # The last two resume ranges may share a definition ID.
        id = sites > 1 && i == sites+1 ? i-1 : i
        for (j = 0; j < 14; j++) printf "%c", 0 > image
        printf "%c%c", int(id/256), id%256 > image
        role = i == 0 ? "turn" : i == 1 ? "commit" : "resume"
        space = i == 0 ? 268435456 : 20
        stack = i == sites+1 ? 8192 : 8
        word(10+i); word(space); word(stack)
        printf "%-9s@%032x   text[%d,%d)   workspace %d   stack %d\n", role, id, 10+i, 11+i, space, stack
    }
    for (i = 0; i < 5; i++) printf "%c%c", 15, 11 > image
    for (i = 0; i < 2+sites; i++) printf "%c", 0 > image
}

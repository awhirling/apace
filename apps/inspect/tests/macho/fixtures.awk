# Write little-endian load commands and inert payloads. The short fixtures
# have fixed offsets so each test can change one field independently.
function word(n) {
    printf "%c%c%c%c", n%256, int(n/256)%256, int(n/65536)%256, int(n/16777216)%256 > image
}
function quad(n) { word(n); word(int(n/4294967296)) }
function name(s,    i) {
    printf "%s", s > image
    for (i = length(s); i < 16; i++) printf "%c", 0 > image
}
function header(kind, commands, size) {
    word(4277009103); word(16777228); word(0); word(kind)
    word(commands); word(size); word(0); word(0)
}
function segment(label, addr, size, start, bytes, prot, count) {
    word(25); word(72 + 80*count); name(label)
    quad(addr); quad(size); quad(start); quad(bytes)
    word(prot); word(prot); word(count); word(0)
}
function section(label, parent, addr, bytes, start, align, relocs, count, kind) {
    name(label); name(parent); quad(addr); quad(bytes)
    word(start); word(align); word(relocs); word(count)
    word(kind); word(0); word(0); word(0)
}
function skip() { word(1911); word(8) }

BEGIN {
    if (image == "object") {
        # Segment at 32, sections at 104 and 184, symbol command at 264.
        header(1, 2, 256)
        segment("", 0, 9, 288, 8, 7, 2)
        section("__text", "__TEXT", 0, 8, 288, 2, 296, 1, 0)
        section("__bss", "__DATA", 8, 1, 0, 0, 0, 0, 1)
        word(2); word(24); word(304); word(1); word(320); word(8)
        quad(0); quad(0)
        word(1); word(270); quad(0)
        printf "%c_alpha%c", 0, 0 > image
    } else if (image == "executable") {
        # Page zero spans 4 GiB. The text section starts just after LC_MAIN.
        header(2, 4, 256)
        segment("__PAGEZERO", 0, 4294967296, 0, 0, 0, 0)
        segment("__TEXT", 4294967296, 16384, 0, 296, 5, 1)
        section("__text", "__TEXT", 4294967296+288, 8, 288, 2, 0, 0, 0)
        skip()
        word(2147483688); word(24); quad(288); quad(0)
        quad(0)
    } else if (image == "table") {
        # A variable number of ordinary unknown commands, then one segment.
        size = 8*(commands-1) + 72 + 80*sections
        header(1, commands, size)
        for (i = 1; i < commands; i++) skip()
        segment("", 0, sections, 32+size, sections, 3, sections)
        print "Mach-O 64   arm64   object"
        for (i = 0; i < sections; i++) {
            start = 32 + size + i
            section("__row" i, "__DATA", i, 1, start, 0, 0, 0, 0)
            print "__DATA,__row" i "   file+" start "   1 byte   0 relocations"
        }
        for (i = 0; i < sections; i++) printf "%c", 0 > image
    } else exit 1
}

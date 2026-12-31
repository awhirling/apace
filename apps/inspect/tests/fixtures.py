"""Inert APX and Mach-O data, with independently constructed report rows."""
from pathlib import Path
from struct import pack


ROOT = Path(__file__).resolve().parents[3]
LIMIT = 16 * 1024 * 1024


def fixture(name):
    return bytes.fromhex((ROOT / "docs/fixtures" / name).read_text())


def patch(image, *edits):
    """Apply offset, hex pairs without ever changing the fixture length."""
    result = bytearray(image)
    for offset, field in edits:
        replacement = bytes.fromhex(field)
        if offset < 0 or offset + len(replacement) > len(result):
            raise ValueError(f"Field outside image at {offset}")
        result[offset:offset + len(replacement)] = replacement
    return bytes(result)


def byte_count(count):
    return f"{count} byte" if count == 1 else f"{count} bytes"


def service(slots, sites):
    message = 268435432
    text = 12 + sites
    data = bytearray(pack("<4s9I", b"APX", 1, 1, 2, text, message, slots, sites, 1, 0))
    rows = ["APX 1   x86-64   service/0   prefix/0",
            f"message {byte_count(message)}   text {byte_count(text)}"]
    report = dict(format="APX", version=1, arch="x86-64", interface="service/0",
                  progress="prefix/0", message=message, text=text, slots=[], sites=[], entries=[])
    for i in range(slots):
        limit = 0xffffffff if i == slots - 1 else i + 1
        data.extend(pack("<II", 1, limit))
        rows.append(f"slot {i}   write/0   up to {byte_count(limit)} per request")
        report["slots"].append(dict(index=i, protocol="write/0", limit=limit))
    # Reverse the slot order. With fewer sites, leave early slots unused.
    for i in range(sites):
        slot = slots - 1 - i % slots
        limit = message if slot == slots - 1 else slot + 1
        data.extend(pack("<II", slot, limit))
        rows.append(f"site {i}   slot {slot}   up to {byte_count(limit)}   resume row {2+i}")
        report["sites"].append(dict(index=i, slot=slot, limit=limit, resume=2+i))
    rows.append("")
    for i in range(2 + sites):
        # The last two resume ranges may share a definition ID.
        key = i - 1 if sites > 1 and i == sites + 1 else i
        role = "turn" if i == 0 else "commit" if i == 1 else "resume"
        space = 268435456 if i == 0 else 20
        stack = 8192 if i == sites + 1 else 8
        data.extend(key.to_bytes(16, "big"))
        data.extend(pack("<III", 10+i, space, stack))
        rows.append(f"{role:<9}@{key:032x}   text[{10+i},{11+i})   workspace {space}   stack {stack}")
        report["entries"].append(dict(role=role, id=f"@{key:032x}", start=10+i, end=11+i,
                                      workspace=space, stack=stack))
    data.extend(b"\x0f\x0b" * 5 + bytes(2 + sites))
    return bytes(data), ("\n".join(rows) + "\n").encode(), report


def header(kind, commands, size):
    return pack("<8I", 0xfeedfacf, 0x100000c, 0, kind, commands, size, 0, 0)


def segment(label, addr, size, start, length, prot, count):
    return pack("<II16s4Q4I", 25, 72 + 80 * count, label, addr, size, start, length,
                prot, prot, count, 0)


def section(label, parent, addr, size, start, align=0, relocs=0, count=0, kind=0):
    return pack("<16s16sQQ8I", label, parent, addr, size, start, align, relocs, count,
                kind, 0, 0, 0)


SKIP = pack("<II", 1911, 8)


def object_image():
    # Segment at 32, sections at 104 and 184, symbol command at 264.
    return (header(1, 2, 256)
            + segment(b"", 0, 9, 288, 8, 7, 2)
            + section(b"__text", b"__TEXT", 0, 8, 288, 2, 296, 1)
            + section(b"__bss", b"__DATA", 8, 1, 0, kind=1)
            + pack("<6IQQIIQ", 2, 24, 304, 1, 320, 8, 0, 0, 1, 270, 0)
            + b"\0_alpha\0")


def executable_image():
    # Page zero spans 4 GiB. The text section starts just after LC_MAIN.
    base = 1 << 32
    return (header(2, 4, 256)
            + segment(b"__PAGEZERO", 0, base, 0, 0, 0, 0)
            + segment(b"__TEXT", base, 16384, 0, 296, 5, 1)
            + section(b"__text", b"__TEXT", base+288, 8, 288, 2)
            + SKIP + pack("<IIQQQ", 0x80000028, 24, 288, 0, 0))


def section_table(commands, sections):
    # A variable number of ordinary unknown commands, then one segment.
    size = 8 * (commands - 1) + 72 + 80 * sections
    data = bytearray(header(1, commands, size) + SKIP * (commands - 1))
    data.extend(segment(b"", 0, sections, 32+size, sections, 3, sections))
    rows = ["Mach-O 64   arm64   object"]
    report = dict(format="Mach-O", bits=64, arch="arm64", kind="object", sections=[])
    for i in range(sections):
        start = 32 + size + i
        label = f"__row{i}"
        data.extend(section(label.encode(), b"__DATA", i, 1, start))
        rows.append(f"__DATA,{label}   file+{start}   1 byte   0 relocations")
        report["sections"].append(dict(segment="__DATA", section=label,
                                       offset=start, size=1, relocations=0))
    data.extend(bytes(sections))
    return bytes(data), ("\n".join(rows) + "\n").encode(), report

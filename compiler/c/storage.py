#!/usr/bin/env python3
"""Read the fixed writable segment or section emitted by C before linking."""

import sys
from pathlib import Path


def storage_bytes(path):
    with Path(path).open("rb") as image:
        header = image.read(232)
    if (header.startswith(b"\x7fELF\x02\x01")
            and header[120:128] == bytes.fromhex("01000000 06000000")):
        # Second ELF64 program header, PT_LOAD with PF_R | PF_W.
        offset = 160
    elif (header.startswith(bytes.fromhex("cffaedfe 0c000001 00000000 01000000"))
          and header[184:190] == b"__bss\0" and header[200:207] == b"__DATA\0"):
        # Second section of the ARM64 Mach-O object.
        offset = 224
    else:
        raise ValueError("Unrecognized C image")
    if header[offset + 4:offset + 8] != bytes(4):
        raise ValueError("Invalid storage size")
    return int.from_bytes(header[offset:offset + 4], "little")


def main():
    usage = f"Usage: {sys.argv[0]} C_IMAGE [MAX_WRITABLE_BYTES]"
    if len(sys.argv) not in (2, 3) or not Path(sys.argv[1]).is_file():
        print(usage, file=sys.stderr)
        return 2
    try:
        size = storage_bytes(sys.argv[1])
    except (ValueError, OSError):
        print(usage, file=sys.stderr)
        return 2
    if len(sys.argv) == 3:
        budget = sys.argv[2]
        if not budget.isascii() or not budget.isdigit():
            print(usage, file=sys.stderr)
            return 2
        # A valid image always fits in 10 decimal digits.
        digits = budget.lstrip("0") or "0"
        if len(digits) <= 10 and size > int(digits):
            print(f"Needs {size} bytes of writable storage, above the {budget} byte budget.",
                  file=sys.stderr)
            return 1
    print(size)
    return 0


if __name__ == "__main__":
    sys.exit(main())

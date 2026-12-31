#!/usr/bin/env python3
"""Inspect synthetic Mach-O data without linking or executing any fixture."""
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from checks import Cases, arguments, equal
from fixtures import executable_image, object_image, section_table


OBJECT = b"""Mach-O 64   arm64   object
__TEXT,__text   file+288   8 bytes   1 relocation
__DATA,__bss   zero-fill   1 byte   0 relocations
"""
EXECUTABLE = b"""Mach-O 64   arm64   executable   entry file+288
__TEXT,__text   file+288   8 bytes   0 relocations
"""


def main():
    args = arguments()
    cases = Cases(args.inspector, b"Invalid Mach-O input\n", b"Unsupported Mach-O input\n")
    obj = object_image()
    exe = executable_image()
    equal(len(obj), 328, "object length")
    equal(len(exe), 296, "executable length")
    for label, image, expected in [("object", obj, OBJECT), ("executable", exe, EXECUTABLE)]:
        cases.check(image, expected, label)
        # The combined reader dispatches only after the four-byte magic.
        sizes = [4, 8, 16, 31, 32, 39, 103, 176, 256, 287, 288, 295]
        if label == "object":
            sizes.extend([296, 303, 319, 320, 327])
        for n in range(4, len(image)) if args.all_prefixes else sizes:
            cases.check(image[:n], cases.invalid, f"{label} truncated to {n} bytes")
        cases.edit(image, cases.unsupported, (4, "07000001"))
        cases.edit(image, cases.unsupported, (12, "06000000"))
        # Command count, total length and per-command size must agree.
        cases.invalid_fields(image, [(16, "00000000"), (16, "ffffffff"), (20, "ffffffff"),
                                     (20, "08010000"), (36, "00000000"), (36, "f8ffffff")])

    # Segment and section file/VM bounds, including their high words.
    cases.invalid_fields(obj, [
        (16, "01000000"), (36, "e0000000"), (64, "08"), (72, "ffffffff"), (76, "01"),
        (80, "07"), (84, "01"), (96, "ffffffff"), (136, "01"), (140, "01"),
        (144, "ffffffff"), (148, "01"), (152, "21010000"), (156, "20"), (216, "09"), (224, "02")])
    # Both 16-byte names must print unambiguously as a single report row.
    for offset in (104, 120):
        cases.invalid_fields(obj, [(offset, value) for value in ("00", "0a", "1b", "2c", "7f", "ff")])
        cases.edit(obj, cases.invalid, (offset+7, "78"))
    cases.edit(obj, OBJECT.replace(b"__text", b"__section_012345"), (104, "5f5f73656374696f6e5f303132333435"))
    # A relocation occupies eight bytes, a symbol sixteen. Each table may
    # end exactly at EOF. Crossing that boundary must suppress the entire report.
    for moved, offset in [(obj + obj[296:304], 160), (obj + obj[304:320], 272)]:
        cases.edit(moved, OBJECT, (offset, "48010000"))
        cases.invalid_fields(moved, [(offset, "49010000"), (offset+4, "ffffffff")])
    cases.invalid_fields(obj, [(280, "41010000"), (284, "09000000")])
    # The skipped command must be aligned and fit. Check LC_MAIN separately.
    cases.invalid_fields(exe, [(260, "04"), (260, "0c"), (260, "30000000"), (264, "77070000"),
                               (268, "10"), (272, "28010000"), (276, "01"), (164, "01"), (212, "00")])
    cases.edit(exe, EXECUTABLE.replace(b"entry file+288", b"entry file+292"), (272, "24010000"))

    for commands, sections in [(1, 0), (1, 1), (1024, 1024), (1, 1025), (1025, 1)]:
        data, rows, _ = section_table(commands, sections)
        equal(len(data), 32 + 8*(commands-1) + 72 + 81*sections, "table length")
        valid = commands <= 1024 and 1 <= sections <= 1024
        cases.check(data, rows if valid else cases.invalid, f"{commands} commands and {sections} sections")
    print(f"Mach-O inspector passed {cases.count} cases.")


if __name__ == "__main__":
    main()

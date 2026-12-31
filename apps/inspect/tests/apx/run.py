#!/usr/bin/env python3
"""Only the supplied inspector runs. APX images remain input data."""
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from checks import Cases, arguments, equal
from fixtures import LIMIT, fixture, patch, service


def main():
    args = arguments()
    cases = Cases(args.inspector, b"Invalid APX image\n", b"Unsupported APX image\n")
    invalid, unsupported = cases.invalid, cases.unsupported
    reverse = fixture("reverse.apx.hex")
    writer = fixture("service/writer.apx.hex")
    equal(len(reverse), 1345, "reverse length")
    equal(len(writer), 331, "writer length")
    reverse_text = (HERE / "reverse.txt").read_bytes()
    writer_text = (HERE / "writer.txt").read_bytes()

    for label, image, expected, text in [("reverse", reverse, reverse_text, 64),
                                         ("writer", writer, writer_text, 140)]:
        cases.check(image, expected, label)
        sizes = [0, 1, 3, 4, 7, 8, 16, 39, 40, 48, 56, 63, 64, 73, 74]
        sizes += [1344] if label == "reverse" else [84, 112, 139, 140, 149, 150, 330]
        for n in range(len(image)) if args.all_prefixes else sizes:
            cases.check(image[:n], invalid, f"{label} truncated to {n} bytes")
        cases.check(image + b"\0", invalid, f"{label} with trailing byte")
        cases.invalid_fields(image, [(0, "00"), (3, "01"), (16, "ffffffff"), (16, "00000000")])
        for offset in (4, 8, 12):
            cases.edit(image, unsupported, (offset, "ffffffff"))
        # Every byte of every designated trap must be present.
        cases.invalid_fields(image, [(text+i, "00") for i in range(10)])

    cases.edit(reverse, unsupported, (44, "00000080"))
    cases.invalid_fields(reverse, [
        (20, "08000000"), (20, "01050000"), (24, "28"), (24, "3d"), (24, "04000010"),
        (28, "00"), (28, "0c"), (28, "0820"), (32, "19"), (32, "40"),
        (36, "ffffffff"), (40, "ffffffff")])
    # Both capacities fit without padding, but not after independent rounding.
    cases.edit(reverse, invalid, (24, "28"), (36, "01"), (40, "01"))
    expected = reverse_text.replace(b"2 bytes   output up to 2 bytes", b"1 byte   output up to 4 bytes")
    cases.edit(reverse, expected.replace(b"workspace 60", b"workspace 44"),
               (24, "2c"), (36, "01"), (40, "04"))
    expected = reverse_text.replace(b"text+485", b"text+486").replace(b"input up to 2", b"input up to 3")
    cases.edit(reverse, expected.replace(b"stack 16", b"stack 8"),
               (20, "e6010000"), (36, "03"), (28, "08"))
    # Frame ends exactly at the workspace ceiling. No actual workspace is needed.
    expected = reverse_text.replace(b"text+485", b"text+1280").replace(b"workspace 60", b"workspace 268435456")
    cases.edit(reverse, expected.replace(b"stack 16", b"stack 8192"),
               (20, "00050000"), (24, "00000010"), (28, "0020"), (32, "ecffff0f"))
    cases.edit(reverse, invalid, (24, "00000010"), (32, "f0ffff0f"))
    # Zero-length arrays still need three words. One text byte after the traps suffices.
    expected = reverse_text.replace(b"text+485", b"text+10").replace(b"2 bytes", b"0 bytes")
    minimal = patch(reverse, (16, "0b000000"), (20, "0a000000"), (24, "0c"),
                    (32, "00"), (36, "00"), (40, "00"))[:75]
    cases.check(minimal, expected.replace(b"workspace 60", b"workspace 12"), "minimal exchange")
    cases.edit(reverse, reverse_text, (104, "02"), (689, "00"))

    for edit in [(32, "02"), (36, "00000080"), (40, "02")]:
        cases.edit(writer, unsupported, edit)
    for offset in (20, 24, 28):
        cases.invalid_fields(writer, [(offset, "00000000"), (offset, "ffffffff")])
    cases.edit(writer, invalid, (20, "e9ffff0f"), (76, "00000010"))
    cases.edit(writer, invalid, (44, "08"), (52, "07"))
    cases.invalid_fields(writer, [
        (24, "01040000"), (28, "01040000"), (44, "00"), (44, "05"), (48, "01"),
        (48, "ffffffff"), (52, "00"), (72, "0b"), (76, "1c"), (80, "00"), (100, "0a"),
        (104, "10"), (108, "0c"), (128, "bf"), (132, "15"), (136, "0820")])
    # A wider slot is visible even though the message and site are unchanged.
    cases.edit(writer, writer_text.replace(b"write/0   up to 6", b"write/0   up to 8"), (44, "08"))
    expected = writer_text.replace(b"message 6 bytes", b"message 1 byte")
    cases.edit(writer, expected.replace(b"slot 0   up to 6 bytes", b"slot 0   up to 1 byte"),
               (20, "01"), (52, "01"))
    # A new ID and offset imply nothing about instruction validity.
    expected = writer_text.replace(b"@be18", b"@0018").replace(b"10,52", b"10,53")
    cases.edit(writer, expected.replace(b"52,160", b"53,160"), (56, "00"), (100, "35"), (150, "00"))
    full = patch(writer, (16, "74ffff00")).ljust(LIMIT, b"\0")
    cases.check(full, writer_text.replace(b"191", b"16777076"), "exactly 16 MiB")
    cases.check(full + b"x", (64, b"", b""), "one over 16 MiB")

    # Unused slots, shared slots, repeated resume IDs and distinct entry ranges.
    for slots, sites in [(2, 1), (1, 2), (1024, 1024)]:
        image, rows, _ = service(slots, sites)
        equal(rows.count(b"\n"), 5 + slots + 2*sites, "service row count")
        cases.check(image, rows, f"{slots} slots, {sites} sites")
        if slots == 2:
            cases.edit(image, unsupported, (40, "00"))
    # Failures in the final rows must not leak a partial report.
    last_slot = 40 + 1023 * 8
    last_site = last_slot + 1024 * 8
    last_entry = last_site + 8 + 1025 * 28
    cases.edit(image, unsupported, (last_slot, "02"))
    cases.invalid_fields(image, [(last_site, "00040000"), (last_site+4, "02"),
                                 (last_entry+16, "0a000000"), (last_entry+24, "08200000")])
    print(f"APX inspector passed {cases.count} cases.")


if __name__ == "__main__":
    main()

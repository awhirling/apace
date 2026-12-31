#!/usr/bin/env python3
"""Compile only the reader. Every image, including edited text, stays data."""

from pathlib import Path
import sys
from tempfile import TemporaryDirectory

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from fixtures import ROOT, build, digest, expect, require

DIR = ROOT / "service"
IMAGE = "ha0bb00ff3ce6a8feb8f1f382d8c2d172c08ac587c4d7e27d0131e7dc21636c34"


def check(reader):
    original = bytes.fromhex((DIR / "writer.apx.hex").read_text())
    require(digest(original) == IMAGE, "Unexpected writer image")
    expect(reader, original, b"V", "writer")
    expect(reader, bytes.fromhex((ROOT / "reverse.apx.hex").read_text()), b"U", "exchange")
    for n in (0, 7, 39, 48, 56, 84, 112, 140, 149, 330):
        expect(reader, original[:n], b"X", f"prefix of {n} bytes")
    expect(reader, original * 2, b"X", "trailing bytes")

    # Each edit starts with the same image.
    for offset, value, verdict in (
        # Unsupported selectors and malformed lengths, including full-width counts.
        (0, "00", b"X"), (4, "02", b"U"), (8, "02", b"U"), (12, "01", b"U"),
        (16, "ffffffff", b"X"), (20, "00000000", b"X"), (20, "ffffffff", b"X"),
        (20, "07", b"D"), (24, "00", b"X"), (28, "ffffffff", b"X"),
        (32, "02", b"U"), (36, "00000080", b"U"),
        # Position, ceiling and protocol. Widening the slot leaves the site intact.
        (40, "02", b"U"), (44, "00", b"X"), (44, "05", b"X"), (44, "08", b"W"),
        (44, "06010000", b"W"), (48, "01", b"X"), (48, "ffffffff", b"X"),
        (52, "00", b"X"), (52, "07", b"X"),
        # Entry order, workspace, stack and fault preamble.
        (72, "0b", b"X"), (76, "1c", b"X"), (80, "00", b"X"), (100, "0a", b"X"),
        (104, "10", b"X"), (108, "0c", b"X"), (128, "bf", b"X"),
        (132, "15", b"X"), (136, "0820", b"X"), (149, "00", b"X"),
        # A changed ID, a start inside an instruction and a damaged body pass shape.
        (56, "00", b"V"), (100, "35", b"V"), (150, "00", b"V"),
    ):
        changed = bytearray(original)
        patch = bytes.fromhex(value)
        changed[offset:offset + len(patch)] = patch
        expect(reader, changed, verdict, f"offset {offset} with {value}")

    # Insert a second slot, then aim the site past both slots.
    two = bytearray(original[:48] + original[40:48] + original[48:])
    two[24], two[56] = 2, 1
    expect(reader, two, b"D", "second slot")
    two[56] = 2
    expect(reader, two, b"X", "missing slot")

    # Split the final return off as a dummy resume range for the second site.
    sites = bytearray(original[:56] + original[48:140] + original[112:])
    sites[28] = 2
    expect(reader, sites, b"X", "duplicate resume offset")
    sites[164] = 190
    expect(reader, sites, b"V", "distinct resume offsets")
    sites[60] = 7
    expect(reader, sites, b"X", "second site too wide")


if __name__ == "__main__":
    with TemporaryDirectory() as work:
        check(build(DIR / "reader.apace", work))
    print("Service image layout and six-byte declaration checks passed.")

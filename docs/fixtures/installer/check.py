#!/usr/bin/env python3
"""Run the local installer model. No submitted image is executed."""

from pathlib import Path
import sys
from tempfile import TemporaryDirectory

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from fixtures import build, expect


def main():
    with TemporaryDirectory() as work:
        program = build(Path(__file__).with_name("model.apace"), work)
        # Restart drops preparation. A committed installation survives a lost reply.
        expect(program, b"", b"1----0")
        expect(program, b"C", b"1----0")
        expect(program, b"P", b"1P---5")
        expect(program, b"PA", b"1P---5")
        expect(program, b"PXC", b"1----0")
        expect(program, b"PC", b"1-I--5")
        expect(program, b"PCXC", b"1-I--5")
        expect(program, b"PCRC", b"1----0")

        # The same withdrawal before commit, before admission and during a call.
        expect(program, b"PWC", b"2----0")
        expect(program, b"PCWA", b"2-I--5")
        expect(program, b"PCAWX", b"2-IA-5")
        expect(program, b"PCAWFA", b"2-I--5")
        expect(program, b"PCWRPC", b"2----0")

        # Three objects also belong to a separate build. A live call keeps all five.
        expect(program, b"BPCR", b"1---B3")
        expect(program, b"BPCARX", b"1--AB5")
        expect(program, b"BPCARXF", b"1---B3")
        expect(program, b"BPCARXFU", b"1----0")
        expect(program, b"BPCARU", b"1--A-5")
        expect(program, b"BPCARUF", b"1----0")
    print("Installer model passed restart, withdrawal and retention cases.")


if __name__ == "__main__":
    main()

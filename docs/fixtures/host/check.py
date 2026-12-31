#!/usr/bin/env python3
"""Run the local host model. No submitted image is executed."""

from pathlib import Path
import sys
from tempfile import TemporaryDirectory

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from fixtures import build, expect


def main():
    with TemporaryDirectory() as work:
        program = build(Path(__file__).with_name("writer.apace"), work)
        # Pausing closes starts. Transfer must also wait for the original commit.
        expect(program, b"", b"1-R000")
        expect(program, b"PS", b"1PR000")
        expect(program, b"S?S", b"1-P006")
        expect(program, b"SPH", b"1PP006")
        expect(program, b"SP3H", b"1PA000ok=")
        expect(program, b"SPH33HKH", b"2-R030ok=")
        expect(program, b"SPH33HKHSGT", b"2-P033ok=")
        expect(program, b"SPH33HKHSGTBBKNS3KS6K", b"2-E200ok=12\nok=13\n")
        expect(program, b"S6KSP6KH", b"2-E200ok=12\nok=13\n")

        # A blocked reply and a readiness observation may straddle commit or transfer.
        expect(program, b"S3KSBKPHgtS", b"2-W030ok=")
        expect(program, b"S3KSBKPHgtNS", b"2-P033ok=")
        expect(program, b"S3KSBNKS", b"1-P033ok=")
        expect(program, b"S3KS4K3KS", b"1-Q033ok=")
        expect(program, b"S0K", b"1-Q006")

        # A wider slot fails. Revocation prevents another submission and preserves settlement.
        expect(program, b"S3KPU", b"1PR030ok=")
        expect(program, b"S3KPUOS", b"1-P033ok=")
        expect(program, b"VS", b"1-D000")
        expect(program, b"VSK", b"1-F000")
        expect(program, b"SC", b"1-C000")
        expect(program, b"SCK", b"1-F000")
        expect(program, b"SV3KS", b"1-D030ok=")
        expect(program, b"SV3KSK", b"1-F030ok=")
        expect(program, b"SPV3KHS", b"1PR030ok=")

        # Every pair of positive partitions, with a handover during each possible advance.
        expect(program, b"*", b"7168")
    print("Host model passed 7,168 handover schedules and the focused cases.")


if __name__ == "__main__":
    main()

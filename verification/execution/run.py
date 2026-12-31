#!/usr/bin/env python3
"""Exercise the finite cases in docs/execution-examples.md on either target."""

import os
from pathlib import Path
import subprocess
import tempfile


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
AUTHOR = ROOT / "apps/author/apace-author"
EXAMPLES = HERE / "examples.apace"


def run(work):
    example = work / "example"
    sweep = work / "sweep"
    subprocess.run([AUTHOR, "build", EXAMPLES, example], check=True)
    subprocess.run([AUTHOR, "scalar", EXAMPLES, "id_step"], check=True)
    # Keep the examples and the reversal intact. Only the sweep exports run.
    reverse = (ROOT / "docs/fixtures/reverse.apace").read_bytes().split(b"\n", 1)[1]
    combined = work / "combined"
    combined.write_bytes((EXAMPLES.read_bytes() + reverse).replace(b"(export run)", b"(export)")
                         + (HERE / "sweep.apace").read_bytes())
    subprocess.run([AUTHOR, "build", combined, sweep], check=True)

    def probe(image, data, status=0, expected=b""):
        result = subprocess.run([image], input=data, capture_output=True)
        if (result.returncode, result.stdout, result.stderr) != (status, expected, b""):
            raise AssertionError(f"{image.name} on {data!r} returned {result.returncode}, expected {status}. "
                                 f"Output begins with {result.stdout[:16]!r}. {result.stderr!r}")

    probe(example, b"", 67)
    probe(example, b"d")
    probe(example, b"d0", 0, b"\x00")
    probe(example, b"d01")
    probe(example, b"d255", 0, b"\xff")
    for data in (b"d256", b"d999", b"d1x9"):
        probe(example, data)
    probe(example, b"d1234", 67)
    valid = b"i0123456789abcdef0123456789abcdef"
    probe(example, valid, 0, b"\x01")
    probe(example, valid[:-1] + b"F", 0, b"\x00")
    probe(example, valid[:-1], 67)
    probe(example, valid + b"0", 64)
    probe(example, b"a\x0a\x14\x1e\x01c", 0, b"\x0ac\x1e\x02")
    probe(example, b"a\x0a\x14\x1e\x03c")
    probe(example, b"a\x0a\x14\x1e\x04c", 68)

    # Generate each accepted three-byte spelling and its result from the value.
    for padding in (0, 57, 255):
        for width in range(4 if not padding else 3):
            expected = bytearray()
            for value in range(256):
                digits = str(value).encode()
                if len(digits) == width:
                    expected.extend(digits.ljust(3, bytes([padding])))
                    expected.append(value)
            probe(sweep, bytes([width, padding]), 0, expected)
    print("All 16,843,009 decimal prefixes and alternate padding checks passed.")

    # Rows 0–31 replace one digit. Rows 32 and 33 start with bad and good prefixes.
    expected = bytes(row != 32 and b in b"0123456789abcdef" for row in range(34) for b in range(256))
    probe(sweep, b"\x04\0", 0, expected)
    probe(sweep, b"\x05\0", 0, (786432).to_bytes(4, "little"))
    probe(sweep, b"\x06\0", 0, (196608).to_bytes(4, "little"))
    print("ID substitutions, append checks and all pure reversal inputs passed.")

    canonical = subprocess.check_output([AUTHOR, "canon", EXAMPLES])
    for name, guard, data, status in (
        ("overflow", b"(and (eq acc 25) (gt digit 5))", b"d256", 70),
        ("zero", b"(and (gt length 1) (eq (at bytes 0) 48))", b"d01", 69),
    ):
        source = work / f"{name}.apace"
        source.write_bytes(canonical.replace(guard, b"false"))
        subprocess.run([AUTHOR, "build", source, work / name], check=True)
        probe(work / name, data, status)
    print("Decimal overflow and postcondition faults reproduced.")


if __name__ == "__main__":
    os.umask(0o077)
    os.environ["LC_ALL"] = "C"
    with tempfile.TemporaryDirectory(prefix="apace-execution.") as directory:
        run(Path(directory).resolve())

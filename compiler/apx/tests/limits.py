#!/usr/bin/env python3
"""Exercise both largest layouts of the frozen expander without running any image."""
import argparse
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryFile
from unittest import TestCase


def expand(binary, boundary, extra):
    # Synthetic plans are layout inputs only. All offsets start at row zero.
    with TemporaryFile() as request:
        request.write(b"0123456789abcdefplan 0 0 0 12 0 0\n")
        if boundary == "bytes":
            request.write(b"add8 0 0 0\n" * 453424)
            request.write(b"inc 0\n" * (3 + extra) + b"jump 0\n" * (5 - extra))
        else:
            request.write(b"jump 3355346\n" * (3355346 + extra))
        request.write(b"guard 0 69\nr\n")
        request.seek(0)
        return subprocess.run([binary], stdin=request, capture_output=True, timeout=180)


def run(tools):
    check = TestCase()
    for boundary, size in [("bytes", 16776820), ("rows", 16776819)]:
        accepted = expand(tools / "lib/expand", boundary, 0)
        check.assertEqual(accepted.returncode, 0, accepted.stderr)
        check.assertEqual(accepted.stderr, b"")
        check.assertEqual(len(accepted.stdout), size, boundary)
        rows = subprocess.check_output([tools / "apace-inspect"], input=accepted.stdout).splitlines()
        check.assertIn(b"run @30313233343536373839616263646566   text+10", rows)
        check.assertIn(b"workspace 12 bytes   return stack 8 bytes", rows)
        rejected = expand(tools / "lib/expand", boundary, 1)
        check.assertEqual(rejected.returncode, 1, boundary)
        check.assertEqual(rejected.stdout, b"")
        check.assertEqual(rejected.stderr, b"")
    print("APX 0 byte and row limits passed.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("tools", type=Path)
    args = parser.parse_args()
    for name in ("lib/expand", "apace-inspect"):
        if not os.access(args.tools / name, os.X_OK):
            parser.error(f"Missing executable {name}")
    os.umask(0o077)
    os.environ["LC_ALL"] = "C"
    run(args.tools.resolve())

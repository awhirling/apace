"""Run an inspector and compare its complete status and both byte streams."""
import argparse
import os
from pathlib import Path
import subprocess

from fixtures import patch


def program(path):
    path = Path(path).resolve()
    if not path.is_file() or not os.access(path, os.X_OK):
        raise argparse.ArgumentTypeError(f"Expected an executable at {path}")
    return path


def arguments():
    parser = argparse.ArgumentParser()
    parser.add_argument("inspector", type=program)
    parser.add_argument("--all-prefixes", action="store_true")
    return parser.parse_args()


def equal(actual, expected, case):
    if actual == expected:
        return
    if isinstance(actual, bytes) and isinstance(expected, bytes):
        at = next((i for i, (a, b) in enumerate(zip(actual, expected)) if a != b),
                  min(len(actual), len(expected)))
        raise AssertionError(f"{case} at byte {at}, got {actual[at:at+80]!r}, "
                             f"expected {expected[at:at+80]!r}")
    raise AssertionError(f"{case}, got {actual!r}, expected {expected!r}")


def compare(result, status=0, out=b"", err=b"", case=None):
    label = case or str(result.args)
    equal(result.returncode, status, f"{label} (stderr {result.stderr[:200]!r})")
    equal(result.stdout, out, f"{label} stdout")
    equal(result.stderr, err, f"{label} stderr")


def invoke(binary, *args, data=b"", close=None, cwd=None):
    # Run with an actually closed descriptor, including when a file supplies input.
    preexec = None if close is None else lambda: os.close(close)
    return subprocess.run([binary, *args], cwd=cwd, input=data, capture_output=True,
                          preexec_fn=preexec, timeout=60)


class Cases:
    def __init__(self, inspector, invalid, unsupported):
        self.inspector = inspector
        self.invalid = (1, b"", invalid)
        self.unsupported = (1, b"", unsupported)
        self.count = 0

    def check(self, image, wanted, label):
        expected = (0, wanted, b"") if isinstance(wanted, bytes) else wanted
        compare(invoke(self.inspector, data=image), *expected, case=label)
        self.count += 1

    def edit(self, image, wanted, *changes):
        self.check(patch(image, *changes), wanted, f"edits {changes}")

    def invalid_fields(self, image, fields):
        for field in fields:
            self.edit(image, self.invalid, field)

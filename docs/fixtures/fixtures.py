"""Shared test support for local Apace models. Run from the checkout root."""

import hashlib
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parent
AUTHOR = ROOT.parents[1] / "apps/author/apace-author"


def require(condition, message):
    if not condition:
        raise AssertionError(message)


def author(*args, data=None):
    return subprocess.run([AUTHOR, *args], input=data, stdout=subprocess.PIPE, check=True).stdout


def digest(data):
    return "h" + hashlib.sha256(data).hexdigest()


def reference(data):
    return f"{len(data)} {digest(data)}"


def pin(path, expected):
    """Check identity before type-checking the private source copy."""
    require(digest(path.read_bytes()) == expected, f"Unexpected digest for {path}")
    author("check", path)


def build(source, directory):
    program = Path(directory) / source.stem
    author("build", source, program)
    return program


def expect(program, data, wanted, case=None):
    result = subprocess.run([program], input=data, stdout=subprocess.PIPE, check=True)
    if result.stdout != wanted:
        if case is None:
            case = repr(data)
        raise AssertionError(f"{case} expected {wanted!r}, got {result.stdout!r}")

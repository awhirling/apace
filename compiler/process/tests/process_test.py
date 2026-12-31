"""Shared checks for the process driver and the two native object writers."""

import os
from pathlib import Path
import struct
import subprocess
import sys

PROCESS = Path(__file__).resolve().parents[1]
LINUX = PROCESS / "linux/tests"
SYSTEM = "@00000000000000000000000000000001"
RESERVE = "@07e2d60a3d733bb53099ced1cbe05196"


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def invoke(*argv, status=0, **options):
    options.setdefault("stdout", subprocess.PIPE)
    options.setdefault("stderr", subprocess.PIPE)
    result = subprocess.run(argv, **options)
    if result.returncode != status:
        raise SystemExit(f"{list(map(str, argv))!r} returned {result.returncode}, "
                         f"expected {status}. stderr: {result.stderr!r}")
    return result


def close_stdin():
    os.close(0)


def compile_image(compiler, source):
    result = invoke(compiler, input=source.encode())
    require(result.stdout and not result.stderr, f"Bad compiler result from {compiler}: {result.stderr!r}")
    return result.stdout


def reject(compiler, source, category=None, detail=0, offset=None):
    result = invoke(compiler, input=source.encode(), status=1)
    require(not result.stdout and len(result.stderr) == 9,
            f"Expected only a nine-byte diagnostic, got {result.stderr!r} and {len(result.stdout)} bytes")
    kind, position, reason = struct.unpack("<BII", result.stderr)
    if category is not None:
        require((kind, reason) == (category, detail),
                f"Expected error {category}/{detail}, got {kind}/{reason} at byte {position}")
    if offset is not None:
        require(position == offset, f"Expected diagnostic at {offset}, got {position}")


def bad_signatures(source, dummy="4294967294"):
    """Each source is valid as an ordinary program but violates the process ABI."""
    yield source.replace(SYSTEM, "@00000000000000000000000000000002")
    yield source.replace("4294967295", dummy, 1)
    yield source.replace("(input (array u8 0))", "(input (array u8 1))")
    yield (source.replace("(pair (array u8 0) u32)", "(pair (array u8 1) u32)")
           .replace("(fill u8 0 0)", "(fill u8 1 0)"))


def object_compilers():
    os.umask(0o077)
    os.environ["LC_ALL"] = "C"
    if len(sys.argv) not in (2, 3) or not Path(sys.argv[1]).is_file() or not os.access(sys.argv[1], os.X_OK):
        print(f"Usage: {sys.argv[0]} PROCESS_COMPILER [STREAM_COMPILER_C]", file=sys.stderr)
        sys.exit(2)
    process = Path(sys.argv[1]).absolute()
    stream = Path(sys.argv[2]).absolute() if len(sys.argv) == 3 else process.parents[1] / "c"
    if len(sys.argv) == 3 and not (stream.is_file() and os.access(stream, os.X_OK)):
        print(f"Expected a stream compiler at {stream}.", file=sys.stderr)
        sys.exit(2)
    return process, stream

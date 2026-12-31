#!/usr/bin/env python3
"""Compare complete native streams from compiler C with the planner source."""

import argparse
import hashlib
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
# Only these pinned planner fixtures have reviewed native adaptations.
CASES = (
    ("fixtures/base", "established 8421376 8421376", 0),
    ("fixtures/a", "established 8421376 8421376", 0),
    ("fixtures/b", "established 8421376 2829056", 0),
    ("fixtures/diamond", "established 8421376 25264128", 0),
    ("tests/changed", "established 8421376 8421376", 1),
    ("fixtures/extended", "established 16777216 8421376", 2),
    ("fixtures/ab", "refuted call_require 0 0 1 476 310 5592320", None),
    ("tests/late", "refuted ensure 6 3 4 184 0 1", None),
)


def adapt(source, native):
    """Keep the caller's admission test. Compare options by tag and widen sums first."""
    admit = re.search(r" \(require (.*)\) \(ensure ", source.splitlines()[1]).group(1)
    if admit not in ("true", "(le sent size)"):
        raise ValueError("Unsupported caller.")
    for before, after in (
        ("(export plan_write)", "(export)"),
        ("(eq result (if (le (sum sent count) size) (some (add sent count)) none))",
         "(let total (add (convert u32 sent) (convert u32 count)) "
         "(match result (none (gt total (convert u32 size))) "
         "((some n) (and (le total (convert u32 size)) (eq total (convert u32 n))))))"),
        ("(eq result (if (gt size (sum sent count)) (some (add sent count)) none))",
         "(let total (add (convert u32 sent) (convert u32 count)) "
         "(match result (none (le (convert u32 size) total)) "
         "((some n) (and (gt (convert u32 size) total) (eq total (convert u32 n))))))"),
        ("(eq result (some (add sent count)))", "(match result (none false) ((some n) (eq n (add sent count))))"),
        ("(ge count (sub size sent))", "(not (gt (sub size sent) count))"),
        ("(eq (call test size sent count) none)", "(match (call test size sent count) (none true) ((some n) false))"),
    ):
        source = source.replace(before, after)
    return source + native.replace("(or direct (le sent size))", f"(or direct {admit})")


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def prepare(work):
    tools = Path(os.environ.get("APACE_AUTHOR_BUILD") or ROOT / "apps/author/.build")
    private = work / "tools"
    private.mkdir()
    for name in ("author", "compiler", "check", "apace-read", "apace-compile"):
        shutil.copy(tools / name, private)
    shutil.copy(ROOT / "apps/author/apace-author", private)
    os.environ["APACE_AUTHOR_BUILD"] = str(private)
    for name in ("native.apace", "sha256sums", "run.py"):
        shutil.copy(HERE / name, work)
    pins = {}
    for line in (work / "sha256sums").read_text().splitlines():
        checksum, path = line.split()
        pins[path] = checksum
    for key, _, _ in CASES:
        name = key + ".apace"
        path = work / name
        path.parent.mkdir(exist_ok=True)
        shutil.copy(HERE.parent / name, path)
        if pins[name] != digest(path):
            raise ValueError(f"Fixture changed: {name}")
    replay = (HERE.parent / "core.apace").read_bytes() + (HERE / "replay.apace").read_bytes()
    (work / "replay.source").write_bytes(replay)
    build(work, "replay", work / "replay.source")


def build(work, name, source):
    author = work / "tools/apace-author"
    program = work / (name + ".apace")
    program.write_bytes(subprocess.check_output([author, "canon", source]))
    subprocess.run([author, "build", program, work / name], check=True)


def project(work, key, verdict):
    path = work / (key + ".apace")
    source = path.read_bytes()
    name = path.stem
    actual = subprocess.check_output([work / "tools/check"], input=source)
    (work / (name + ".verdict")).write_bytes(actual)
    if actual != (verdict + "\n").encode():
        raise AssertionError(f"{key} returned {actual!r}, expected {verdict}.")
    adapted = work / "adapted"
    adapted.write_text(adapt(source.decode("ascii"), (work / "native.apace").read_text()))
    build(work, name, adapted)
    return source


def batch(work, name, part):
    result = subprocess.run([work / name], input=bytes([part]), capture_output=True)
    if result.returncode or result.stderr or len(result.stdout) != 4194304:
        raise AssertionError(f"{name} batch {part} failed or incomplete (status {result.returncode}).")
    return result.stdout


def diagnose(variant, message):
    def show(n):
        if n == 0:
            return "outside"
        if n == 256:
            return "none"
        if 512 <= n < 768:
            return f"some({n - 512})"
        return f"code {n}"

    fields = message.split()
    if len(fields) == 7 and fields[0] == b"matched":
        size, sent, count, native, source = map(int, fields[2:])
        total = sent + count
        expected = 512 + total if total + (variant == 1) <= size else 256
        if sent > size and variant != 2:
            expected = 0
        print(f"Input ({size}, {sent}, {count}), native {show(native)}, source {show(source)}, "
              f"expected {show(expected)}.", file=sys.stderr)
    else:
        sys.stderr.buffer.write(message)


def record(work, line):
    print(line, flush=True)
    with (work / "results").open("a") as log:
        print(line, file=log)


def sweep(work, name, source, variant):
    accepted = successes = 0
    for part in range(8):
        data = bytes([variant, part]) + batch(work, name, part) + source
        result = subprocess.run([work / "replay"], input=data, capture_output=True)
        # Size s has s+1 cursors and (s+1)(s+2)/2 successful writes.
        lo, hi = 32 * part, 32 * (part + 1)
        cursors = 16 * (lo + hi + 1)
        calls = 2097152 if variant == 2 else 256 * cursors
        writes = (hi * (hi + 1) * (hi + 2) - lo * (lo + 1) * (lo + 2)) // 6
        if variant == 1:
            writes -= cursors
        expected = f"matched 2097152 {calls} {writes}\n".encode()
        if result.returncode or result.stderr or result.stdout != expected:
            diagnose(variant, result.stderr)
            raise AssertionError(f"{name} batch {part} disagrees with the evaluator or arithmetic model.")
        accepted += calls
        successes += writes
    record(work, f"{name}  16777216 inputs, {accepted} native calls, {successes} successes")


def controls(work):
    def probe(name, data, status, out=b"", err=b""):
        result = subprocess.run([work / name], input=data, capture_output=True)
        if (result.returncode, result.stdout, result.stderr) != (status, out, err):
            raise AssertionError(f"{name} probe {data[:5]!r} returned {result.returncode}, "
                                 f"{result.stdout[:80]!r}, {result.stderr[:80]!r}.")

    probe("ab", bytes([0, 0, 1]), 68)
    probe("ab", bytes([6, 3, 3]), 0, bytes([2, 6]))
    probe("ab", bytes([6, 3, 4]), 68)
    probe("ab", bytes([255, 255, 1]), 68)
    probe("late", bytes([6, 3, 4]), 69)
    probe("base", bytes([0, 1, 0]), 68)
    probe("extended", bytes([0, 1, 0]), 0, bytes([1, 0]))
    probe("base", b"\x08", 67)
    probe("base", bytes(4), 64)

    # Corrupt the last payload, then change source, arithmetic rule and image in turn.
    base = (work / "fixtures/base.apace").read_bytes()
    changed = (work / "tests/changed.apace").read_bytes()
    final = batch(work, "base", 7)[:-1] + b"\x01"
    probe("replay", b"\0\x07" + final + base, 1, err=b"matched 2097151 255 255 255 257 256\n")
    first = batch(work, "base", 0)
    probe("replay", b"\0\0" + first + changed, 1, err=b"matched 0 0 0 0 512 256\n")
    probe("replay", b"\x01\0" + first + base, 1, err=b"matched 0 0 0 0 512 512\n")
    first = batch(work, "changed", 0)
    probe("replay", b"\0\0" + first + base, 1, err=b"matched 0 0 0 0 256 512\n")
    probe("replay", first, 67)
    record(work, "Native fault probes and comparison controls passed.")


def manifest(work):
    (work / "adapted").unlink()
    target = f"{platform.system()} {platform.release()} {platform.machine()}\n"
    if platform.system() == "Darwin":
        target += subprocess.check_output(["xcrun", "clang", "--version"], text=True)
    (work / "target").write_text(target)
    lines = [f"{digest(p)}  {p.relative_to(work)}\n" for p in sorted(work.rglob("*")) if p.is_file()]
    (work / "artifacts.sha256").write_text("".join(lines))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--keep", action="store_true", help="retain artifacts after success")
    args = parser.parse_args()
    os.umask(0o077)
    os.environ["LC_ALL"] = "C"
    work = Path(tempfile.mkdtemp(prefix="apace-translation.")).resolve()
    kept = False
    try:
        prepare(work)
        for key, verdict, variant in CASES:
            source = project(work, key, verdict)
            if variant is not None:
                sweep(work, Path(key).name, source, variant)
        controls(work)
        if args.keep:
            manifest(work)
            kept = True
            print(f"Kept translation artifacts in {work}")
    finally:
        if not kept:
            shutil.rmtree(work)


if __name__ == "__main__":
    main()

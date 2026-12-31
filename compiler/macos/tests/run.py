#!/usr/bin/env python3
"""Run the shared compiler fixtures, reproduce the Linux tools and exercise ARM64."""

import os
from pathlib import Path
import re
import subprocess
import sys
from tempfile import TemporaryDirectory

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from host_tools import (
    B2_HASH, FIXTURES, HOST, ROOT, SEED, compare, compile_image, link_mac, require,
    run_test, verify_digest, verify_inputs, verify_manifest,
)

MAC = ROOT / "compiler/macos"
TESTS = MAC / "tests"


def expect(exe, data=b"", status=0, output=b"", error=b""):
    # A closed descriptor exercises a different failure from an empty input.
    if data is None:
        result = subprocess.run([exe], stdin=subprocess.DEVNULL, capture_output=True,
                                preexec_fn=lambda: os.close(0))
    else:
        result = subprocess.run([exe], input=data, capture_output=True)
    label = f"{exe.name} on {data[:8]!r} ({len(data)} bytes)" if data is not None else "closed input"
    require(result.returncode == status, f"{label} exited {result.returncode}, expected {status}")
    require(result.stdout == output, f"Unexpected stdout from {label}")
    require(result.stderr == error, f"Unexpected stderr from {label}")


def build(compiler, source, exe):
    compile_image(compiler, source, exe.with_suffix(".o"))
    link_mac(exe)


def fixtures(compiler, work):
    print("Checking compiler diagnostics and executable fixtures")
    run_test("compiler/tests/diagnostics.py", compiler)
    for source in FIXTURES:
        build(compiler, source, work / source.stem)
    run_test("compiler/tests/fixtures.py", work)
    expect(work / "inspect", (SEED / "expander.elf").read_bytes(),
           output=(ROOT / "apps/inspect/tests/expander.txt").read_bytes())

    print("Reproducing the original Linux plans, seed executables and B2")
    compile_image(work / "planner", ROOT / "bootstrap/planner.apace", work / "planner.plan")
    compare(SEED / "planner.plan", work / "planner.plan")
    compile_image(work / "planner", ROOT / "bootstrap/expander.apace", work / "expander.plan")
    compile_image(work / "expander", work / "planner.plan", work / "planner.elf")
    # Check both planner.elf and expander.plan before expanding the second plan.
    verify_manifest(SEED / "products.sha256", work)
    compile_image(work / "expander", work / "expander.plan", work / "expander.elf")
    compare(SEED / "expander.elf", work / "expander.elf")
    compile_image(work / "b", ROOT / "compiler/b.apace", work / "b2")
    verify_digest(work / "b2", B2_HASH)


def transfers(compiler, work):
    # Preserve both borrowed inputs and observe every byte after the call.
    # Include a count too large for a single 16-bit immediate.
    print("Checking aggregate copies and all sixteen tail lengths")
    template = (TESTS / "transfers.apace").read_text()
    pattern = b"abcdefg0123456789"
    for words in [*range(31, 49), 1048577]:
        size = words * 4 - 1
        source = work / "copy.apace"
        source.write_text(template.replace("(array u8 1011)", f"(array u8 {size})"))
        build(compiler, source, work / "copy")
        middle = (pattern * (size // len(pattern) + 1))[:size - 3]
        for prefix, answer in [(b"\0B", b"ZZ"), (b"AB", b"ZB")]:
            expect(work / "copy", prefix + middle + b"Z", output=answer + middle + b"%")

    print("Checking byte and word fills across all tails")
    template = (TESTS / "fills.apace").read_text()
    for size in [*range(31, 65), 8192, 2097201]:
        source = work / "fill.apace"
        source.write_text(template.replace("u8 1011", f"u8 {size}")
                          .replace("u32 251", f"u32 {size // 4}"))
        build(compiler, source, work / "fill")
        expect(work / "fill", b"Z", output=b"Z" * size)


def target(compiler, work):
    print("Checking ARM64 target fixtures")
    modules = ["arm64", "layout", "memory"]
    optimized = modules + ["optimize"]
    dependencies = {
        "branches": modules,
        "layout": modules,
        "registers": optimized,
        "speed": optimized,
        "frontend": ["frontend"],
    }
    names = [
        "branches", "layout", "registers", "speed", "frontend", "exits", "updates", "aliases",
        "accumulate", "memory", "partial", "output", "append", "scalars", "flow", "words",
    ]
    for name in names:
        source = TESTS / f"{name}.apace"
        if name in dependencies:
            records = source.read_bytes().splitlines(True)
            for module in dependencies[name]:
                records.extend((MAC / f"{module}.apace").read_bytes().splitlines(True))
            records.sort(key=lambda line: line.split()[1])
            source = work / source.name
            source.write_bytes(b"".join(records))
        build(compiler, source, work / name)

    def sample(name, key, status, answer=b"", suffix=b"", error=b""):
        expect(work / name, bytes([key]) + suffix, status, answer, error)

    for name in ["branches", "layout", "registers", "speed"]:
        expect(work / name)
    # Reject invalid log sizes and overflowing fill padding before arithmetic.
    for key in range(1, 7):
        sample("layout", key, 68)
    expect(work / "frontend", (TESTS / "tokens.txt").read_bytes())
    sample("exits", 0, 0, b"\0")
    sample("exits", 1, 1, error=b"\1")
    sample("exits", 64, 64, suffix=b"x")
    expect(work / "exits", None, 65)
    for code in range(66, 72):
        sample("exits", code, code)

    sample("updates", 15, 0, b"compiler checks!" + bytes(4))
    sample("aliases", 0, 0, b"BACEE")
    sample("aliases", 2, 0, b"aABEe")
    sample("aliases", 5, 71)
    sample("aliases", 6, 71)
    sample("accumulate", 0, 0, b"ABCDEFGH")
    sample("accumulate", 1, 71)
    sample("accumulate", 2, 70)
    expect(work / "memory", output=b"ABCDEFGHI")
    # An extra binding to bundle adds a graph edge, but no second call site.
    unused = re.sub(rb"\(use bundle (@[a-f0-9]+)\)", rb"(use spare \1) \g<0>",
                    (TESTS / "memory.apace").read_bytes())
    require(b"(use spare " in unused, "Missing bundle binding")
    (work / "unused.apace").write_bytes(unused)
    compile_image(compiler, work / "unused.apace", work / "unused.o")
    compare(work / "memory.o", work / "unused.o")
    expect(work / "partial", output=b"A\0\0")

    sample("output", 0, 0, b"ABC")
    sample("output", 1, 1, error=b"ABC")
    sample("output", 2, 0)
    sample("output", 3, 66)
    sample("output", 4, 0, b"ABC" + bytes(4095) + b"Z")
    sample("append", 0, 0, b"A")
    sample("append", 1, 68)
    sample("append", 2, 68)
    sample("append", 3, 69)
    sample("scalars", 0, 0, b"A", b"A")
    for key in range(1, 12):
        sample("scalars", key, {1: 68, 2: 69, 8: 71}.get(key, 70), suffix=b"A")

    for key, answer in enumerate(b"BABBBBBBBAAABABA"):
        sample("flow", key, 0, bytes([answer]), b"ABCD")
    failures = [67, 68, 69, 70, 71, 70, 71, 71, 70, 71, 70, 71, 71, 71, 70, 70]
    for key, status in enumerate(failures, 16):
        sample("flow", key, status, suffix=b"ABCD")
    for key in range(5):
        sample("words", key, 0, b"X" * key + b"ABCD" + b"X" * (4 - key))
    for key, status in enumerate([71, 71, 68, 71], 5):
        sample("words", key, status)


if __name__ == "__main__":
    os.umask(0o077)
    os.environ["LC_ALL"] = "C"
    if len(sys.argv) != 2 or not Path(sys.argv[1]).is_file() or not os.access(sys.argv[1], os.X_OK):
        print(f"Usage: {sys.argv[0]} PATH_TO_MAC_COMPILER", file=sys.stderr)
        sys.exit(2)
    require(HOST == "Darwin-arm64", "Run the target checks on Apple silicon.")
    compiler = Path(sys.argv[1]).absolute()
    verify_inputs()
    with TemporaryDirectory(prefix="apace-mac-tests.") as directory:
        work = Path(directory)
        fixtures(compiler, work)
        transfers(compiler, work)
        target(compiler, work)
    print("macOS compiler tests passed")

#!/usr/bin/env python3
"""Compare the same canonical inputs with independent reference answers on each host."""

import os
from pathlib import Path
import platform
import struct
import subprocess
import sys
import tempfile

SUITE = Path(__file__).resolve().parent
HOST = f"{platform.system()}-{platform.machine()}"
MAX_WORD = (1 << 32) - 1


def packets(batch):
    """One seven-byte input and fourteen-byte answer for each ordered byte pair."""
    state = batch
    inputs = bytearray()
    expected = bytearray()
    for a in range(256):
        for b in range(256):
            state = state * 16807 % 2147483647
            x = 2 * state
            state = state * 16807 % 2147483647
            tag = state % 256
            x += tag % 2

            # Rotate the same pair through boundary cases and deterministic samples.
            delta = a + 256 * b
            kind = (a + b + batch) % 16
            if kind < 4:
                x = (0, MAX_WORD, 1 << 31, (1 << 31) - 1)[kind]
            elif kind == 4:
                x = MAX_WORD - delta
            elif kind == 5:
                x = MAX_WORD - delta - 1
            elif kind == 6 and delta:
                x = MAX_WORD - delta + 1
            inputs.extend(struct.pack("<BBIB", a, b, x, tag))

            marker = a + b
            if marker > 255:
                marker -= 255
            if b and a % b == 0:
                marker = a // b
            padding = bytes([marker, marker])
            split = tag % 3
            expected.extend(padding[:split])
            expected.extend(struct.pack("<III", min(MAX_WORD, x + delta),
                                        (x << (a % 32)) & MAX_WORD, x >> (b % 32)))
            expected.extend(padding[split:])
    if len(inputs) != 458752 or len(expected) != 917504:
        raise SystemExit("Wrong packet batch size.")
    return inputs, expected


def build(compiler, work, name):
    source = SUITE / f"{name}.apace"
    product = subprocess.run([compiler], input=source.read_bytes(), capture_output=True)
    if product.returncode or product.stderr or not product.stdout:
        raise SystemExit(f"Compiler failed on {source.name}. Diagnostic bytes {list(product.stderr)}")
    exe = work / name
    if HOST == "Darwin-arm64":
        obj = exe.with_suffix(".o")
        obj.write_bytes(product.stdout)
        subprocess.run(["xcrun", "clang", "-arch", "arm64", "-mmacosx-version-min=11.0",
                        "-Wl,-adhoc_codesign", obj, "-o", exe], check=True)
        subprocess.run(["codesign", "--verify", "--strict", exe], check=True)
    elif HOST == "Linux-x86_64":
        exe.write_bytes(product.stdout)
    else:
        raise SystemExit("Use Apple silicon or Linux x86-64.")
    exe.chmod(0o700)
    return exe


def check(exe, case, data, expected=b"", status=0):
    result = subprocess.run([exe], input=data, capture_output=True)
    if result.returncode != status or result.stderr:
        raise SystemExit(f"{exe.name} {case} returned {result.returncode}, expected {status} "
                         f"with empty stderr. Diagnostic bytes {list(result.stderr)}")
    if result.stdout == expected:
        return
    detail = f"Wrong output for {exe.name} {case}."
    if exe.name == "packets":
        for i, (want, got) in enumerate(zip(expected, result.stdout)):
            if want != got:
                row, offset = divmod(i, 14)
                detail += f" Input a={row // 256} b={row % 256}, output byte {offset} (zero-based)."
                break
    raise SystemExit(f"{detail} Expected {len(expected)} bytes, received {len(result.stdout)}.")


def check_order(exe):
    # All 40 placements. The final two writes use bytes from the original input.
    cases = 0
    for p in range(5):
        for q in range(8):
            src = f"{p}{q}01abcd".encode()
            dst = bytearray(src)
            dst[p:p + 4] = b"ABCD"
            dst[q] = src[p]
            dst[0] = src[p + 3]
            check(exe, src.decode(), src, dst)
            cases += 1

    # The first bad offset wins over a later call, even for UINT32_MAX.
    faults = [("4501abc", 67)]
    faults.extend((f"{offset}810abcd", 71) for offset in "5678:")
    # A put evaluates the call before checking its index.
    faults.extend([("4810abcd", 68), ("4820abcd", 69)])
    faults.extend((f"48{key}0abcd", 70) for key in "3456")
    # The second index check precedes the other component's division.
    faults.extend([("4770abcd", 71), ("4800abcd", 71), ("4400abcd", 70), ("4401abcX", 69)])
    for src, status in faults:
        check(exe, src, src.encode(), status=status)
    return cases + len(faults)


def main():
    os.umask(0o077)
    os.environ["LC_ALL"] = "C"
    args = sys.argv[1:]
    count = args[1] if len(args) == 2 else "1"
    if (len(args) not in (1, 2) or not Path(args[0]).is_file() or not os.access(args[0], os.X_OK)
            or not count.isascii() or not count.isdigit() or count.startswith("0")
            or len(count) > 10 or int(count) >= 2147483647):
        print(f"Usage: {sys.argv[0]} PATH_TO_COMPILER_C [BATCHES]", file=sys.stderr)
        return 2
    compiler = Path(args[0]).absolute()
    batches = int(count)
    with tempfile.TemporaryDirectory(prefix="apace-conformance.") as tmp:
        work = Path(tmp)
        exe = build(compiler, work, "packets")
        check(exe, "empty", b"")
        check(exe, "truncated", b"x", status=67)
        for batch in range(1, batches + 1):
            inputs, expected = packets(batch)
            check(exe, f"batch {batch}", inputs, expected)
        check(exe, "oversized", inputs + b"x", status=64)
        cases = check_order(build(compiler, work, "order"))
    print(f"Compiler conformance passed on {HOST} ({batches * 65536} packets "
          f"and {cases} write-order cases).")
    return 0


if __name__ == "__main__":
    sys.exit(main())

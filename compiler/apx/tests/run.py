#!/usr/bin/env python3
"""Check APX declarations, byte reproduction and failed publication. Never run an image."""
import argparse
import hashlib
import os
from pathlib import Path
import subprocess
import tempfile
from unittest import TestCase


SUITE = Path(__file__).resolve().parent
ROOT = SUITE.parents[2]
DOCS = ROOT / "docs/fixtures"
BOOT = ROOT / "bootstrap/fixtures"


def chain(depth):
    """One live path from the entry to the innermost function."""
    lines = ["(apace 0)"]
    for i in range(1, depth + 1):
        head = f"(fn @{i:032x} (label f{i}) "
        if i == depth:
            contract = ("(export run) (contract (in (data (array u8 0)) (used u32)) "
                        "(out (pair u8 (pair (array u8 0) u32))) (require (eq used (u32 0))) (ensure true)) ")
        else:
            contract = "(export) (contract (in) (out u8) (require true) (ensure true)) "
        if i == 1:
            body = "(body 0))"
        else:
            answer = "(pair (call inner) (pair data used))" if i == depth else "(call inner)"
            body = f"(body (use inner @{i-1:032x}) {answer}))"
        lines.append(head + contract + body)
    return "\n".join(lines) + "\n"


def byte_count(n):
    return "1 byte" if n == 1 else f"{n} bytes"


def run(tools, work):
    check = TestCase()
    compiler = tools / "apace-apx"
    inspector = tools / "apace-inspect"
    rejected = 0

    def invoke(*args):
        return subprocess.run([compiler, *args], cwd=work, capture_output=True, timeout=120)

    def compile_image(source, target):
        result = invoke(source, target)
        check.assertEqual(result.returncode, 0, f"{source}: {result.stderr!r}")
        check.assertEqual((result.stdout, result.stderr), (b"", b""), str(source))
        check.assertFalse(os.access(work / target, os.X_OK), f"Executable image {target}")
        data = (work / target).read_bytes()
        check.assertTrue(data, f"Empty image {target}")
        return data

    def image(name, source, key, offset, size_in, size_out, workspace, stack):
        target = f"{name}.apx"
        data = compile_image(source, target)
        expected = (f"APX 0   x86-64   exchange/0\n"
                    f"run @{key}   text+{offset}\n"
                    f"input up to {byte_count(size_in)}   output up to {byte_count(size_out)}\n"
                    f"workspace {workspace} bytes   return stack {stack} bytes\n"
                    f"declared effects none\n")
        check.assertEqual(subprocess.check_output([inspector], input=data), expected.encode(), name)
        result = invoke("--check", source, target)
        check.assertEqual(result.returncode, 0, result.stderr)
        check.assertTrue(result.stdout.startswith(b"APX 0 matches the source"), name)
        return data

    def reject(*args):
        nonlocal rejected
        result = invoke(*args)
        check.assertGreater(result.returncode, 0, f"Expected rejection of {args}")
        check.assertEqual(result.stdout, b"", str(args))
        rejected += 1
        return result.stderr

    reverse = DOCS / "reverse.apace"
    reference = bytes.fromhex((DOCS / "reverse.apx.hex").read_text())
    check.assertEqual(image("reverse", reverse, "be55317a27744f08a522b08f10bb2f76", 485, 2, 2, 60, 16),
                      reference)
    (work / "reference").write_bytes(reference)

    # The modified images still parse. Reproduction checks both header and instructions.
    altered = work / "altered"
    for offset, value, field in [
            (20, 0xe6, "entry"), (24, 0x2c, "workspace"), (28, 8, "stack"), (36, 3, "input"),
            (48, 0, "ID"), (104, 2, "instructions"), (689, 0, "instructions")]:
        data = bytearray(reference)
        data[offset] = value
        altered.write_bytes(data)
        subprocess.check_output([inspector], input=data)
        error = reject("--check", reverse, "altered")
        check.assertIn(f"byte {offset} ({field})".encode(), error)
        check.assertEqual(altered.read_bytes(), data)
    altered.write_bytes(reference[:1344])
    check.assertIn(b"1345 bytes", reject("--check", reverse, "altered"))
    altered.write_bytes(reference + b"\0")
    reject("--check", reverse, "altered")
    reject("--check", BOOT / "bump.apace", "reference")
    image("staged", DOCS / "staged.apace", "bb82787140804710bade6e9d7d4787cd", 10, 2, 2, 52, 8)
    image("bump", BOOT / "bump.apace", "bab5d9f6563149aea3c528a250a64ec0", 10, 1, 1, 40, 8)
    image("rotate", BOOT / "rotate.apace", "492b0a39179a4b7d85bc770ae4c034ac", 10, 3, 3, 80, 8)

    # The longest live path is example -> select -> encode -> triple.
    # The unused binding and the private five-deep path from after don't count.
    mixed = SUITE / "mixed.apace"
    image("mixed", mixed, "5ab1c1e7be3d4a64a4821d203371b30c", 855, 1, 3, 132, 32)
    readable = mixed.read_text().replace("(fill u8 3 (call select (at data 0)))", '(bytes 3 "Hi")')
    check.assertIn('(bytes 3 "Hi")', readable)
    (work / "readable").write_text(readable)
    (work / "expanded").write_text(readable.replace('(bytes 3 "Hi")', "(put (put (fill u8 3 0) 0 72) 1 105)"))
    check.assertEqual(compile_image("readable", "quoted.apx"), compile_image("expanded", "expanded.apx"))
    invoke("--check", "readable", "expanded.apx").check_returncode()
    (work / "chain.apace").write_text(chain(1024))
    image("chain", "chain.apace", "00000000000000000000000000000400", 67521, 0, 0, 8204, 8192)

    # Independent targets derived from the original ELF expander in docs/apx-examples.md.
    for row in (SUITE / "sha256sums").read_text().splitlines():
        digest, name = row.split()
        check.assertEqual(hashlib.sha256((work / name).read_bytes()).hexdigest(), digest, name)

    # A rejected source must leave no partial image, even on a late error.
    (work / "torn.apace").write_text("(apace 0)\n(fn")
    (work / "no-entry.apace").write_text(reverse.read_text().replace("(export run)", "(export)"))
    (work / "two-entries.apace").write_text(reverse.read_text().replace("(export)", "(export run)"))
    (work / "late-type.apace").write_text(mixed.read_text().replace("(call unused x)", "(call unused true)"))
    (work / "too-deep.apace").write_text(chain(1025))
    # Revision 0 lacks the forward references and bit operations accepted by C.
    bad = ["missing.apace", "torn.apace", "no-entry.apace", "two-entries.apace",
           "late-type.apace", "too-deep.apace", ROOT / "compiler/fixtures/reordered.apace",
           ROOT / "compiler/fixtures/faults.apace"]
    for source in bad:
        reject(source, "bad.apx")
        check.assertFalse(os.path.lexists(work / "bad.apx"), str(source))

    (work / "source file").write_bytes(reverse.read_bytes())
    check.assertEqual(compile_image("source file", "first image"), reference)
    invoke("--check", "source file", "first image").check_returncode()
    reject("source file")
    reject("source file", "source file")
    check.assertEqual((work / "source file").read_bytes(), reverse.read_bytes())
    reject(BOOT / "bump.apace", "first image")
    check.assertEqual((work / "first image").read_bytes(), reference)
    (work / "linked").symlink_to("first image")
    reject(BOOT / "bump.apace", "linked")
    check.assertTrue((work / "linked").is_symlink())
    check.assertEqual((work / "first image").read_bytes(), reference)
    (work / "dangling").symlink_to("missing-target")
    reject("source file", "dangling")
    check.assertTrue((work / "dangling").is_symlink())
    check.assertFalse(os.path.lexists(work / "missing-target"))
    (work / "directory").mkdir()
    reject("source file", "directory")
    (work / "directory").rmdir()
    reject("source file", "directory/missing.apx")
    print(f"APX 0 compiler passed six image comparisons and {rejected} rejection cases.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("tools", type=Path)
    args = parser.parse_args()
    for name in ("apace-apx", "apace-inspect"):
        if not os.access(args.tools / name, os.X_OK):
            parser.error(f"Missing executable {name}")
    os.umask(0o077)
    os.environ["LC_ALL"] = "C"
    with tempfile.TemporaryDirectory(prefix="apace-apx-test.") as directory:
        run(args.tools.resolve(), Path(directory).resolve())

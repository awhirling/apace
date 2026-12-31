#!/usr/bin/env python3
"""Exercise C's front end and the target's exact storage boundary."""

import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from host_tools import HOST, ROOT, compare, compile_image, link_mac, require

TESTS = ROOT / "compiler/c/tests"
MAC_TESTS = ROOT / "compiler/macos/tests"
STORAGE = TESTS.parent / "storage.py"


def source(name):
    return (TESTS / f"{name}.apace").read_text()


def change(program, before, after):
    require(before in program, f"Missing test expression {before}")
    return "".join(line.replace(before, after, 1) for line in program.splitlines(True))


class Suite:
    def __init__(self, compiler, work):
        self.compiler = compiler
        self.work = work

    def build(self, name, program):
        path = self.work / f"{name}.apace"
        path.write_text(program)
        exe = self.work / name
        image = exe.with_suffix(".o") if HOST == "Darwin-arm64" else exe
        compile_image(self.compiler, path, image)
        if HOST == "Darwin-arm64":
            link_mac(exe)
        else:
            exe.chmod(0o700)
        return image

    def exercise(self, name, data, expected, program=None, status=0):
        image = self.build(name, source(name) if program is None else program)
        result = subprocess.run([self.work / name], input=data, capture_output=True)
        require(result.returncode == status and result.stdout == expected and not result.stderr,
                f"{name} expected status {status} and output {expected!r}, got {result}")
        return image

    def reject(self, name, program, category, detail=None, offset=None):
        result = subprocess.run([self.compiler], input=program.encode(), capture_output=True)
        require(result.returncode == 1 and not result.stdout, f"Expected rejection for {name}")
        error = result.stderr
        require(len(error) == 9 and error[0] == category
                and (detail is None or int.from_bytes(error[5:], "little") == detail)
                and (offset is None or int.from_bytes(error[1:5], "little") == offset),
                f"Unexpected diagnostic for {name}, got {error.hex()}")

    def frontend(self, program):
        # Run shared scheduling cases against C's own definitions.
        records = (MAC_TESTS / "frontend.apace").read_text().splitlines(True)
        records.extend(line for line in program.read_text().splitlines(True)[1:]
                       if "(label compile) " not in line)
        records.sort(key=lambda line: line.split()[1])
        self.exercise("frontend", (MAC_TESTS / "tokens.txt").read_bytes(), b"", "".join(records))

    def specialization(self):
        # Two real reader sizes and an empty array in one run.
        self.exercise("sizes", b"a" * 8191 + b"Z", b"Za*")
        # Constants and templates must leave no runtime definitions.
        instance = """(apace 0)
(const block_size u32 (mul (const base_size) 2))
(const base_size u32 2048)
(const yes bool true)
(const status u8 (sub 1 1))
(template echo_size size (contract (in (src (array u8 (const size))) (used u32)) (out (pair u8 (pair (array u8 1) u32))) (require (const yes)) (ensure true)) (body (pair (const status) (pair (put (fill u8 1 0) (u32 0) (if (eq used (u32 1)) (at src (u32 0)) 0)) (u32 1)))))
(fn @87a4116396b69f3a512a59a983d2d00e (label echo) (export run) (of echo_size (const block_size)))
"""
        compare(self.build("plain", source("capacity")), self.build("instance", instance))
        sizes = source("sizes")
        for detail, before, after in [
            (1, "(of last_byte 8192 ", "(of last_byte 8192 (u32 1) "),
            (2, "(const valid bool", "(const wide bool"),
            (4, "(const small) 128", "(const missing) 128"),
            (5, "(sub 44 2)", "(sub 0 1)"),
            (5, "(sub 44 2)", "256"),
            (6, "(of read_at 0)", "(of read_at (const value))"),
            (6, "array u8 (const small)", "array u8 (const valid)"),
            (7, "(add 8191 1)", "(const wide)"),
            (8, "(of last_byte 0 ", "(of nonexistent 0 "),
            (11, "(add 8191 1)", "(add 4294967295 1)"),
            (11, "(add 8191 1)", "(mul 65536 65536)"),
        ]:
            self.reject(after, change(sizes, before, after), 5, detail)
        unused = "".join(line for line in sizes.splitlines(True)
                         if not (line.startswith("(fn ") and " (of " in line))
        self.reject("unused template", unused, 5, 10)
        # A different array length reaches the ordinary type checker.
        self.reject("length", change(sizes, "(of last_byte 8192 ", "(of last_byte 8191 "), 2, 0)

        # A small input whose expansion crosses the stream limit.
        body = "(add (u32 1) " * 140 + "(const n)" + ")" * 140
        large = ("(apace 0)\n(template large n (contract (in) (out u32) (require true) "
                 f"(ensure true)) (body {body}))\n")
        large += "".join(f"(fn @{i:032x} (label test{i}) (export) (of large 1))\n"
                         for i in range(1, 601))
        self.reject("large expansion", large, 5, 9)

    def records_and_views(self):
        self.exercise("records", b"123456789", b"e49E!Y")
        self.exercise("views", b"123456789abc", b"6g\x004")
        self.exercise("ranges", b"abcdefghijkl", b"ababcAAAAhil")
        image = self.exercise("updates", b"ABCD", b"BCA")
        subprocess.run([sys.executable, STORAGE, image, "3700000"],
                       check=True, stdout=subprocess.DEVNULL)

        for name, before, after in [
            ("records", "(last u32)", "(code u32)"),
            ("records", "(info (pair u32 bool))", "(info (pair u8 bool))"),
            ("records", "(data (array u8 9)) (info", "(data (array u8 8)) (info"),
            ("records", "(last (u32 33))", "(missing (u32 33))"),
            ("views", "(view u8)", "(view u32)"),
            ("views", "(view data 2 4)", "(view (fill u8 12 0) 2 4)"),
            ("views", "(at d 1)", "(put d 1 0)"),
            ("views", "(at d 1)", "(first (pair 0 d))"),
            ("views", "(view tail_view i 1)", "(view tail_view true 1)"),
            ("views", "(out u8)", "(out (view u8))"),
            ("ranges", "(view marked 2 3)", "(view filled 2 3)"),
            ("ranges", "(fill_at src 3 4 65)", "(fill_at src 3 4 (u32 65))"),
        ]:
            self.reject(after, change(source(name), before, after), 2)

        # Test recursive and oversized layouts independently of any constructor.
        record = "(type @00000000000000000000000000000001 (label more) (shape (record (data (array u8 0)) (tag u32))))"
        layout = change(source("capacity"), "(apace 0)", f"(apace 0)\n{record}")
        self.build("layout", layout)
        for field in ("@00000000000000000000000000000001", "(array @00000000000000000000000000000001 1)"):
            self.reject(field, change(layout, "(tag u32)", f"(tag {field})"), 2)
        self.reject("large layout", change(layout, "(array u8 0)", "(array u8 469762048)"), 4, 8)

        # Runtime faults must leave no output, even for empty or very large ranges.
        faults = [
            ("views", "(view tail_view i 1)", "(view tail_view i 2)"),
            ("views", "(view xs (len xs) 0)", "(view xs (u32 4294967295) 0)"),
            ("views", "(view xs (len xs) 0)", "(view xs 1 (u32 4294967295))"),
            ("views", "(at d 1)", "(at d 2)"),
            ("views", "(view src used (u32 0))", "(view src used (u32 1))"),
            ("views", "(view data 2 4)", "(view data (u32 4294967295) 1)"),
            ("ranges", "(copy filled 2 ", "(copy filled 4 "),
            ("ranges", "(fill_at src 3 4 65)", "(fill_at src 3 (u32 4294967295) 65)"),
            ("ranges", "(fill_at end 12 0 0)", "(fill_at end 13 0 0)"),
        ]
        for index, (name, before, after) in enumerate(faults):
            self.exercise(f"fault{index}", b"123456789abc", b"",
                          change(source(name), before, after), 71)

    def storage(self):
        # Adapter overhead differs across targets. Put the output beyond the
        # large input, then read just one byte to keep the test inexpensive.
        def sized(n):
            return change(source("capacity"), "u8 4096", f"u8 {n}")

        capacity = 469762012 if HOST == "Linux-x86_64" else 469762016
        image = self.exercise("full", b"X", b"X", sized(capacity))
        command = [sys.executable, STORAGE, image]
        require(subprocess.check_output(command + ["469762048"]) == b"469762048\n",
                "Wrong storage at the limit")
        result = subprocess.run(command + ["469762047"], capture_output=True)
        require(result.returncode == 1 and not result.stdout and result.stderr,
                "Missed application budget")
        self.reject("frame layout", sized(capacity + 1), 4, 8, 257)
        self.reject("type measurement", sized(469762049), 4, 8, 93)


if __name__ == "__main__":
    os.umask(0o077)
    os.environ["LC_ALL"] = "C"
    require(len(sys.argv) == 3 and os.access(sys.argv[1], os.X_OK) and Path(sys.argv[2]).is_file(),
            f"Usage: {sys.argv[0]} NATIVE_COMPILER ASSEMBLED_SOURCE")
    require(HOST in ("Darwin-arm64", "Linux-x86_64"), "Use Apple silicon or Linux x86-64.")
    with TemporaryDirectory(prefix="apace-c-test.") as directory:
        suite = Suite(Path(sys.argv[1]).absolute(), Path(directory))
        suite.frontend(Path(sys.argv[2]))
        suite.specialization()
        suite.records_and_views()
        suite.storage()
    print("C records, views, bulk operations, specialization and storage limits passed")

#!/usr/bin/env python3
"""Check the Apple silicon process adapter with the actual native link template."""

from pathlib import Path
import sys
import tempfile

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tests"))
from process_test import (LINUX, PROCESS, RESERVE, bad_signatures, close_stdin,
                          compile_image, invoke, object_compilers, reject, require)


def link(obj):
    exe = obj.with_suffix("")
    invoke("xcrun", "clang", "-arch", "arm64", "-mmacosx-version-min=11.0",
           "-Wl,-adhoc_codesign", obj, PROCESS / "darwin.S", PROCESS / "host.c", "-o", exe)
    invoke("codesign", "--verify", "--strict", exe)
    return exe


def check_program(exe, *args, **options):
    result = invoke(exe, *args, status=len(args) + 1, **options)
    require(result.stdout == b"OK" and not result.stderr,
            f"Expected only OK from {exe}, got {result.stdout!r}, {result.stderr!r}")


def reserve_frames(source):
    # The idle frames use 160 MiB each. Leave 192 MiB minus the entry's 108
    # bytes for a final array, and use the live payload above both idle frames.
    reserve = (LINUX / "reserve.apace").read_text().replace("268423120", "83886080")
    other_id = "@08e2d60a3d733bb53099ced1cbe05196"
    other = reserve.replace(RESERVE, other_id).replace("(label reserve)", "(label another)")
    other = other.replace("(body ", "(body (use tail @403ee4a2bb1f8335c21c97f7d80e0a41) ")
    reserve = reserve.replace("(body ", f"(body (use another {other_id}) ")
    records = [reserve, other]
    for record in source.splitlines(keepends=True):
        if "(label entry)" in record:
            record = record.replace("(body ", f"(body (use reserve {RESERVE}) ")
            record = record.replace("(let payload ", "(if (eq used (u32 0)) (let payload ")
            record = record[:-3] + " (pair (at (fill u8 201326484 7) (u32 42)) (pair (fill u8 0 0) (u32 0))))))\n"
        records.append(record)
    return "".join(sorted(records))


def check_object(process, stream, work):
    require(stream.is_file(), f"Please pass a C2 executable. No stream compiler at {stream}.")
    source = (PROCESS / "import.apace").read_text() + Path(__file__).with_name("bridge.apace").read_text()
    source = "".join(sorted(source.splitlines(keepends=True)))
    obj = work / "bridge.o"
    obj.write_bytes(compile_image(process, source))
    require(obj.read_bytes() == compile_image(process, source), "Repeated compilation changed the Mach-O object.")
    names = sorted(invoke("nm", "-j", obj).stdout.decode().splitlines())
    require(names == ["__exit", "_apace_frames", "_body", "_host", "_write"], f"Unexpected symbols: {names}")
    exe = link(obj)
    check_program(exe, "a", "b", "c", preexec_fn=close_stdin)
    with tempfile.TemporaryFile() as input_file:
        input_file.write(b"left unread")
        input_file.seek(0)
        check_program(exe, "a", "b", stdin=input_file)
        require(input_file.tell() == 0, "Process entry consumed stdin.")

    full = reserve_frames(source)
    obj = work / "full.o"
    obj.write_bytes(compile_image(process, full))
    sections = invoke("otool", "-l", obj).stdout.decode()
    bss = sections.partition("sectname __bss")[2].partition("sectname ")[0]
    require(any(line.split() == ["size", "0x0000000020000000"] for line in bss.splitlines()),
            f"Expected 512 MiB of frame space: {sections}")
    check_program(link(obj), "a", "b", "c", "d", preexec_fn=close_stdin)

    # Check a single 256 MiB value, then exceed each limit by one byte.
    limit = full.replace("201326484", "268435456").replace("83886080", "8192")
    compile_image(process, limit)
    reject(process, full.replace("201326484", "201326485"), 4, 8)
    reject(process, limit.replace("268435456", "268435457"), 4, 8)

    changed_name = source.replace("(data ", "(bytes ", 1)
    for changed in [*bad_signatures(source), changed_name]:
        compile_image(stream, changed)
        reject(process, changed)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="apace-process-test.") as tmp:
        check_object(*object_compilers(), Path(tmp))
    print("Apple silicon process compiler checks passed.")

#!/usr/bin/env python3
"""Exercise the x86-64 process compiler directly and check the ELF relocations."""

from pathlib import Path
import re
import sys
import tempfile

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tests"))
from process_test import (LINUX, PROCESS, RESERVE, SYSTEM, bad_signatures, close_stdin,
                          compile_image, invoke, object_compilers, reject, require)


def check_program(obj, status):
    # A direct and a nested request must reach host on an aligned stack.
    exe = obj.with_suffix("")
    invoke("cc", "-no-pie", "-Wl,--fatal-warnings", PROCESS / "linux.S",
           PROCESS / "host.c", obj, "-o", exe)
    result = invoke(exe, "a", "b", "c", "d", preexec_fn=close_stdin, status=status)
    require(not result.stdout and not result.stderr, f"Expected empty streams with status {status}")


def check_object(process, stream, obj):
    prefix = "(apace 0)\n" + (PROCESS / "import.apace").read_text()
    calls = (LINUX / "calls.apace").read_text()
    source = prefix + calls
    changed_label = source.replace("(label system)", "(label change)")
    for changed in [*bad_signatures(source), changed_label]:
        if stream.is_file():
            compile_image(stream, changed)
        reject(process, changed, 2, 0, offset=216)

    first = compile_image(process, source)
    obj.write_bytes(compile_image(process, source))
    require(obj.read_bytes() == first, "Repeated compilation changed the ELF object.")
    relocations = invoke("readelf", "-Wr", obj).stdout.decode()
    require(relocations.count("R_X86_64_") == 2
            and len(re.findall(r"R_X86_64_PLT32 .* host - 4$", relocations, re.MULTILINE)) == 1
            and len(re.findall(r"R_X86_64_32 .* \.bss \+ 0$", relocations, re.MULTILINE)) == 1,
            f"Unexpected relocations: {relocations}")
    check_program(obj, 217)

    # Both the zero-capacity output bound and private fault paths survive relinking.
    obj.write_bytes(compile_image(process, source.replace("(fill u8 0 0) (u32 0)", "(fill u8 0 0) (u32 1)")))
    check_program(obj, 66)
    obj.write_bytes(compile_image(process, prefix + calls.replace("(require true)", "(require false)")))
    check_program(obj, 68)

    # Push both calls to the top of the full 512 MiB frame area via use edges.
    # Leave 24,672 bytes for the import, application and helper.
    reserve = (LINUX / "reserve.apace").read_text().replace("(body ", f"(body (use system {SYSTEM}) ")
    # Reserve belongs below the nested call, not just the entry.
    full = prefix + reserve + "".join(
        line.replace("(body ", f"(body (use reserve {RESERVE}) ") if "(label indirect)" in line else line
        for line in calls.splitlines(keepends=True))
    obj.write_bytes(compile_image(process, full))
    sections = invoke("readelf", "-WS", obj).stdout.decode()
    require(re.search(r"\.bss +NOBITS +\S+ +\S+ +20000000 ", sections),
            f"Expected 512 MiB of frame space: {sections}")
    check_program(obj, 217)

    # Cross the aggregate and individual limits independently by one byte.
    reject(process, full.replace("268423120 9", "268423121 9"), 4, 8)
    reject(process, full.replace("268423120 7", "268435457 7").replace("268423120 9", "8192 9"), 4, 8)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="apace-process-test.") as tmp:
        check_object(*object_compilers(), Path(tmp) / "body.o")
    print("Linux process compiler checks passed.")

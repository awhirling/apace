#!/usr/bin/env python3
"""Check the same JSON reports before or after installing the tools."""
import argparse
import json
import os
from pathlib import Path
import tempfile

from checks import compare, invoke, program
from fixtures import LIMIT, executable_image, fixture, object_image, patch, section_table, service


def run(work, inspector):
    def inspect(*args, **kwargs):
        return invoke(inspector, "--json", *args, cwd=work, **kwargs)

    def check(name, data, report):
        (work / name).write_bytes(data)
        expected = (json.dumps(report, separators=(",", ":")) + "\n").encode()
        compare(inspect(name, close=0), out=expected)
        compare(inspect("-", data=data), out=expected, case=f"{name} from stdin")
        if name == "./--json":
            compare(inspect(data=data), out=expected)

    check("./--json", fixture("reverse.apx.hex"), dict(
        format="APX", version=0, arch="x86-64", interface="exchange/0",
        run="@be55317a27744f08a522b08f10bb2f76", entry=485, input=2,
        output=2, workspace=60, stack=16, effects=[]))
    writer = fixture("service/writer.apx.hex")
    check("writer", writer, dict(
        format="APX", version=1, arch="x86-64", interface="service/0", progress="prefix/0",
        message=6, text=191, slots=[dict(index=0, protocol="write/0", limit=6)],
        sites=[dict(index=0, slot=0, limit=6, resume=2)],
        entries=[
            dict(role="turn", id="@be1846a3ca87418fb34ed07cef5ed514", start=10, end=52, workspace=32, stack=8),
            dict(role="commit", id="@8a8c2c5849bd4b688d9cd2aa03a8c697", start=52, end=160, workspace=20, stack=8),
            dict(role="resume", id="@70a3d476cf704d909f3546336d13a7cb", start=160, end=191, workspace=20, stack=8)]))
    (work / "truncated").write_bytes(writer[:330])
    compare(inspect("truncated"), 1, err=b"Invalid APX image\n")
    (work / "writer").write_bytes(patch(writer, (4, "02")))
    compare(inspect("writer"), 1, err=b"Unsupported APX image\n")

    # Each table spans many writes. Generate expected fields alongside the rows.
    table, _, report = service(1024, 1024)
    check("service", table, report)
    # Both names fill their 16 bytes and every character requires escaping.
    obj = patch(object_image(), (104, "22"*16 + "5c"*16))
    check("object", obj, dict(format="Mach-O", bits=64, arch="arm64", kind="object", sections=[
        dict(segment="\\"*16, section='"'*16, offset=288, size=8, relocations=1),
        dict(segment="__DATA", section="__bss", offset=None, size=1, relocations=0)]))
    (work / "object").write_bytes(patch(obj, (104, "01")))
    compare(inspect("object"), 1, err=b"Invalid Mach-O input\n")
    check("executable", executable_image(), dict(
        format="Mach-O", bits=64, arch="arm64", kind="executable", entry_offset=288,
        sections=[dict(segment="__TEXT", section="__text", offset=288, size=8, relocations=0)]))
    table, _, report = section_table(1024, 1024)
    check("table", table, report)

    # Ignore a non-load header before the first load. Keep all 64 address bits.
    elf = fixture("reverse.hex")
    (work / "elf").write_bytes(elf)
    wide = patch(elf, (64, "00000000"), (24, "efcdab89674523f1")).ljust(LIMIT, b"\0")
    check("wide", wide, dict(format="ELF", bits=64, arch="x86-64", entry="0xf123456789abcdef", segments=[
        dict(permissions="rw-", offset="0x0000000000000000", address="0x0000000010000000",
             file_size="0x0000000000000000", memory_size="0x000000000000003c")]))
    (work / "wide").write_bytes(wide + b"x")
    compare(inspect("wide"), 64, err=b"The file exceeds 16 MiB.\n")
    compare(inspect("-", data=wide+b"x"), 64)
    many = patch(elf[:64], (56, "8000")) + elf[64:120] * 128
    segment = dict(permissions="r-x", offset="0x0000000000000000", address="0x0000000000400000",
                   file_size="0x00000000000006cd", memory_size="0x00000000000006cd")
    check("many", many, dict(format="ELF", bits=64, arch="x86-64", entry="0x0000000000400638",
                             segments=[segment]*128))
    (work / "short").write_bytes(many[:7231])
    compare(inspect("short"), 1, err=b"Invalid or unsupported ELF64 input\n")
    usage = b"Usage: apace-inspect [--json] [FILE|-]\n"
    compare(inspect("--json"), 64, err=usage)
    compare(inspect("elf", "extra"), 64, err=usage)
    compare(inspect("missing"), 65, err=b"Could not read a regular file.\n")
    compare(inspect("elf", close=1), 65)
    print("JSON reports matched APX, Mach-O and ELF fixtures and rejection cases.")


def reports(inspector):
    with tempfile.TemporaryDirectory(prefix="inspect-json.") as directory:
        run(Path(directory).resolve(), inspector)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("inspector", type=program)
    os.umask(0o077)
    os.environ["LC_ALL"] = "C"
    reports(parser.parse_args().inspector)

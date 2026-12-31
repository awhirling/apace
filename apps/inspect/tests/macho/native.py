#!/usr/bin/env python3
"""Compare the inspector with Apple's object reader on locally built products."""
import argparse
from pathlib import Path
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from checks import compare, invoke, program


def summary(path):
    load = subprocess.check_output(["xcrun", "otool", "-l", path], text=True)
    rows = []
    kind = "object"
    section = None
    for line in load.splitlines():
        fields = line.split()
        if len(fields) < 2:
            continue
        name, value = fields[:2]
        if name == "entryoff":
            kind = f"executable   entry file+{value}"
        elif name == "sectname":
            section = {"sectname": value}
        elif section is not None:
            section[name] = value
            if name == "flags":
                zero = (int(value, 16) & 255) in (1, 12, 18)
                at = "zero-fill" if zero else "file+" + section["offset"]
                size = int(section["size"], 16)
                count = int(section["nreloc"])
                rows.append(f"{section['segname']},{section['sectname']}   {at}   "
                            f"{size} byte{'' if size == 1 else 's'}   "
                            f"{count} relocation{'' if count == 1 else 's'}")
                section = None
    if not rows or section is not None:
        raise ValueError(f"Incomplete otool output for {path}")
    return (f"Mach-O 64   arm64   {kind}\n" + "\n".join(rows) + "\n").encode()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("inspector", type=program)
    parser.add_argument("images", type=Path, nargs="+")
    args = parser.parse_args()
    for image in args.images:
        compare(invoke(args.inspector, data=image.read_bytes()), out=summary(image), case=str(image))
    print(f"Matched otool on {len(args.images)} Mach-O files.")

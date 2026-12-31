#!/usr/bin/env python3
"""Print a complete program with one helper and N-1 direct callers."""

import argparse
from pathlib import Path


BODIES = {"mask": "(band n 31)", "equivalent": "(band 31 n)", "fault": "(add n 1)"}


def callers(count, variant="mask"):
    root = Path(__file__).resolve().parents[3]
    lines = [(root / "docs/fixtures/reverse.apace").read_text()]
    for i in range(count, 0, -1):
        body = BODIES[variant] if i == 1 else f"(use f @{1:032x}) (call f n)"
        lines.append(f"(fn @{i:032x} (label id{i}) (export) "
                     f"(contract (in (n u8)) (out u8) (require true) (ensure true)) (body {body}))\n")
    return "".join(lines)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("count")
    parser.add_argument("variant", nargs="?", default="mask", choices=BODIES)
    args = parser.parse_args()
    if (not args.count.isascii() or not args.count.isdecimal() or args.count.startswith("0")
            or len(args.count) > 4 or not 2 <= int(args.count) <= 1022):
        parser.error("COUNT must be an integer from 2 to 1022")
    print(callers(int(args.count), args.variant), end="")

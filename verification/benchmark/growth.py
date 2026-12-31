"""Repeat a single private edit while adding unrelated definitions."""

import os
from pathlib import Path
import sys
import tempfile

import run


def main():
    os.chdir(run.ROOT)
    os.environ["LC_ALL"] = "C"
    number, edit = next((i, case) for i, case in enumerate(run.cases(), 1)
                        if case[:3] == ["impact", "low_bits", "accept"])
    with tempfile.TemporaryDirectory(prefix="apace-growth-") as directory:
        work = Path(directory)
        os.environ["APACE_TASK_DIR"] = str(work / "tasks")
        os.environ["TMPDIR"] = str(work)
        path, _ = run.prepare("impact", work)
        original = path.read_bytes()
        print("pass    added  source B  focus B  affected  focus ms  change ms  impact ms")
        for phase in ("first", "warm"):
            for count in (0, 100, 900):
                # Reserve a disjoint range of IDs for these isolated, unused identities.
                extra = "".join(
                    f"(fn @{i:032x} (label extra_{i}) (export) (contract (in (x u8)) "
                    "(out u8) (require true) (ensure true)) (body x))\n"
                    for i in range(1000, 1000 + count)
                )
                source = original + extra.encode()
                path.write_bytes(source)
                row = run.replay(number, edit, (path, run.snapshot(source)), work)
                if not row["correct"] or row["definitions"] != 4:
                    print(f"Unexpected result with {count} extra definitions", row, file=sys.stderr)
                    return 1
                print(f"{phase:6} {count:6} {len(source):9} {row['focus_bytes']:8} "
                      f"{row['definitions']:9} {row['focus_ns']/1e6:9.2f} "
                      f"{row['change_ns']/1e6:10.2f} {row['impact_ns']/1e6:10.2f}", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())

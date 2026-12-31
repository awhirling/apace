#!/usr/bin/env python3
"""Replay the pinned queue as data. No emitted code runs and no stream is opened."""

from pathlib import Path
import sys
from tempfile import TemporaryDirectory

from evidence import replay
from source import Program

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from fixtures import author, pin, require


QUEUE = HERE.parent / "provider/queue.apace"
ENTRY = "@9eb25f149e912865f11bd4d2933160a4"
BASE = "hf290011c6fc5c5295ed504599b32d2ddd71fdc4aa717da39dc2bfa85275d9bf7"
BYTE = "h53284c75e8f2eca8a40d9cd4626531b056d7c4cbe2e982906a1336ee84d3dd72"
COUNT = "h424d1d4a08d6f19cd869a83eabc037c37cd52aaa623ed5d9b5bed87777f9d06e"
WATCH = "hf1270731d2f16c9a4f3a4763a6dadd1c9043084911050b12e10f8a368d9d683e"


def subjects():
    # Choose the subject independently of the submitted evidence.
    programs = {}
    with TemporaryDirectory(prefix="provider-evidence.") as work:
        for name, digest in (("base", BASE), ("byte", BYTE), ("count", COUNT), ("watch", WATCH)):
            path = Path(work) / digest
            if name == "base":
                source = author("canon", QUEUE)
            else:
                source = author("change", QUEUE, data=(HERE / f"{name}.change").read_bytes())
            path.write_bytes(source)
            pin(path, digest)
            programs[digest] = Program(source)
    return programs


def main():
    programs = subjects()

    def expect(expected, digest, *files):
        actual = replay(programs[digest], ENTRY, digest, files)
        require(actual == expected, f"Expected {expected}, got {actual} for {digest}")

    proof = (HERE / "queue.apv").read_bytes()
    ok = "established 2828/2828"
    empty = "unknown 0/2828 advance 1"
    expect(ok, BASE, proof)
    expect(empty, BASE)
    expect(empty, BYTE, proof)

    # Coverage combines across files. An unsuccessful rule leaves its key open.
    lines = proof.splitlines(keepends=True)
    partial = b"".join(line for line in lines if b"(for (arm))" not in line)
    arm = lines[0] + b"".join(line for line in lines if b"(for (arm))" in line)
    expect("unknown 2804/2828 arm", BASE, partial)
    expect(ok, BASE, arm, partial)
    wrong = proof.replace(b"queue prior b0 b1 b2", b"queue prior b0 b1 b1")
    expect("unknown 2816/2828 advance 3", BASE, wrong)
    expect(ok, BASE, wrong, proof)
    partial = b"".join(line for line in lines if b"(for (framing))" not in line)
    expect("unknown 720/2828 framing", BASE, partial)

    for bad in (
        proof + lines[-1],
        proof.replace(b"reply 0 1", b"reply 0 01"),
        proof.replace(b"(entry @9", b"(entry @8"),
        proof.replace(b"(model queue_write 0)", b"(model queue_write 1)"),
        proof[:-1],
        proof * 4,
        proof + b"\0\n",
    ):
        expect(empty, BASE, bad)
        expect(ok, BASE, bad, proof)

    # A matching header cannot make a valid proof cover an edited source.
    attempt = proof.replace(BASE.encode(), BYTE.encode())
    byte = (HERE / "byte.apv").read_bytes()
    watch = (HERE / "watch.apv").read_bytes()
    expect("unknown 2774/2828 advance 1", BYTE, attempt)
    expect("refuted advance 3", BYTE, attempt, byte)
    expect("refuted advance 2", COUNT, (HERE / "count.apv").read_bytes())
    expect("refuted arm", WATCH, watch)
    expect(empty, BYTE, byte.replace(b"107 33 0", b"107 34 0"))
    expect(empty, WATCH, watch.replace(b"(drain) ", b""))
    expect(empty, WATCH, watch.replace(b"(drain) (arm)", b"(arm) (arm)"))
    expect(empty, WATCH, watch.replace(b"(for (arm))", b"(for (consume))"))
    print("APV 2 queue replay passed 2,828 symbolic cases, partial proofs and three counterexamples.")


if __name__ == "__main__":
    main()

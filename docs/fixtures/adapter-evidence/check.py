#!/usr/bin/env python3
"""Check the controller and private edits as data without executing callbacks."""

from pathlib import Path
import re
import sys
import tempfile

HERE = Path(__file__).resolve().parent
sys.path.insert(1, str(HERE.parent))
sys.path.insert(2, str(HERE.parent / "provider-evidence"))
from evidence import replay
from examples import handover, sweep
from fixtures import author, pin, require
from source import Program

# Issue the subjects independently of the evidence.
DIGESTS = {
    "adapter": "hfefd470370af764a7d9389c55159c7ebf94812f82a87f94e4878c700786dd24f",
    "range": "h0a83832591344ade55a9d65a5e6af20ff733b412aff5d0a9bca40ac434a01813",
    "ticket": "hd588541a2c4f44b38130486635ec9eca149e98a328cdc128408a450750f0b846",
    "release": "he3558c85bb44f7efd6d4524120a8646da198f39cedeab1597089e658157f911b",
    "limit": "h34b7d4257271d7d173fb9faf99e3ed870103b7873fc11f950bbf513f087bc87c",
    "wake": "h17eec5caae0cb03b8504f5fd0a441a81be791aea712f76951b018fcdb28962ba",
}
PROVIDER = "hf290011c6fc5c5295ed504599b32d2ddd71fdc4aa717da39dc2bfa85275d9bf7"


def check(programs):
    def expect(wanted, name, *files):
        actual = replay(programs[name], DIGESTS[name], *files)
        require(actual == wanted, f"{name} expected {wanted}, got {actual}")

    proofs = {name: (HERE / f"{name}.apv").read_bytes() for name in DIGESTS}
    all_phases = proofs["adapter"]
    ok = "established 1800/1800"
    empty = "unknown 0/1800"
    expect(ok, "adapter", all_phases)
    expect(empty, "adapter")
    expect(empty, "range", all_phases)

    # Terminal phases stutter. Swapping their codes preserves their local
    # steps but invalidates the relation with their predecessors.
    live = all_phases.replace(b" failed isolated", b"")
    end = re.sub(rb"\(check open .* parked ", b"(check ", all_phases)
    mixed = end.replace(b"9 10 11", b"9 11 10")
    expect("unknown 1532/1800", "adapter", live)
    expect("unknown 268/1800", "adapter", mixed)
    expect("unknown 1532/1800", "adapter", live, mixed)
    expect(ok, "adapter", end, live)

    # Bad bindings and malformed files supply no evidence.
    for invalid in (
        all_phases.replace(b"(entry @3", b"(entry @4"),
        all_phases.replace(b"9 10 11", b"9 10 10"),
        all_phases.replace(b"open entering", b"entering open"),
        all_phases + all_phases.splitlines(keepends=True)[-1],
        all_phases.rstrip(),
        all_phases.replace(b"open", b"open\x00"),
        b" " * 4096 + all_phases,
    ):
        expect(empty, "adapter", invalid)
        expect(ok, "adapter", invalid, all_phases)

    # A failed simulation leaves a question open. A mismatch can refute it.
    attempt = all_phases.replace(DIGESTS["adapter"].encode(), DIGESTS["limit"].encode())
    expect("unknown 1340/1800", "limit", attempt)
    expect("refuted 1 submit", "range", proofs["range"])
    expect("refuted 2 report", "ticket", proofs["ticket"])
    expect("refuted 2 report", "release", proofs["release"])
    expect("refuted 3 report", "limit", attempt, proofs["limit"])
    expect("refuted 7 wake", "wake", proofs["wake"])
    expect(empty, "limit", proofs["limit"].replace(b"observed 3 1 4", b"observed 3 1 5"))
    expect(empty, "limit", proofs["limit"].replace(b"submit 3", b"submit 0"))
    expect(empty, "wake", proofs["wake"].replace(b" (commit)", b""))
    print("APV 3 passed 1,800 symbolic cases, partial simulations and five counterexamples.")


def main():
    with tempfile.TemporaryDirectory(prefix="adapter-evidence.") as tmp:
        programs = {}
        controller = HERE / "adapter.apace"
        for name, digest in DIGESTS.items():
            target = Path(tmp) / name
            if name == "adapter":
                data = author("canon", controller)
            else:
                data = author("change", controller, data=(HERE / f"{name}.change").read_bytes())
            target.write_bytes(data)
            pin(target, digest)
            programs[name] = Program(data)
        check(programs)
        queue = Path(tmp) / "queue"
        queue.write_bytes(author("canon", HERE.parent / "provider/queue.apace"))
        pin(queue, PROVIDER)
        handover(programs["adapter"], Program(queue.read_bytes()))
        sweep(programs["adapter"])
        print("Queue handover and 15,360 callback cases passed with stale and duplicate notifications.")


if __name__ == "__main__":
    main()

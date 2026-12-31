#!/usr/bin/env python3
"""Check selection, individual verdicts and retry behavior for grouped requests."""

import json
import unittest

from callers import callers
from support import HERE, REVERSE, Scenario


CALLS = HERE / "calls.apace"
IMPACT = HERE / "impact.apace"


class Batches(Scenario):
    def check(self, src, excluded, established, refuted, unknown):
        code = int(established == 0 or refuted > 0 or unknown > 0)
        self.raw = self.author("scalar", src, "--all", "--json", code=code)
        self.assertEqual(self.raw.count("\n"), 1)
        report = json.loads(self.raw)
        self.fields(report, excluded=excluded, established=established, refuted=refuted, unknown=unknown)
        return report

    def match(self, src, label, code=0, draft=None, **expected):
        args = [src, label] if draft is None else [src, label, draft]
        single = self.author("scalar", *args, "--json", code=code).rstrip("\n")
        self.fields(json.loads(single), **expected)
        self.assertIn('"result":' + single + "}", self.raw)

    def test_selection(self):
        report = self.check(CALLS, 1, 6, 0, 0)
        self.assertEqual(report["established_literal_true"], 0)
        self.assertIn('"guarantee":"expression"', self.raw)
        for label in ("choose", "keep", "predecessor", "successor", "zero", "restore"):
            self.match(CALLS, label)
        self.assertEqual(self.author("scalar", "-", "--all", "--json", input=CALLS.read_bytes()),
                         self.raw)

        # A broken helper has a witness and blocks its otherwise checkable callers.
        broken = self.change(CALLS, self.snapshot(CALLS, "predecessor"), "(set predecessor (body n))")
        self.check(broken, 1, 4, 1, 1)
        self.match(broken, "choose", 1, reason="helper")
        self.match(broken, "predecessor", 1, reason="ensure")
        self.match(broken, "zero")

        report = self.check(IMPACT, 1, 5, 0, 0)
        self.assertEqual(report["established_literal_true"], 5)
        self.assertIn('"guarantee":"literal_true"', self.raw)
        self.assertIn("No faults for 256 admitted inputs. The guarantee permits every result.",
                      self.author("scalar", IMPACT, "low_bits"))

        # Repeated labels must select by stable ID, even with one refutation.
        base = self.snapshot(IMPACT, "unused")
        duplicate = self.change(IMPACT, base, "(set unused (label odd)) (set unused (body (add n 1)))")
        self.check(duplicate, 1, 4, 1, 0)
        self.assertIn('"example":{"input":[255]}', self.raw)
        text = self.author("scalar", duplicate, "--all", code=1)
        self.assertIn("odd  refuted  @1c174f9ef7fee62adbc0163bd092883f", text)
        self.assertIn("odd  established  @de082833b8877af5e3f2eabd2bd688b1", text)
        self.assertIn("The body fails to evaluate at (255).", text)

        shared = self.change(IMPACT, base, "(set low_bits (body (add n 1)))")
        self.check(shared, 1, 1, 1, 3)
        for label in ("low_bits", "selected", "enabled", "odd"):
            self.match(shared, label, 1)
        loops = HERE / "loops.apace"
        self.check(loops, 1, 1, 0, 1)
        self.match(loops, "reference", 1)
        wide = self.change(IMPACT, base, """
            (add (fn beyond (export)
              (contract (in (x u32) (y u32) (z u32) (flag bool)) (out bool)
                (require true) (ensure true))
              (body flag)))""")
        self.check(wide, 1, 6, 0, 0)
        self.match(wide, "beyond")
        self.assertEqual(self.check(REVERSE, 2, 0, 0, 0)["definitions"], [])
        self.assertEqual(self.author("scalar", IMPACT, "--all", IMPACT, code=2), "")

    def leaves(self):
        # Two full batches and a final partial one, with failures at both boundaries.
        rows = [REVERSE.read_text()]
        for i in range(131, 0, -1):
            body = "(add n 1)" if i in (64, 65) else "(first (pair n n))" if i == 129 else "n"
            rows.append(f"(fn @{i:032x} (label leaf{i}) (export) "
                        f"(contract (in (n u8)) (out u8) (require true) (ensure true)) (body {body}))\n")
        return self.write("leaves", "".join(rows))

    def test_batch_boundaries(self):
        leaves = self.leaves()
        self.check(leaves, 2, 128, 2, 1)
        for i in (1, 63, 128, 130, 131):
            self.match(leaves, f"leaf{i}")
        for i in (64, 65, 129):
            self.match(leaves, f"leaf{i}", 1)
        renamed = self.write("renamed", leaves.read_text().replace("(label leaf", "(label renamed"))
        self.raw = self.author("impact", leaves, renamed, "--json", code=1)
        self.fields(json.loads(self.raw), established=128, refuted=2, unknown=1)
        for i in (64, 65, 129, 131):
            self.match(leaves, f"leaf{i}", int(i != 131), renamed)

    def record_requests(self):
        self.sizes = self.work / "sizes"
        self.short = self.work / "short"
        self.install_probe("scalar", """
data = sys.stdin.buffer.read()
sizes = work / "sizes"
with sizes.open("a") as output:
    print(data.count(bytes([30])) + 1, file=output)
if (work / "short").exists() and len(sizes.read_text().splitlines()) == 2:
    sys.stdout.buffer.write(b"short")
else:
    import tempfile
    with tempfile.TemporaryFile() as request:
        request.write(data)
        request.seek(0)
        os.dup2(request.fileno(), 0)
        os.execv(native, [native])
""")

    def requests(self):
        counts = [int(n) for n in self.sizes.read_text().splitlines()]
        self.sizes.unlink()
        return counts

    def test_short_reply(self):
        # Truncate group two. Individual retries must reproduce every report byte.
        self.record_requests()
        for source, totals, expected in [
            (self.leaves(), (2, 128, 2, 1), [64, 64, 3]),
            (IMPACT, (1, 5, 0, 0), [1, 1, 5]),
        ]:
            self.check(source, *totals)
            self.assertEqual(self.requests(), expected)
            proper = self.raw
            self.short.touch()
            self.check(source, *totals)
            self.assertEqual(self.raw, proper)
            counts = self.requests()
            if source != IMPACT:
                self.assertEqual(len(counts), 133)
            self.short.unlink()

    def test_shared_proofs(self):
        self.record_requests()
        # Crossing a chunk boundary must not repeat the shared proof.
        many = self.write("many", callers(128))
        broken = self.write("broken", callers(128, "fault"))
        self.check(many, 2, 128, 0, 0)
        self.assertEqual(self.requests(), [1, 64, 64])
        self.check(broken, 2, 0, 1, 127)
        self.assertEqual(self.requests(), [1, 1])
        self.match(broken, "id128", 1)
        self.sizes.unlink()

        # The same ID on two sides needs two independent proofs.
        equivalent = self.write("equivalent", IMPACT.read_text().replace("(band n 15)", "(band 15 n)"))
        self.report("impact", IMPACT, equivalent, established=4, refuted=0, unknown=0)
        self.assertEqual(self.requests(), [2, 2, 4])

        # A failed helper must skip every remaining dependent proof.
        shared = self.change(IMPACT, self.snapshot(IMPACT, "low_bits"), "(set low_bits (body (add n 1)))")
        self.check(shared, 1, 1, 1, 3)
        self.assertEqual(self.requests(), [1, 2])
        for side, base, draft in [("base", shared, IMPACT), ("draft", IMPACT, shared)]:
            self.raw = self.author("impact", base, draft, "--json", code=1)
            self.fields(json.loads(self.raw), established=0, refuted=1, unknown=3)
            self.assertEqual(self.requests(), [2, 1, 1])
            for caller in ("selected", "enabled", "odd"):
                self.match(base, caller, 1, draft, reason="helper", side=side)
            self.sizes.unlink()


if __name__ == "__main__":
    unittest.main()

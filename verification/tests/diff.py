#!/usr/bin/env python3
"""A behavioral report counts differences. It grants no write permission."""

from support import ROOT, Planner, case, costly, main, plan


def program(require, ensure, body):
    return f"""(apace 0)
(fn {ROOT} (label example) (export example)
  (contract (in (x u8) (y u8) (z u8)) (out (option u8))
    (require {require}) (ensure {ensure})) (body {body}))
"""


class Diff(Planner):
    def compare(self, before, after):
        return self.check("\x01", before, "\0", after)

    def diagnostic(self, before, after, prefix):
        rows = self.compare(before, after).splitlines()
        self.assertEqual(len(rows), 1, rows)
        self.assertTrue(rows[0].startswith(prefix + " "), rows)

    def test_domains_and_answers(self):
        base = plan("base")
        # Two permission changes and one return change occupy the same set.
        self.assertEqual(self.compare(case("changed"), plan("a")), """\
diff 16777216 8421376 8421376 8421376 32896 1 1
export 14 75 102 112 122
gained 0 0 0 257 257 0 0 257 1
lost 0 0 0 257 257 0 0 257 1
added 32896 2 0 256 0 1 18 0 1
removed 32896 2 0 256 0 1 18 256 1
returned 32896 2 0 256 0 1 18 257 1
end
""")
        self.assertIn("returned 32896 2 0 0 256 18 1 257 1", self.compare(base, case("changed")).splitlines())

        # Domain changes count separately from changed answers or permissions.
        rows = self.compare(base, plan("extended")).splitlines()
        self.assertIn("diff 16777216 8421376 16777216 8421376 8355840 1 1", rows)
        self.assertIn("gained 8355840 8 256 257 256 0 1 257 1", rows)
        self.assertIn("added 0 0 0 257 257 0 0 257 1", rows)
        self.assertIn("returned 0 0 0 257 257 0 0 257 1", rows)
        self.assertIn("lost 5592320 4 1 256 257 1 0 257 1", self.compare(base, case("restricted")).splitlines())

        # A weaker contract permits another 256 results for every admitted triple.
        rows = self.compare(base, case("weaker")).splitlines()
        self.assertIn("diff 16777216 8421376 8421376 8421376 8421376 1 2", rows)
        self.assertIn("added 8421376 7 0 0 0 0 0 256 256", rows)
        self.assertIn("returned 0 0 0 257 257 0 0 257 1", rows)
        self.assertIn("removed 8421376 7 0 0 0 0 0 256 256", self.compare(case("weaker"), base).splitlines())
        rows = self.compare(case("open"), case("open-none")).splitlines()
        self.assertIn("diff 16777216 8421376 8421376 8421376 2829056 2 2", rows)
        self.assertIn("returned 2829056 3 0 0 256 16 1 257 1", rows)

    def test_affine_answers(self):
        # The two answers coincide exactly once per row.
        byte = program("true", "true", "(some z)")
        seven = program("true", "true", "(some 7)")
        rows = self.compare(byte, seven).splitlines()
        self.assertIn("diff 16777216 16777216 16777216 16777216 16711680 2 2", rows)
        self.assertIn("returned 16711680 0 0 0 7 8 0 257 1", rows)
        rows = self.compare(program("true", "(eq result none)", "none"), byte).splitlines()
        self.assertIn("diff 16777216 16777216 16777216 16777216 16777216 1 2", rows)
        self.assertIn("added 16777216 15 0 256 0 1 8 0 256", rows)
        self.diagnostic(byte, program("false", "true", "none"), "refuted empty_domain")

    def test_callers(self):
        diamond = plan("diamond")
        rows = self.compare(diamond, diamond.replace("(add sent count)", "(add count sent)")).splitlines()
        self.assertIn("diff 16777216 8421376 8421376 8421376 0 1 1", rows)
        for side in range(2):
            self.assertEqual(sum(row.startswith(f"caller {side} ") for row in rows), 3)
        self.assertEqual(len(self.compare(plan("base"), plan("base")).splitlines()), 8)

    def test_exhaustion(self):
        # Positive witnesses survive exhaustion, but no predicate is certified.
        rows = self.compare(plan("base"), costly(case("changed")))
        counts = {row.split()[0]: list(map(int, row.split()[1:])) for row in rows.splitlines()}
        examined, *_, changed, _, _ = counts["diff"]
        self.assertTrue(0 < examined < 16777216)
        self.assertGreater(changed, 0)
        n, region, _, _, _, before, after, *_ = counts["returned"]
        self.assertEqual((n, region, before, after), (changed, 0, 0, 0))

    def test_faults_and_boundaries(self):
        base = plan("base")
        self.diagnostic(base, plan("ab"), "refuted call_require 0 0 1")
        self.diagnostic(plan("ab"), base, "refuted baseline 0 0 1")
        self.diagnostic(base, case("hidden"), "refuted ensure")
        self.diagnostic(base, case("partial"), "unknown postcondition")
        self.diagnostic(base, base.replace("(export plan_write)", "(export another)"), "interface")
        self.diagnostic(base, base.replace("@0273", "@1273"), "interface")
        self.diagnostic(base * 2, base, "invalid declaration")
        self.diagnostic(base, base * 2, "invalid declaration")
        head, tail = base.rsplit("\n", 2)[:2]
        self.diagnostic(head + "\n", tail + "\n" + base, "invalid declaration")
        self.diagnostic(base + "\0", base, "invalid")
        self.diagnostic(base, base + "\0", "invalid")
        self.diagnostic(base, " " * 32768, "unknown token_limit")


if __name__ == "__main__":
    main()

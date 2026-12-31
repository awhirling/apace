#!/usr/bin/env python3
"""Assemble requests and compare the exact responses from the native workers."""

from calls import Calls
from diff import Diff
from graph import Graph
from incremental import Incremental
from support import LEAF, ROOT, Planner, case, main, plan


class Decisions(Planner):
    def test_oracle(self):
        for name in ("base", "a", "b", "diamond"):
            source = plan(name)
            self.evaluate(source, "6 3 3", "some 6")
            self.evaluate(source, "6 3 4", "none")
            self.evaluate(source, "255 255 0", "some 255")
            self.evaluate(source, "255 255 1", "none")
            self.evaluate(source, "0 1 0", "outside_domain")
            self.assertEqual(self.worker("oracle", "0\n" + source), "matched 16777216\n")
        self.evaluate(plan("ab"), "6 3 4", "fault call_require 6 3 4 482 316")
        self.assertEqual(self.worker("oracle", "1\n" + plan("ab")), "matched 16777216\n")
        self.assertEqual(self.worker("oracle", "0\n" + case("changed")), "matched 0\n")

    def expect(self, expected, *sources):
        self.assertEqual(self.check(*sources), expected + "\n")

    def test_checks(self):
        base = plan("base")
        self.expect("established 8421376 8421376", base)
        self.expect("established exact 8421376 8421376", base, plan("a"))
        self.expect("established exact 8421376 2829056", base, plan("b"))
        self.expect("refuted call_require 0 0 1 476 310 5592320", plan("ab"))
        self.expect("refuted call_require 0 0 1 1120 954 5592320", plan("a"), plan("ab"))
        self.expect("refuted call_require 0 0 1 1116 950 5592320", plan("b"), plan("ab"))

        # Domain, allowed set and actual answer are different obligations.
        self.expect("established 8421376 8421376", case("changed"))
        self.expect("refuted result 0 0 0 865 0 32896", base, case("changed"))
        self.expect("refuted allowed 0 0 0 865 0 8421376", base, case("weaker"))
        self.expect("refuted domain 0 0 1 841 0 5592320", base, case("restricted"))
        self.expect("refuted empty_domain 14", case("empty"))
        self.expect("established exact 8421376 8421376", base, case("arg-order"))

        # A helper can fail on inputs its caller never sends.
        self.evaluate(case("hidden"), "6 3 4", "none")
        self.expect("refuted ensure 0 0 1 537 0 5592320", case("hidden"))
        self.evaluate(case("broken"), "0 0 0", "fault ensure 0 0 0 190 0")
        self.expect("refuted ensure 0 0 0 184 0 32896", case("broken"))
        self.evaluate(case("unsafe"), "0 1 1", "fault underflow 0 1 1 170 0")
        self.expect("refuted underflow 0 1 0 845 0 8355840", base, case("unsafe"))
        self.evaluate(case("skip"), "0 0 0", "none")
        self.evaluate(case("skip"), "6 3 4", "fault overflow 6 3 4 217 0")
        self.expect("refuted overflow 1 0 0 211 0 16711680", case("skip"))
        self.evaluate(case("complement"), "0 0 0", "some 255")
        self.expect("established 16777216 0", case("complement"))

        # Even when the actual answer passes, the guarantee may fault on a hypothetical result.
        self.evaluate(case("partial"), "0 0 0", "none")
        self.expect("unknown postcondition 174", case("partial"))
        self.evaluate(case("invalid"), "0 0 0", "invalid expression 193")
        self.expect("invalid expression 187", case("invalid"))
        self.expect("invalid declaration 1362", base, base, base)
        self.expect("invalid input 8", "(apace 0")

    def intent(self, expected, rules, *sources):
        self.expect(expected, f"(intent {rules})\n", *sources)

    def test_intent(self):
        caller, helper = ROOT, LEAF
        base = plan("base")

        # Only the explicitly supplied input cases can override exact preservation.
        # There is one exact fit for each sent <= size. New inputs have sent > size
        # and can take all 256 lengths. Together the cases cover 8,388,736 triples.
        bug = case("changed")
        extended = plan("extended")
        repair = f"(replace {caller} (when (eq (sum sent count) size)) (expect (some size)))"
        extend = f"(extend {caller} (when (gt sent size)) (expect none))"
        self.intent("established intent 32896 0 32896", repair, bug)
        self.intent("established repair 32896 0 32896", repair, bug, plan("a"))
        self.intent("established repair 0 8355840 8355840", extend, base, extended)
        self.intent("established repair 32896 8355840 8388736", f"{repair} {extend}", bug, extended)
        self.evaluate(extended, "6 7 0", "none")
        self.evaluate(extended, "6 6 0", "some 6")
        self.intent("refuted expected 0 0 0 93 0 256", repair, bug, bug)
        self.intent("refuted domain 0 1 0 929 0", extend, base, base)
        self.intent("refuted domain 0 1 0 963 0", repair, bug, extended)
        self.intent("refuted result 0 0 0 943 0", extend, bug, extended)
        self.intent("refuted allowed 0 0 0 973 0", repair, bug, case("weaker"))
        self.intent("refuted call_require 0 0 1 1265 1099", repair, bug, plan("ab"))
        self.intent("refuted ensure 0 0 1 1326 0 5592320", repair, bug, case("hidden"))
        self.intent("unknown postcondition 963", repair, bug, case("partial"))

        # A narrower promise alone can be the repair. A matching execution with
        # the old unconstrained promise still fails.
        promise = (f"(replace {caller} (when (le sent size)) "
                   "(expect (if (le (sum sent count) size) (some (add sent count)) none)))")
        self.intent("established repair 8421376 0 8421376", promise, case("weaker"), base)
        self.intent("refuted allowed 0 0 0 942 0", promise, case("weaker"), case("weaker"))

        # The guard applies everywhere. Its outcome is evaluated only where selected.
        self.intent("refuted case_fault 0 1 0 67 0",
                    f"(replace {caller} (when (gt count (sub size sent))) (expect none))", base)
        self.intent("refuted case_fault 1 1 255 87 0",
                    f"(replace {caller} (when (eq sent size)) (expect (some (add sent count))))", base)
        self.intent("established repair 32896 0 32896",
                    f"(replace {caller} (when (eq (sum sent count) size)) (expect (some (add sent count))))", bug, base)
        self.intent("refuted overlap 0 0 0 192 0", f"{repair} {repair}", bug)
        self.intent("refuted empty_case 87", f"{extend} (replace {caller} (when false) (expect none))", base)
        self.intent("refuted no_change 87", f"{extend} {repair}", base)
        self.intent("refuted case_domain 0 1 0 71 0", f"(replace {caller} (when true) (expect none))", base)
        self.intent("refuted case_domain 0 0 0 70 0", f"(extend {caller} (when true) (expect none))", base)
        self.intent("invalid expression 57", f"(replace {caller} (when size) (expect none))", base)
        self.intent("invalid expression 71", f"(replace {caller} (when true) (expect result))", base)
        self.intent("invalid expression 71",
                    f"(replace {caller} (when true) (expect (call step size sent count)))", base)
        self.intent("invalid intent 8", f"(replace {helper} (when true) (expect none))", base)
        self.intent("invalid intent 8", f"(replace {caller} (when true) (expect (some 1) none))", base)

        # Intersect the comparison with changes in the selector and in the
        # expected value. Check even the last point of the last interval.
        last = f"(replace {caller} (when (and (eq size 255) (and (eq sent 255) (eq count 255)))) (expect (some 0)))"
        self.intent("established intent 1 0 1", last, base)
        self.intent("refuted expected 255 255 255 121 0 256", last, base, base)
        vary = f"(replace {caller} (when (le sent size)) (expect (some count)))"
        self.intent("established intent 8421376 0 8388480", vary, base)
        self.intent("refuted expected 0 0 1 81 1 256", vary, base, base)


if __name__ == "__main__":
    main()

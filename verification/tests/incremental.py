#!/usr/bin/env python3
"""Every warm decision must match an independent one-shot check."""

from support import Planner, case, costly, main, plan


class Incremental(Planner):
    def history(self, *edits, trace):
        warm = self.session(*edits, graph=False)
        self.assertEqual(self.trace, trace)
        prior = ""
        cold = []
        for edit in edits:
            reply = self.check(prior, edit)
            cold.append(reply)
            if reply.startswith("established "):
                prior = edit
        self.assertEqual(warm, "".join(cold))
        return warm

    def test_failed_combination(self):
        warm = self.history(plan("base"), plan("a"), plan("ab"), plan("b"), plan("ab"),
                            case("b-swapped"), plan("b"), trace="""\
request=1 head=0 cold
request=2 head=1 public=check-body helper=reuse
request=3 head=2 public=check-helper-dependency helper=check-contract
request=4 head=2 public=check-body helper=check-contract
request=5 head=4 public=check-body helper=reuse
request=6 head=4 public=reuse-helper-contract helper=check-body
request=7 head=6 public=reuse-helper-contract helper=derive-from-contract
""")
        self.assertIn("refuted call_require 0 0 1 1120 954 5592320", warm.splitlines())
        self.assertIn("refuted call_require 0 0 1 1116 950 5592320", warm.splitlines())

    def test_moved_helper(self):
        base = plan("base")
        header, caller, helper = base.splitlines(keepends=True)
        renamed = (header + helper.replace("(label advance)", "(label next_offset)")
                   + caller.replace("(body ", "(body    "))
        dangling = header + caller + helper.replace("@5437", "@6437")
        rebound = base.replace("@5437", "@6437")
        interface = base.replace("(export plan_write)", "(export changed)")
        warm = self.history(base, renamed, dangling, interface, case("invalid"), case("partial"),
                            case("weaker"), case("changed"), case("hidden"), case("late"),
                            case("private"), rebound, trace="""\
request=1 head=0 cold
request=2 head=1 public=reuse helper=reuse
request=3 head=2 validation
request=4 head=2 validation
request=5 head=2 validation
request=6 head=2 validation
request=7 head=2 public=compare-contract helper=reuse
request=8 head=2 public=compare-contract helper=reuse
request=9 head=2 public=check-failed-helper helper=check-body
request=10 head=2 public=check-body helper=reuse
request=11 head=2 public=reuse-helper-contract helper=check-body
request=12 head=11 public=check-body helper=check-new
""")
        self.assertRegex(warm, r"(?m)^refuted ensure 6 3 4 [0-9]+ 0 1$")

    def test_unrestricted_guarantee(self):
        warm = self.history(case("open"), case("open-none"), case("open"), trace="""\
request=1 head=0 cold
request=2 head=1 public=compare-answers helper=check-body
request=3 head=1 public=reuse helper=reuse
""")
        self.assertIn("refuted result 0 0 0 729 0 2829056", warm.splitlines())

    def test_empty_caller_set(self):
        inline = case("inline")
        header, caller, helper = inline.splitlines(keepends=True)
        alone = header + caller
        self.history(alone, inline, alone, plan("b"), plan("ab"), trace="""\
request=1 head=0 cold
request=2 head=1 public=reuse helper=check-new
request=3 head=2 public=reuse helper=absent
request=4 head=3 public=check-body helper=check-new
request=5 head=4 public=check-body helper=reuse
""")
        # Exhaust the visit budget in a helper the export never calls.
        warm = self.history(inline, alone + costly(helper), inline, trace="""\
request=1 head=0 cold
request=2 head=1 public=reuse helper=check-contract
request=3 head=1 public=reuse helper=reuse
""")
        self.assertIn("unknown check_limit 13650688", warm.splitlines())

    def test_snapshot_boundaries(self):
        alone = "".join(case("inline").splitlines(keepends=True)[:2])
        splice = case("open-none").splitlines(keepends=True)[-1] + alone
        forged = ("\0" + alone) * 2
        warm = self.session(forged, plan("base") * 2, alone, splice, " " * 32767,
                            forged, alone, graph=False, interactive=True)
        self.assertEqual(warm, f"""\
invalid input 0
invalid declaration 681
established 8421376 0
invalid declaration {len(alone)}
unknown input_limit 32766
invalid input {len(alone)}
established exact 8421376 0
""")
        self.assertIn("request=7 head=3 public=reuse helper=absent", self.trace.splitlines())

    def test_input_limit(self):
        base = plan("base")
        oversized = base.ljust(32767 - len(base))
        warm = self.session(" " * 32767, base, oversized, base, graph=False)
        self.assertEqual(warm, """\
unknown input_limit 32766
established 8421376 8421376
unknown input_limit 32766
established exact 8421376 8421376
""")
        self.assertIn("request=3 head=2 input=too-large", self.trace.splitlines())


if __name__ == "__main__":
    main()

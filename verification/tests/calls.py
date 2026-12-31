#!/usr/bin/env python3
"""Exercise nested calls, aliases, deep chains and changes through a shared leaf."""

import re

from support import LAST as COMMIT, LEAF, PROBE, ROOT, Planner, main, plan, reverse_definitions


def chain(depth, fanout):
    # Stress the per-call limit independently of the source size. The linear
    # chain quadruples count at each step but admits zero all the way down.
    source = "(apace 0)\n"
    step = "(call step size sent count)"
    for i in range(1, depth + 1):
        export = " plan_write" if i == 1 else ""
        body = "none"
        if i < depth:
            body = f"(use step @{i+1:032d}) "
            if fanout:
                body += f"(if (and (eq {step} none) (eq {step} none)) {step} none)"
            else:
                body += "(call step size sent (add (add count count) (add count count)))"
        source += (f"(fn @{i:032d} (label f{i}) (export{export}) "
                   "(contract (in (size u8) (sent u8) (count u8)) (out (option u8)) "
                   f"(require true) (ensure true)) (body {body}))\n")
    return source


def body(line, expression):
    return line.partition("(body ")[0] + f"(body {expression}))\n"


class Calls(Planner):
    def setUp(self):
        source = plan("diamond")
        self.diamond = source
        header, caller, leaf, probe, commit = source.splitlines(keepends=True)
        self.tight = header + caller + plan("b").splitlines(keepends=True)[-1] + probe + commit
        self.open = re.sub(r"\(ensure .* \(body ", "(ensure true)) (body ", source)
        self.different = self.open.replace(leaf[leaf.index("(body "):], "(body none))\n")

    def test_evaluation(self):
        header, caller, leaf, probe, commit = self.open.splitlines(keepends=True)
        # Evaluate a call inside argument three. Resume the outer call with its original inputs.
        caller = caller.partition("(if (eq (call test ")[0] + (
            "(call write size sent (if (eq (call test size sent count) none) 0 count))))\n")
        commit = commit.replace(
            "(call step size sent count)",
            "(if (gt count (sub size sent)) none (call step size sent (sub (sub size sent) count)))",
        )
        nested = header + caller + leaf + probe + commit
        self.evaluate(self.tight, "6 3 4", "fault call_require 6 3 4 577 920")
        self.evaluate(nested, "6 3 4", "some 6")
        self.evaluate(nested, "6 3 2", "some 4")
        self.evaluate(chain(18, False), "0 0 0", "none")
        self.evaluate(chain(18, False), "6 3 4", "fault overflow 6 3 4 789 499")
        wide = chain(13, True)
        self.evaluate(wide, "0 0 0", "unknown work_limit 0 0 0 0 0")
        self.assertEqual(self.check(wide), "unknown check_limit 0\n")
        self.assertEqual(self.worker("oracle", "1\n" + self.tight), "matched 16777216\n")

    def test_invalid_bindings(self):
        header, caller, leaf, probe, commit = self.diamond.splitlines(keepends=True)
        for invalid in (
            header + caller + leaf.replace("(body ", f"(body (use back {ROOT}) ") + probe + commit,
            header + caller + leaf + probe + commit.replace("(call step ", f"(use back {ROOT}) (call step "),
            self.diamond.replace("(body ", f"(body (use absent @{1:032d}) ", 1),
            self.diamond.replace("(use write ", "(use test "),
            self.diamond.replace("(use write ", "(use sent "),
        ):
            self.assertEqual(self.check(invalid), "invalid declaration 0\n")
        for call in ("(call write size count)", "(call write size sent none)", "(call unknown size sent count)"):
            invalid = self.diamond.replace("(call write size sent count)", call)
            self.assertEqual(self.check(invalid), "invalid expression 403\n")

    def test_unique_answer(self):
        header, caller, leaf, probe, commit = self.diamond.splitlines(keepends=True)
        swapped = self.diamond.replace("(some (add sent count)))))\n", "(some (add count sent)))))\n")
        broken = header + caller + body(leaf, "none") + probe + commit
        aliases = self.diamond.replace(f"(use write {COMMIT})", f"(use write {PROBE})")
        public = plan("shared").replace(f"(use step {LEAF}) (call step", f"(use step {ROOT}) (call step")
        warm = self.session(self.diamond, swapped, broken, self.tight, aliases, public)
        self.assertEqual(warm, """\
established 8421376 25264128
established exact 8421376 25264128
refuted ensure 0 0 0 1827 2131 2829056
refuted call_require 0 0 1 1803 2146 5592320
established exact 8421376 25264128
established exact 8421376 33619968
""")
        self.row(1, ROOT, f"binds={PROBE},{COMMIT} ")
        self.row(1, LEAF, f"callers={PROBE},{COMMIT} ")
        self.row(2, PROBE, "check=reuse ")
        self.row(2, COMMIT, "check=reuse ")
        self.row(2, ROOT, "check=reuse-helper-contract ")
        self.row(5, ROOT, f"binds={PROBE} ")
        self.row(5, COMMIT, "callers=- ")
        self.row(6, ROOT, f"callers={PROBE} ")
        self.replay(3, swapped, broken)
        self.replay(4, swapped, self.tight)

    def test_open_answer(self):
        # Both intermediates must be rechecked if the contract allows a changed answer.
        moved = reverse_definitions(self.open)
        same = self.open.replace("(add sent count)", "(add count sent)")
        warm = self.session(self.open, moved, self.different, same)
        self.assertEqual(warm, """\
established 8421376 25264128
established exact 8421376 25264128
refuted result 0 0 0 1280 0 2829056
established exact 8421376 25264128
""")
        self.row(2, ROOT, f"binds={COMMIT},{PROBE} callers=- reused=both check=reuse ")
        self.row(2, LEAF, f"callers={COMMIT},{PROBE} reused=both check=reuse ")
        for name in (PROBE, COMMIT):
            self.row(4, name, "reused=both check=check-helper-dependency ")
        self.row(4, ROOT, "reused=both check=compare-answers ")
        self.replay(3, moved, self.different)

    def test_reordered_bindings(self):
        renamed = self.open.replace(f"(use test {PROBE}) (use write {COMMIT})",
                                    f"(use save {COMMIT}) (use unused {LEAF}) (use ask {PROBE})")
        for old, new in (("call test", "call ask"), ("call write", "call save"), ("step", "move"),
                         ("size", "max_bytes"), ("sent", "cursor"), ("count", "length")):
            renamed = renamed.replace(old, new)
        renamed = reverse_definitions(renamed)
        warm = self.session(self.open, renamed, self.different, self.open)
        self.assertEqual(warm, """\
established 8421376 25264128
established exact 8421376 25264128
refuted result 0 0 0 1426 0 2829056
established exact 8421376 25264128
""")
        self.row(2, ROOT, f"binds={COMMIT},{PROBE},{LEAF} callers=- reused=none check=reuse ")
        self.row(2, LEAF, f"callers={COMMIT},{PROBE} reused=none check=reuse ")
        for name in (COMMIT, PROBE):
            self.row(2, name, f"binds={LEAF} callers={ROOT} reused=none check=reuse ")
        self.row(4, ROOT, f"binds={PROBE},{COMMIT} callers=- reused=none check=reuse ")
        self.replay(2, self.open, renamed)
        self.replay(3, renamed, self.different)

    def test_swapped_targets(self):
        header, caller, _, probe, commit = self.open.splitlines(keepends=True)
        caller = caller.partition("(if (eq (call test ")[0] + (
            "(if (eq (call test size sent count) (some 0)) (call write size sent count) none)))\n")
        choice = header + caller + body(probe, "(some 0)") + body(commit, "(some sent)")
        exchange = choice.replace(f"(use test {PROBE}) (use write {COMMIT})",
                                  f"(use write {PROBE}) (use test {COMMIT})")
        one = choice.replace("(some 0)", "(some 1)", 1)
        another = choice.replace("(some sent)", "(some count)")
        warm = self.session(choice, exchange, one, another)
        self.assertEqual(warm, """\
established 8421376 16842752
refuted result 1 1 0 923 0 8355840
refuted result 0 0 0 923 0 8421376
refuted result 0 0 1 923 0 8388480
""")
        for request, edit in enumerate((exchange, one, another), 2):
            self.replay(request, choice, edit)


if __name__ == "__main__":
    main()

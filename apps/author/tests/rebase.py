#!/usr/bin/env python3
"""Reconcile whole parts and check each candidate against the latest program."""

import re
import sys
import unittest

sys.dont_write_bytecode = True
from support import AUTHOR, AuthorTest, BUG, PLANNER, PLANS, ROOT

EDIT_A = "(set plan_write (body (call step size sent count)))"
EDIT_B = """(set advance (contract (in (size u8) (sent u8) (count u8)) (out (option u8))
  (require (and (le sent size) (le count (sub size sent))))
  (ensure (eq result (some (add sent count))))))
  (set advance (body (some (add sent count))))"""
REPAIR = "(replace plan_write (when (eq (sum sent count) size)) (expect (some size)))"
FIX = """(set plan_write (contract (in (size u8) (sent u8) (count u8)) (out (option u8))
   (require (le sent size))
   (ensure (eq result (if (le (sum sent count) size) (some (add sent count)) none)))))"""
A = PLANS / "a.apace"
B = PLANS / "b.apace"
SHARED = PLANS / "shared.apace"
PRECONDITION = "precondition for input (0, 0, 1)"


def rename(source):
    return source.read_text().replace("(label plan_write)", "(label renamed)").replace(
        "(label advance)", "(label plan_write)")


class Rebase(AuthorTest):
    def issue(self, src, grant, repair=""):
        self.src = src
        self.rev = self.snapshot(src)
        task = f"(task move (base {self.rev}) (mode develop) {grant} (preserve exports) {repair})\n"
        self.task = self.author("issue", src, data=task).strip()

    def check(self, edit, head, message, expected=None):
        change = f"(change {self.rev} (task {self.task}) {edit})\n"
        result = self.invoke(AUTHOR, "rebase", self.src, head, self.task, data=change,
                             status=1 if expected is None else 0)
        log = result.stderr.decode()
        self.assertIn(message, log)
        self.assertEqual(result.stdout, b"" if expected is None else expected.read_bytes())
        return log

    def test_reconcile(self):
        self.issue(PLANNER, "(write plan_write body)")
        self.check(EDIT_A, PLANNER, "established exact", A)
        self.check(EDIT_A, A, "unchanged", A)
        self.assertIn("5592320 inputs fail.", self.check(EDIT_A, B, PRECONDITION))
        self.check(EDIT_A, BUG, "Conflict. This part changed")
        # Keep the head's newly weaker guarantee when applying a body-only edit.
        weaker = re.sub(r"\(ensure \(eq result .* \(body", "(ensure true)) (body", A.read_text(), count=1)
        self.check(EDIT_A, ROOT / "verification/tests/weaker.apace", "established exact", self.save("weaker", weaker))

    def test_rebound_target(self):
        self.issue(PLANNER, "(write plan_write body)")
        moved = self.save("moved", rename(PLANNER))
        expected = self.save("expected", rename(A))
        readable = self.save("readable", self.author("format", moved))
        self.check(EDIT_A, readable, "established exact", expected)
        self.check(EDIT_A, expected, "unchanged", expected)
        rebound = self.save("rebound", PLANNER.read_text().replace("(export plan_write)", "(export other)"))
        self.check(EDIT_A, rebound, "Conflict. The export changed")
        # Explicit no-op edits still count for scope and conflict detection.
        noop = "(set plan_write (body (if (gt count (sub size sent)) none (call step size sent count))))"
        self.check(noop, A, "Conflict. This part changed")
        self.check("(set advance (label advance))", PLANNER, "outside the issued task scope")
        self.src = self.save("stale", "\n" + PLANNER.read_text())
        self.check(EDIT_A, A, "Stale snapshot")

    def test_stricter_precondition(self):
        self.issue(PLANNER, "(write advance contract body)")
        self.check(EDIT_B, PLANNER, "established exact", B)
        self.check(EDIT_B, A, PRECONDITION)
        self.check(EDIT_B, SHARED, PRECONDITION)
        missing = self.save("missing", PLANNER.read_text().replace("@5437a6b4c7da4297a4812cd11e503825",
                                                                    "@6437a6b4c7da4297a4812cd11e503825"))
        self.check(EDIT_B, missing, "Conflict. The target was removed")

    def test_preserve_unrelated_additions(self):
        self.issue(PLANNER, "(write plan_write label body)")
        label = "(set plan_write (label update))"
        edit = f"{label} {EDIT_A}"
        rows = SHARED.read_text().replace("(label plan_write)", "(label update)").splitlines(keepends=True)
        backwards = self.save("backwards", rows[0] + "".join(sorted(rows[1:], reverse=True)))
        named = A.read_text().replace("(label plan_write)", "(label update)")
        expected = self.save("expected", named + "".join(rows[-2:]))
        self.check(edit, backwards, "established exact", expected)
        self.check(edit, expected, "unchanged", expected)
        self.check(label, A, "established exact", self.save("label", named))

    def test_repair_uses_original_contract(self):
        self.issue(BUG, "(write plan_write contract body)", REPAIR)
        bad = "(set plan_write (body (if (ge count (sub size sent)) none (call step size sent count))))"
        self.check(bad, BUG, "expected some(0) but got none")
        edit = f"{FIX} {EDIT_A}"
        expected = self.save("expected", rename(A))
        self.check(edit, self.save("moved", rename(BUG)), "established repair 32896 0 32896", expected)
        padded = self.save("padded", BUG.read_text() + " " * 32100)
        self.assertNotIn("Conflict", self.check(edit, padded, "unknown"))
        self.assertEqual(self.check(edit, expected, "unchanged", expected).strip(), "unchanged")

        # A change to the helper can alter behavior even with unchanged exports.
        opened = ROOT / "verification/tests/open.apace"
        self.issue(opened, "(write plan_write contract body)", REPAIR)
        rows = opened.read_text().splitlines(keepends=True)
        rows[2] = re.sub(r"\(body .*", "(body none))", rows[2])
        self.check(edit, self.save("other", "".join(rows)), "starting behavior")


if __name__ == "__main__":
    unittest.main()

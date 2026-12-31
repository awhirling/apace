#!/usr/bin/env python3
"""Check reconciliation with new callers, conflicts and all-or-nothing output."""

import unittest

from support import HERE, Scenario


SOURCE = HERE / "impact.apace"
REWRITE = "(set low_bits (body (rem n 16)))"
RENAME = "(set low_bits (label nibble))"
NEW_CALLER = """(add (fn extra (export)
    (contract (in (x u8)) (out u8) (require true) (ensure true))
    (body (use short low_bits) (call short x)))) (set low_bits (label enabled))"""


class Reconciliation(Scenario):
    def setUp(self):
        super().setUp()
        self.base = self.snapshot(SOURCE, "low_bits")
        self.proposed = self.edit("proposed", REWRITE)
        self.changed = self.edit("changed", "(set low_bits (body (band n 31)))")
        self.rename = self.edit("rename", RENAME)

    def edit(self, name, edits):
        return self.change(SOURCE, self.base, edits, name)

    def conflict(self, head, draft, message):
        self.reject(message, "reconcile", SOURCE, head, draft)

    def test_rename(self):
        both = self.edit("both", RENAME + " " + REWRITE)
        self.assertEqual(self.author("reconcile", SOURCE, self.rename, self.proposed), both.read_text())
        self.assertIn("Original proposal.  4 established", self.log)
        self.assertIn("Combined draft.  4 established", self.log)
        self.assertEqual(self.author("reconcile", SOURCE, self.proposed, "-", input=self.rename.read_bytes()),
                         both.read_text())
        self.assertEqual(self.author("reconcile", SOURCE, "-", self.proposed, input=both.read_bytes()),
                         both.read_text())
        self.assertIn("No definition changes.", self.log)
        self.conflict(self.changed, self.proposed, "Conflict in low_bits @205505bee55b2e52c782e54d7bf383bb")
        self.conflict(self.changed, self.changed, "Answers changed  128")
        self.assertIn("Original proposal.  Cannot establish preservation.", self.log)

    def test_recheck_at_head(self):
        # Inlining the old definition works at the base. At the new width this
        # changes the answers for two functions despite disjoint write sets.
        edit = "(set selected (body (gt (band n 15) 0)))"
        inline = self.edit("inline", edit)
        self.conflict(self.changed, inline, "Combined draft.  Cannot establish preservation.")
        self.assertIn("Original proposal.  2 established", self.log)
        self.assertIn("Answers changed  8", self.log)
        self.assertIn("Example  (16, true)  true -> false", self.log)
        request = f"(task inline (base {self.base}) (mode develop) (write selected body) (preserve exports))\n"
        task = self.author("issue", SOURCE, input=request).strip()
        proposal = f"(change {self.base} (task {task}) {edit})\n"
        self.assertEqual(self.author("verify", SOURCE, task, input=proposal), inline.read_text())
        self.reject("Current head.", "rebase", SOURCE, self.changed, task, input=proposal)
        self.assertIn("Answers changed  8", self.log)

    def test_new_callers(self):
        # Include aliases, duplicate labels and callers beyond the scalar profile.
        more = self.edit("more", NEW_CALLER)
        combined = self.author("reconcile", "-", more, self.proposed, input=SOURCE.read_bytes())
        self.assertIn("Combined draft.  5 established", self.log)
        self.assertIn("(label extra)", combined)
        self.assertIn("(body (rem n 16))", combined)
        small = self.edit("small", """(add (fn other (export)
            (contract (in (x u8)) (out (array u8 1)) (require true) (ensure true))
            (body (put (bytes 1 "") 0 (call low_bits x)))))""")
        self.author("reconcile", SOURCE, small, self.proposed)
        self.assertIn("Combined draft.  5 established", self.log)
        outside = self.edit("outside", """(add (fn other (export)
            (contract (in (x u8)) (out (array u8 1024)) (require true) (ensure true))
            (body (fill u8 1024 (call low_bits x)))))""")
        self.conflict(outside, self.proposed, "other  dependent  unknown")
        self.conflict(self.rename, outside, "New definition.")

    def test_records_contracts_and_invalid_targets(self):
        record = self.edit("record", "(add (type extra (shape (record (x u8)))))")
        draft = self.change(record, self.snapshot(record, "low_bits"), REWRITE)
        self.assertEqual(self.author("reconcile", record, record, draft), draft.read_text())
        narrow = self.edit("narrow", "(set low_bits (contract (in (n u8)) (out u8) (require (le n 15)) (ensure true)))")
        self.conflict(self.rename, narrow, "Original proposal.  Cannot establish preservation.")
        contract = "(set low_bits (contract (in (x u8)) (out u8) (require true) (ensure true)))"
        renamed = self.edit("contract", contract + " (set low_bits (body (band x 15)))")
        wider = self.edit("newparam", contract + " (set low_bits (body (band x 31)))")
        self.conflict(wider, renamed, "The same part was edited differently.")
        bad = self.edit("bad", "(set unused (body true))")
        self.conflict(bad, self.proposed, "Cannot compile")
        lines = self.author("canon", SOURCE).splitlines(keepends=True)
        removed = self.write("removed", "".join(line for line in lines if " (label odd) " not in line))
        simple = self.edit("simple", "(set odd (label last_bit))")
        self.conflict(removed, simple, "The target was removed")

    def test_compilation_counts(self):
        more = self.edit("more", NEW_CALLER)
        self.install_probe("compiler", """
with (work / "count").open("a") as output:
    print("check", file=output)
os.execv(native, [native])
""")

        def count(expected, head, draft):
            log = self.write("count", "")
            result = self.author("reconcile", SOURCE, head, draft)
            self.assertEqual(log.read_text().splitlines(), ["check"] * expected)
            self.assertIn("Original proposal.", self.log)
            self.assertIn("Combined draft.", self.log)
            return result

        # Only identical contents qualify for reuse.
        head = self.write("head", SOURCE.read_text())
        count(1, head, SOURCE)
        self.assertEqual(count(2, head, self.proposed), self.proposed.read_text())
        head.write_bytes(more.read_bytes())
        count(4, head, self.proposed)
        self.assertIn("Combined draft.  5 established", self.log)


if __name__ == "__main__":
    unittest.main()

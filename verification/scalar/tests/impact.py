#!/usr/bin/env python3
"""Select changes and reverse dependencies by stable ID."""

import unittest

from callers import callers
from support import HERE, REVERSE, ROOT, Scenario


SOURCE = HERE / "impact.apace"
WIDER = "(set low_bits (body (band n 31)))"


class Impact(Scenario):
    def setUp(self):
        super().setUp()
        self.base = self.snapshot(SOURCE, "low_bits")

    def edit(self, edits, name="draft"):
        return self.change(SOURCE, self.base, edits, name)

    def impact(self, base, draft, established, refuted, unknown, preserved=None):
        args = ["--preserve"] if preserved is not None else []
        report = self.report("impact", *args, base, draft, code=int(refuted + unknown != 0),
                             established=established, refuted=refuted, unknown=unknown)
        if preserved is not None:
            self.assertEqual(report["preserved"], preserved)
        return report["definitions"]

    @staticmethod
    def named(rows, label):
        return next(row for row in rows if row["label"] == label)

    def test_changed_results(self):
        draft = self.edit(WIDER)
        raw = self.author("impact", SOURCE, draft, "--json", code=1)
        self.assertIn('"established":1,"refuted":3,"unknown":0,"definitions":[', raw)
        self.assertIn('"input":[16, true],"before":false,"after":true', raw)
        self.assertIn('"returned":128,', raw)
        self.assertIn('"returned":8,', raw)
        self.assertNotRegex(raw, r'"label":"(unused|main)"')
        self.assertEqual(self.author("impact", "-", draft, "--json", code=1, input=SOURCE.read_bytes()), raw)
        self.assertEqual(self.author("impact", SOURCE, "-", "--json", code=1, input=draft.read_bytes()), raw)
        text = self.author("impact", SOURCE, draft, code=1)
        self.assertIn("Answers changed  128", text)
        self.assertIn("Example  (16, true)  false -> true", text)

        # A removed call on the new side still counts as a dependency on the old side.
        draft = self.edit(WIDER + " (set selected (body (gt (band n 15) 0)))")
        rows = self.impact(SOURCE, draft, 3, 1, 0)
        self.assertEqual(self.named(rows, "selected")["role"], "edited")
        self.assertEqual(self.named(rows, "enabled")["role"], "dependent")
        draft = self.edit("(set low_bits (label mask)) (set low_bits (body (rem n 16)))")
        self.assertEqual(self.named(self.impact(SOURCE, draft, 4, 0, 0), "mask")["role"], "edited")
        draft.write_text(self.author("canon", SOURCE))
        self.assertEqual(self.impact(SOURCE, draft, 0, 0, 0), [])

    def test_failed_helper(self):
        broken = self.edit("(set low_bits (body (add n 1)))")
        for side, base, draft in [("draft", SOURCE, broken), ("base", broken, SOURCE)]:
            raw = self.author("impact", base, draft, "--json", code=1)
            self.assertIn('"established":0,"refuted":1,"unknown":3,"definitions":[', raw)
            self.assertIn('"reason":"body_fault"', raw)
            self.assertIn('"input":[255]', raw)
            self.assertIn(f'"reason":"helper","side":"{side}"', raw)
            for caller in ("enabled", "selected", "odd"):
                single = self.author("scalar", base, caller, draft, "--json", code=1)
                self.assertIn('"result":' + single.rstrip("\n") + "}", raw)

    def test_extraction(self):
        extracted = self.edit("""
            (add (fn helper (export) (contract (in (x u8)) (out u8) (require true) (ensure true))
              (body (band x 15))))
            (set low_bits (body (call helper n)))""", "extracted")
        rows = self.impact(SOURCE, extracted, 4, 0, 1)
        self.assertEqual(self.named(rows, "helper")["result"]["reason"], "new_definition")
        rows = self.impact(SOURCE, extracted, 2, 0, 0, preserved=3)
        self.assertEqual(self.named(rows, "helper")["role"], "extracted")
        rows = self.impact(extracted, SOURCE, 4, 0, 1)
        self.assertEqual(self.named(rows, "helper")["result"]["reason"], "removed_definition")

        # Checking only a helper's call site could hide faults outside the caller's range.
        fault = self.edit("""
            (add (fn helper (export) (contract (in (x u8)) (out u8) (require true) (ensure true))
              (body (if (le x 15) x (add x 1)))))
            (set low_bits (body (call helper (band n 15))))""")
        raw = self.author("impact", "--preserve", SOURCE, fault, "--json", code=1)
        self.assertIn('"reason":"body_fault"', raw)
        self.assertIn('"input":[255]', raw)
        unused = self.edit("""(add (fn unused_helper (export)
            (contract (in (x u8)) (out u8) (require true) (ensure true)) (body x)))""")
        self.assertIn('"reason":"new_definition"',
                      self.author("impact", "--preserve", SOURCE, unused, "--json", code=1))

        # Duplicate labels preserve ID references. Retargeting the same alias does not.
        renamed = self.edit("(set low_bits (label odd))")
        rows = self.impact(SOURCE, renamed, 0, 0, 0, preserved=4)
        self.assertIn("label", [d["result"].get("basis") for d in rows])
        merged = self.author("reconcile", "--preserve", SOURCE, renamed, extracted)
        self.assertIn("(label helper)", merged)
        self.assertEqual(merged.count("(label odd)"), 2)
        collision = self.write("collision", extracted.read_text().replace("(label helper)", "(label conflict)"))
        self.reject("New helper ID already in use", "reconcile", "--preserve", SOURCE, collision, extracted)
        changed = self.edit("(set selected (label odd)) (set selected (body (use mask unused) (gt (call mask n) 0)))")
        raw = self.author("impact", "--preserve", SOURCE, changed, "--json", code=1)
        self.assertIn('"reason":"returned"', raw)
        self.assertIn('"input":[128],"before":false,"after":true', raw)

    def test_reserved_import_and_records(self):
        # ID 1 is only reserved together with the complete system import.
        mask = self.write("mask", callers(4))
        equivalent = self.write("equivalent", callers(4, "equivalent"))
        self.impact(mask, equivalent, 1, 0, 0, preserved=3)
        process = self.write("process", REVERSE.read_text() + (ROOT / "compiler/process/import.apace").read_text())
        self.assertIn('"reason":"process"',
                      self.author("impact", "--preserve", process, process, "--json", code=1))
        table = ROOT / "compiler/fixtures/table.apace"
        draft = self.change(table, self.snapshot(table, "entry"), "(set entry (label cell))")
        raw = self.author("impact", table, draft, "--json", code=1)
        self.assertIn('"reason":"record"', raw)
        for name in ("find", "main"):
            self.assertIn(f'"label":"{name}","role":"dependent"', raw)
        self.report("impact", SOURCE, "compiler/fixtures/cycle.apace", code=1, reason="invalid_program")
        self.assertEqual(self.author("impact", "-", "-", code=2), "")


if __name__ == "__main__":
    unittest.main()

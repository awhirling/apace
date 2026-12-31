#!/usr/bin/env python3
"""Verify and run a refactor in the complete inspector after a concurrent rename."""

import unittest

from support import ROOT, Scenario


class Inspector(Scenario):
    def setUp(self):
        super().setUp()
        self.src = self.write("base", self.command("apps/inspect/build.py", "--source").stdout.decode())
        self.base = self.snapshot(self.src, "fits")

    def issue(self, write, **options):
        request = f"(task inspect (base {self.base}) (mode develop) (write {write}) (preserve exports))\n"
        return self.author("issue", self.src, input=request, **options).strip()

    def proposal(self, task, edits):
        return f"(change {self.base} (task {task}) {edits})\n"

    def test_refactor(self):
        rename = "(set fits (label range_fits))"
        rewrite = "(set fits (body (and (le size used) (le offset (sub used size)))))"
        head = self.change(self.src, self.base, rename, "head")
        draft = self.change(self.src, self.base, rewrite)
        expected = self.change(self.src, self.base, rename + " " + rewrite, "expected")

        # Strict verification still reports incomplete caller validity.
        self.report("impact", self.src, draft, code=1, established=1, refuted=0, unknown=6)
        self.report("impact", "--preserve", self.src, draft, preserved=6, established=1,
                    refuted=0, unknown=0)
        self.assertEqual(self.author("reconcile", "--preserve", self.src, head, draft),
                         expected.read_text())

        task = self.issue("fits body")
        self.assertIn("Scalar baseline", self.log)
        self.assertIn("write", self.author("focus", self.src, "fits", task))
        proposal = self.proposal(task, rewrite)
        self.assertEqual(self.author("propose", self.src, task, input=proposal), draft.read_text())
        self.report("diff", self.src, "--task", task, input=proposal, task=task,
                    scope="authorized", decision="established", preserved=6,
                    established=1, refuted=0, unknown=0)
        self.assertEqual(self.author("verify", self.src, task, input=proposal), draft.read_text())
        self.reject("Stale snapshot", "verify", head, task, input=proposal)
        combined = self.author("rebase", self.src, head, task, input=proposal)
        self.assertEqual(combined, expected.read_text())
        self.assertIn("Current head.", self.log)

        executable = self.work / "inspect"
        self.author("build", self.write("combined", combined), executable)
        fixtures = ROOT / "apps/inspect/tests"
        elf = (ROOT / "bootstrap/seed/0/expander.elf").read_bytes()
        self.assertEqual(self.command(executable, input=elf).stdout, (fixtures / "expander.txt").read_bytes())
        apx = bytes.fromhex((ROOT / "docs/fixtures/reverse.apx.hex").read_text())
        self.assertEqual(self.command(executable, input=apx).stdout, (fixtures / "apx/reverse.txt").read_bytes())

        # Both versions satisfy their own specifications. The changed answer at
        # the exact end of the file must still block the entire merge.
        broken = """(set fits (contract (in (used u32) (offset u32) (size u32)) (out bool) (require true)
                      (ensure (eq result (and (gt used offset) (le size (sub used offset)))))))
                    (set fits (body (and (gt used offset) (le size (sub used offset)))))"""
        changed = self.change(self.src, self.base, broken, "broken")
        self.reject("Conflict", "rebase", self.src, changed, task, input=proposal)
        self.reject("outside", "verify", self.src, task, input=self.proposal(task, broken))
        task = self.issue("fits contract body")
        proposal = self.proposal(task, broken)
        self.reject("(0, 0, 0)", "verify", self.src, task, input=proposal)
        answer_count = "Answers changed  4,294,967,296"
        self.reject(answer_count, "rebase", self.src, head, task, input=proposal)
        result = self.author("diff", self.src, "--task", task, "--json", input=proposal, code=1)
        self.assertIn('"decision":"refuted"', result)
        self.assertIn('"input":[0, 0, 0],"before":true,"after":false', result)
        self.reject(answer_count, "reconcile", "--preserve", self.src, head, changed)
        self.assertNotIn("dependent  preserved", self.log)

    def test_display_only_change(self):
        self.assertEqual(self.issue("validate body", code=1), "")
        self.assertIn("No verdict", self.log)
        task = self.issue("validate label")
        proposal = self.proposal(task, "(set validate (label validate_segments))")
        self.assertIn("(label validate_segments)", self.author("verify", self.src, task, input=proposal))
        self.assertIn("0 established, 0 refuted, 0 unknown", self.log)


if __name__ == "__main__":
    unittest.main()

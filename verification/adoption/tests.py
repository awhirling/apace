#!/usr/bin/env python3
"""Exercise adoption and replay against private task records."""

from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
import unittest

VERIFY = Path(__file__).resolve().parents[1]
TOOL = VERIFY.parent / "apps/author/apace-author"
PLANS = VERIFY / "fixtures"
CASES = VERIFY / "tests"
BUG = CASES / "changed.apace"
REVIEWED = PLANS / "a.apace"
BASE = PLANS / "base.apace"
ADMIT = "(le sent size)"
ANSWER = "(if (le (sum sent count) size) (some (add sent count)) none)"
PROMISE = f"(eq result {ANSWER})"
STEP = "(call step size sent count)"
GUARD = f"(if (gt count (sub size sent)) none {STEP})"
REPAIR = "(replace plan_write (when (eq (sum sent count) size)) (expect (some size)))"


class Adoption(unittest.TestCase):
    def setUp(self):
        private = TemporaryDirectory(prefix="apace-adoption-tests.")
        self.addCleanup(private.cleanup)
        self.work = Path(private.name).resolve()
        self.tasks = self.work / "issuer records"
        self.env = dict(os.environ, APACE_TASK_DIR=str(self.tasks))

    def author(self, *args, data=b"", status=0, env=None):
        result = subprocess.run([TOOL, *args], input=data, capture_output=True, env=env or self.env)
        self.assertEqual(result.returncode, status, (args, result.stderr))
        return result

    def reject(self, reason, *args, **kwargs):
        result = self.author(*args, status=1, **kwargs)
        self.assertEqual(result.stdout, b"")
        self.assertIn(reason.encode(), result.stderr)

    def issue(self, base, rules="", request=None):
        self.base = base
        self.rev = self.author("list", base).stdout.split()[1].decode()
        task = (f"(task repair (base {self.rev}) (mode develop) "
                f"(write plan_write contract body) (preserve exports) {rules})\n")
        extra = ["--request", request] if request else []
        self.task = self.author("issue", base, *extra, data=task.encode()).stdout.decode().strip()
        return self.task

    def proposal(self, admit=ADMIT, promise=PROMISE, body=STEP, extra=""):
        return (f"(change {self.rev} (task {self.task})\n"
                f"  (set plan_write (contract (in (size u8) (sent u8) (count u8)) (out (option u8)) "
                f"(require {admit}) (ensure {promise})))\n"
                f"  (set plan_write (body {body})) {extra})\n").encode()

    def report(self, reviewed, status=0):
        return self.author("diff", self.base, reviewed, "--json", status=status).stdout

    def report_id(self, reviewed):
        return json.loads(self.report(reviewed))["report"]

    def adopt(self, reviewed):
        report = self.report_id(reviewed)
        self.approval = self.author("adopt", self.base, reviewed, self.task, report).stdout.decode().strip()

    def verify(self, expected, data):
        result = self.author("verify", self.base, self.task, "--adopt", self.approval, data=data)
        self.assertIn(f"established adoption {self.approval}".encode(), result.stderr.splitlines())
        self.assertEqual(result.stdout, expected.read_bytes())

    def disallow(self, reason, data, **kwargs):
        self.reject(reason, "verify", self.base, self.task, "--adopt", self.approval, data=data, **kwargs)

    def variant(self, name, source):
        path = self.work / name
        path.write_text(source)
        return path

    def test_concurrent_decisions_and_rewrites(self):
        task = self.issue(BUG)
        fix = self.proposal()
        report = self.report(REVIEWED)
        self.assertEqual(json.loads(report)["changed"], 32896)
        key = json.loads(report)["report"]
        self.reject("refuted result", "verify", BUG, task, data=fix)
        self.reject("Expected an adoption ID", "verify", BUG, task, "--adopt", key, data=fix)

        # Two issuers recording the same decision must publish only one complete record.
        with ThreadPoolExecutor(max_workers=1) as pool:
            first = pool.submit(self.author, "adopt", BUG, REVIEWED, task, key)
            second = self.author("adopt", BUG, "-", task, key, data=REVIEWED.read_bytes())
            self.assertEqual(first.result().stdout, second.stdout)
        self.approval = second.stdout.decode().strip()
        _, evidence, reviewed = (self.tasks / self.approval).read_bytes().split(b"\n", 2)
        self.assertEqual(evidence + b"\n", report)
        self.assertEqual(reviewed, REVIEWED.read_bytes())
        self.reject("refuted result", "verify", BUG, task, data=fix)
        self.verify(REVIEWED, fix)
        self.verify(BASE, self.proposal(body=GUARD))

        # The implementation must match the approved outcome everywhere.
        for size, sent, count in ((6, 6, 0), (6, 3, 2)):
            skip = f"(and (eq size {size}) (and (eq sent {sent}) (eq count {count})))"
            proposed = self.proposal(ADMIT, f"(eq result (if {skip} none {ANSWER}))", f"(if {skip} none {STEP})")
            self.disallow(f"refuted result {size} {sent} {count}", proposed)
        self.disallow("refuted allowed", self.proposal(promise="true"))
        self.disallow("refuted domain", self.proposal("true", PROMISE, f"(if (gt sent size) none {STEP})"))
        self.disallow("refuted ensure", self.proposal(body="none"))
        self.disallow("outside the issued task", self.proposal(extra="(set advance (label advance))"))
        self.disallow("mismatched task", fix.replace(task.encode(), b"tbad"))

    def test_scope_and_eligibility(self):
        task = self.issue(BUG)
        key = self.report_id(REVIEWED)
        src = REVIEWED.read_text()
        renamed = self.variant("renamed", src.replace("(label advance)", "(label helper)"))
        replaced = self.variant("replaced", src.replace("@5437", "@6437"))
        interface = self.variant("interface", src.replace("(export plan_write)", "(export changed)"))
        for name, reason in (
            (renamed, "outside the issued task"), (replaced, "same definition IDs"),
            (BUG, "no behavioral change"), (CASES / "restricted.apace", "drops admitted inputs"),
        ):
            self.reject(reason, "adopt", BUG, name, task, self.report_id(name))
        for name in (interface, PLANS / "ab.apace", CASES / "partial.apace"):
            self.reject("complete comparison", "adopt", BUG, name, task, key)
        costly = self.variant("costly", src.replace(ADMIT, "(not " * 200 + ADMIT + ")" * 200, 1))
        incomplete = json.loads(self.report(costly, status=1))
        self.assertEqual(incomplete["coverage"], "partial")
        self.reject("complete comparison", "adopt", BUG, costly, task, incomplete["report"])
        explicit = self.issue(BUG, REPAIR)
        self.reject("without replace or extend", "adopt", BUG, REVIEWED, explicit, key)

    def test_changed_evidence(self):
        task = self.issue(BUG)
        self.adopt(REVIEWED)
        saved = self.tasks / self.approval
        fix = self.proposal()
        noted = self.issue(BUG, request=self.variant("request", REPAIR + "\n"))
        self.reject("comparison has changed", "verify", BUG, noted, "--adopt", self.approval, data=fix)
        self.task = task
        key = self.report_id(REVIEWED)
        self.reject("does not match", "adopt", BUG, BASE, task, key)
        stale = self.variant("stale", BUG.read_text() + "\n")
        self.reject("comparison has changed", "verify", stale, task, "--adopt", self.approval, data=fix)

        # A different executable with identical behavior must still require review.
        original = Path(self.env.get("APACE_AUTHOR_BUILD") or TOOL.parent / ".build").resolve()
        alternate = self.work / "alternate"
        alternate.mkdir()
        shutil.copy(original / "author", alternate)
        checker = alternate / "check"
        checker.write_text('#!/usr/bin/env python3\nimport os\np = os.environ["ORIGINAL_CHECKER"]\nos.execv(p, [p])\n')
        checker.chmod(0o700)
        env = dict(self.env, APACE_AUTHOR_BUILD=str(alternate), ORIGINAL_CHECKER=str(original / "check"))
        self.disallow("comparison has changed", fix, env=env)
        record = saved.read_bytes()
        saved.unlink()
        self.disallow("Unknown adoption", fix)
        saved.write_bytes(record.replace(b'"changed":32896', b'"changed":1'))
        self.disallow("stored adoption has changed", fix)
        self.reject("Cannot store", "adopt", BUG, REVIEWED, task, key)
        saved.write_bytes(record)
        with (self.tasks / task).open("ab") as f:
            f.write(b"altered request\n")
        self.disallow("stored task has changed", fix)

    def test_extended_domain_and_weaker_guarantee(self):
        extended = PLANS / "extended.apace"
        self.issue(BUG, request=self.variant("request", REPAIR + "\n"))
        self.adopt(extended)
        self.verify(extended, self.proposal("true", PROMISE, f"(if (gt sent size) none {STEP})"))
        self.disallow("refuted domain", self.proposal())
        weaker = CASES / "weaker.apace"
        self.issue(BASE)
        self.adopt(weaker)
        self.verify(weaker, self.proposal(ADMIT, "true", GUARD))
        self.disallow("refuted allowed", self.proposal(body=GUARD))


if __name__ == "__main__":
    os.umask(0o077)
    os.environ["LC_ALL"] = "C"
    unittest.main()

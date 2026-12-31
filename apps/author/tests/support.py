"""Run authoring tools in the checkout with private task and output directories."""

import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[3]
AUTHOR = ROOT / "apps/author/apace-author"
REVERSE = ROOT / "docs/fixtures/reverse.apace"
FLIP = ROOT / "apps/author/tests/flip.draft"
PLANS = ROOT / "verification/fixtures"
PLANNER = PLANS / "base.apace"
BUG = ROOT / "verification/tests/changed.apace"


def revision(report):
    return report.splitlines()[0].split()[1]


class AuthorTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="apace-author-tests.")
        self.addCleanup(tmp.cleanup)
        self.work = Path(tmp.name).resolve()
        self.tasks = self.work / "tasks"
        self.env = dict(os.environ, LC_ALL="C", APACE_TASK_DIR=str(self.tasks))

    def save(self, name, contents):
        path = self.work / name
        path.write_bytes(contents.encode() if isinstance(contents, str) else contents)
        return path

    def invoke(self, *args, data=b"", status=0):
        if isinstance(data, str):
            data = data.encode()
        result = subprocess.run(args, cwd=ROOT, input=data, capture_output=True, env=self.env)
        self.assertEqual(result.returncode, status,
                         f"{args}\n{result.stderr.decode(errors='replace')}")
        return result

    def author(self, *args, data=b"", status=0):
        return self.invoke(AUTHOR, *args, data=data, status=status).stdout.decode()

    def reject(self, reason, *args, data=b"", status=1):
        result = self.invoke(AUTHOR, *args, data=data, status=status)
        self.assertEqual(result.stdout, b"")
        error = result.stderr.decode()
        self.assertIn(reason, error)
        return error

    def snapshot(self, path):
        return revision(self.author("list", path))

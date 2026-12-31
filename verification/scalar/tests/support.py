"""Run each authoring scenario in a private directory against the selected build."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
AUTHOR = ROOT / "apps/author/apace-author"
REVERSE = ROOT / "docs/fixtures/reverse.apace"
INSPECTOR = ROOT / "apps/inspect/inspect.apace"
READER = ROOT / "apps/author/author.apace"
CHECKER = HERE.parent / "checker.apace"


class Scenario(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory(prefix="apace-scalar-test.")
        self.addCleanup(directory.cleanup)
        self.work = Path(directory.name).resolve()
        self.env = dict(os.environ, LC_ALL="C", APACE_TASK_DIR=str(self.work / "tasks"))

    def write(self, name, text):
        path = self.work / name
        path.write_text(text)
        return path

    def command(self, *argv, input=b"", code=0):
        if isinstance(input, str):
            input = input.encode()
        result = subprocess.run(argv, input=input, capture_output=True, env=self.env, cwd=ROOT)
        self.assertEqual(result.returncode, code,
                         f"{argv!r}\n{result.stdout!r}\n{result.stderr!r}")
        return result

    def author(self, *args, **options):
        result = self.command(AUTHOR, *args, **options)
        self.log = result.stderr.decode()
        return result.stdout.decode()

    def reject(self, message, *args, **options):
        self.assertEqual(self.author(*args, code=1, **options), "")
        self.assertIn(message, self.log)

    def snapshot(self, src, label):
        return self.author("focus", src, label).splitlines()[0].split()[1]

    def change(self, src, base, edits, name="draft"):
        return self.write(name, self.author("change", src, input=f"(change {base} {edits})\n"))

    def fields(self, report, **expected):
        for key, value in expected.items():
            self.assertEqual(report[key], value, f"{key} in {report}")

    def report(self, *args, code=0, input="", **expected):
        raw = self.author(*args, "--json", input=input, code=code)
        self.assertEqual(raw.count("\n"), 1, raw)
        report = json.loads(raw)
        self.fields(report, **expected)
        return report

    def scalar(self, *args, status="established", **expected):
        return self.report("scalar", *args, status=status, code=int(status != "established"),
                           **expected)

    def refuted(self, reason, *args, **expected):
        return self.scalar(*args, status="refuted", reason=reason, **expected)

    def unknown(self, reason, *args, **expected):
        return self.scalar(*args, status="unknown", reason=reason, **expected)

    def apple_bootstrap_source(self):
        source = self.command("compiler/macos/build.py", "assemble", "--draft").stdout
        return self.write("mac.apace", source.decode())

    def native(self, src):
        executable = self.work / (src.name + ".exe")
        self.author("build", src, executable)
        return self.command(executable).stdout

    def install_probe(self, worker, body):
        """Override a single worker, leaving the user's installation untouched."""
        build = ROOT / self.env.get("APACE_AUTHOR_BUILD", AUTHOR.parent / ".build")
        probe = self.work / "probe"
        probe.mkdir()
        for tool in ("compiler", "author", "scalar"):
            shutil.copy(build / tool, self.work / "native" if tool == worker else probe / tool)
        path = probe / worker
        path.write_text("""#!/usr/bin/env python3
import os
from pathlib import Path
import sys

work = Path(os.environ["PROBE_DIR"])
native = work / "native"
""" + body)
        path.chmod(0o700)
        self.env.update(APACE_AUTHOR_BUILD=str(probe), PROBE_DIR=str(self.work))

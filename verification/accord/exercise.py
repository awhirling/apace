"""Helpers for isolated Accord integration exercises."""
import os
from pathlib import Path
import subprocess


if not __debug__:
    raise SystemExit("Run the Accord exercises with Python assertions enabled.")


ROOT = Path(__file__).resolve().parents[2]
AUTHOR = ROOT / "apps/author/apace-author"
DEMO = Path(__file__).with_name("demo.py").resolve()


def run(*args, data=b"", status=0, env=None):
    if isinstance(data, str):
        data = data.encode()
    result = subprocess.run(args, input=data, capture_output=True, env=env)
    if result.returncode != status:
        raise AssertionError(f"Expected status {status} from {args}, got {result.returncode}\n"
                             + result.stderr.decode(errors="replace"))
    return result


def output(*args, **kwargs):
    return run(*args, **kwargs).stdout


def key(*args, **kwargs):
    return output(*args, **kwargs).decode("ascii").rstrip("\n")


def reject(reason, *args, data=b"", env=None):
    if isinstance(data, str):
        data = data.encode()
    result = subprocess.run(args, input=data, capture_output=True, env=env)
    if (not result.returncode or result.stdout or not result.stderr
            or reason.encode() not in result.stderr):
        raise AssertionError(f"Expected a refusal containing {reason!r} from {args}\n"
                             + result.stderr.decode(errors="replace"))


class Project:
    def __init__(self, work):
        os.umask(0o077)
        os.environ["LC_ALL"] = "C"
        self.ac = os.environ["ACCORD"]
        self.store = work / "project store"
        self.tree = work / "tree"
        self.tasks = work / "task records"
        self.store.mkdir()
        self.tree.mkdir()
        os.environ["APACE_TASK_DIR"] = str(self.tasks)
        self.project = key(self.ac, "id")
        self.author = key(self.ac, "id")

    def head(self):
        return key(self.ac, "head", self.store, self.project)

    def checkpoint(self, snapshot, parent):
        return [self.ac, "checkpoint", self.store, self.project, snapshot, "--parent", parent,
                "--author", self.author, "--event", key(self.ac, "id")]

    def resolve(self, revision):
        return key(self.ac, "resolve", self.store, self.project, revision)

    def probe(self, work, code):
        path = work / "probe"
        path.write_text("#!/usr/bin/env python3\nimport os, sys\n" + code
                        + "\nos.execv(os.environ['real'], [os.environ['real'], *sys.argv[1:]])\n")
        path.chmod(0o700)
        return dict(os.environ, ACCORD=str(path), real=self.ac)

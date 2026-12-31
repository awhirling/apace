"""Shared process and diagnostic checks for the collection tests."""

import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory


TESTS = Path(__file__).resolve().parent


def invoke(*command, status=0, stdin=None, env=None):
    result = subprocess.run(
        [str(arg) for arg in command], input=stdin, env=env,
        stdout=subprocess.PIPE, stderr=subprocess.PIPE,
    )
    if result.returncode != status:
        raise AssertionError(
            f"{result.args} returned {result.returncode}, expected {status}\n"
            f"stdout={result.stdout!r}\nstderr={result.stderr!r}"
        )
    return result


class Cases:
    def __init__(self, compiler, work):
        self.compiler = compiler
        self.work = work
        self.source = work / "input.apace"

    def init(self, draft):
        self.source.write_bytes(invoke(self.compiler, "--init", draft).stdout)

    def program(self, body, definitions=""):
        draft = self.work / "case.draft"
        draft.write_text(f"""(apace 0)
{definitions}
(fn test (export run)
  (contract (in (src (array u8 0)) (used u32))
    (out (pair u8 (pair (array u8 0) u32))) (require true) (ensure true))
  (body (pair (if {body} 0 1) (pair src used))))
""")
        self.init(draft)

    def check(self, bound, *, budget=None):
        if budget is None:
            budget = bound
        result = invoke(self.compiler, "--heap-bytes", budget, "--check", self.source)
        if result.stdout != b"Compiled successfully.\n":
            raise AssertionError(result.stdout)
        if f"Vector storage bound: {bound} bytes".encode() not in result.stderr:
            raise AssertionError(f"Expected {bound} bytes, got {result.stderr!r}")

    def reject(self, budget, reason):
        result = invoke(
            self.compiler, "--check", "--heap-bytes", budget, self.source, status=1
        )
        if result.stdout or reason.encode() not in result.stderr:
            raise AssertionError(
                f"Expected rejection containing {reason!r}\n"
                f"stdout={result.stdout!r}\nstderr={result.stderr!r}"
            )

    def build(self, name, *options):
        image = self.work / name
        invoke(self.compiler, *options, self.source, image)
        return image

    def run(self, budget, name, expected=b""):
        image = self.build(name, "--canonical", "--heap-bytes", budget)
        result = invoke(image)
        if result.stdout != expected:
            raise AssertionError(f"{name} wrote {result.stdout!r}, expected {expected!r}")

    def fault(self, budget, status):
        image = self.build("fault", "--heap-bytes", budget)
        result = invoke(image, status=status)
        if result.stdout or result.stderr:
            raise AssertionError(f"Unexpected output during fault: {result}")
        image.unlink()


def run_suite(suite):
    if len(sys.argv) != 2:
        raise SystemExit(f"Usage: {sys.argv[0]} PATH_TO_APACE_PROCESS")
    os.umask(0o077)
    os.environ["LC_ALL"] = "C"
    with TemporaryDirectory(prefix="apace-vectors.") as work:
        suite(Cases(Path(sys.argv[1]).resolve(), Path(work)))

"""Helpers for the write planner's binary requests and line-oriented verdicts."""

import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest

TESTS = Path(__file__).resolve().parent
PLANS = TESTS.parent / "fixtures"
SESSION = TESTS.parent / "session.py"
ROOT = "@027378efb0544b6e8ab934f4ae56f098"
LEAF = "@5437a6b4c7da4297a4812cd11e503825"
PROBE = "@691ad62c5d3443c9b9c36a6100fe62ae"
LAST = "@8042fded96374985bd73544ddcd82be5"


def plan(name):
    return (PLANS / f"{name}.apace").read_text()


def case(name):
    return (TESTS / f"{name}.apace").read_text()


def costly(source):
    return source.replace("(le sent size)", "(not " * 200 + "(le sent size)" + ")" * 200, 1)


def reverse_definitions(source):
    header, *definitions = source.splitlines(keepends=True)
    return header + "".join(reversed(definitions))


class Planner(unittest.TestCase):
    maxDiff = None

    def worker(self, tool, data):
        reply = subprocess.check_output([self.tools / tool], input=data.encode("ascii"))
        return reply.decode("ascii")

    def check(self, *sources):
        return self.worker("check", "".join(sources))

    def evaluate(self, source, args, expected):
        self.assertEqual(self.worker("evaluate", args + "\n" + source), expected + "\n")

    def session(self, *sources, graph=True, interactive=False):
        with TemporaryDirectory() as directory:
            paths = []
            for i, source in enumerate(sources):
                path = Path(directory) / str(i)
                path.write_bytes(source.encode("ascii"))
                paths.append(str(path))
            command = [SESSION, self.tools]
            if graph:
                command.append("--graph")
            if not interactive:
                command.extend(paths)
            requests = b"".join(os.fsencode(p) + b"\n" for p in paths) if interactive else b""
            result = subprocess.run(command, input=requests, capture_output=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.trace = result.stderr.decode("ascii")
            output = result.stdout.decode("ascii")
            self.replies = output.splitlines(keepends=True)
            return output

    def row(self, request, name, expected):
        prefix = f"graph request={request} id={name} "
        matches = [line for line in self.trace.splitlines() if line.startswith(prefix)]
        self.assertEqual(len(matches), 1, self.trace)
        self.assertIn(expected, matches[0])

    def replay(self, request, *sources):
        self.assertEqual(self.replies[request - 1], self.check(*sources))


def main():
    if len(sys.argv) != 2:
        sys.exit(f"Usage: {sys.argv[0]} WORKER_DIRECTORY")
    os.umask(0o077)
    os.environ["LC_ALL"] = "C"
    Planner.tools = Path(sys.argv.pop()).resolve()
    unittest.main()

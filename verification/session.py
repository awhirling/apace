#!/usr/bin/env python3
"""Keep one checked head and its native graph index for this session."""

import argparse
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

INDEX_SIZE = 14336
LIMIT = 32766
PUBLIC = ("reuse", "reuse-helper-contract", "check-body", "check-helper-dependency",
          "compare-contract", "compare-answers", "check-failed-helper")
HELPER = ("absent", "reuse", "check-new", "check-contract", "check-body",
          "derive-from-contract", "check-helper-dependency", "multiple")
PARTS = ("none", "contract", "body", "both")


def describe_graph(index, request):
    """Report edges and decisions from the native index in declaration order."""
    graph = index[2048:4096]
    count, public = graph[:2]
    if not 1 <= public <= count <= 31:
        raise ValueError("Invalid graph header.")
    rows = [graph[i * 64:(i + 1) * 64] for i in range(1, count + 1)]
    ids = ["@" + row[8:40].decode("ascii") for row in rows]

    def members(bits):
        mask = int.from_bytes(bits, "little")
        return ",".join(name for i, name in enumerate(ids, 1) if mask & (1 << i)) or "-"

    for i, row in enumerate(rows, 1):
        checks = PUBLIC if i == public else HELPER
        print(f"graph request={request} id={ids[i-1]}"
              f" at={int.from_bytes(row[40:42], 'little')}"
              f" contract={int.from_bytes(row[42:44], 'little')}"
              f" body={int.from_bytes(row[44:46], 'little')}"
              f" binds={members(row[46:50])} callers={members(row[:4])}"
              f" reused={PARTS[row[52]]} check={checks[row[53]]}"
              f" admitted={int.from_bytes(row[4:8], 'little')}", file=sys.stderr)


class Session:
    def __init__(self, tools, work, graph):
        self.checker = shutil.copy(tools / "check", work)
        self.index = work / "index"
        self.graph = graph
        self.head = self.request = 0
        self.source = b""

    def trace(self, message):
        print(f"request={self.request} head={self.head} {message}", file=sys.stderr)

    def check(self, data):
        result = subprocess.run([self.checker], input=data, stdout=subprocess.PIPE, check=True)
        verdict, newline, index = result.stdout.partition(b"\n")
        if not newline:
            raise ValueError("Missing checker verdict.")
        return verdict.decode("ascii"), index

    def save_index(self, index):
        if len(index) != INDEX_SIZE:
            raise ValueError("Invalid index length.")
        self.index.write_bytes(index)
        self.digest = hashlib.sha256(index).digest()

    def load_index(self):
        if self.index.is_file():
            with self.index.open("rb") as f:
                data = f.read(INDEX_SIZE + 1)
            if hashlib.sha256(data).digest() == self.digest:
                return data
        # Only the frozen source is trusted. Its original path may have changed.
        self.trace("index=rebuild")
        verdict, data = self.check(b"\0\0" + self.source)
        if verdict != self.decision:
            raise ValueError("The head could not be reproduced.")
        self.save_index(data)
        return data

    def consider(self, filename):
        self.request += 1
        with open(filename, "rb") as f:
            edit = f.read(LIMIT + 1)
        index = self.load_index() if self.head else b""
        if len(self.source) + len(edit) > LIMIT:
            self.trace("input=too-large")
            return f"unknown input_limit {LIMIT}"
        reply, index = self.check(b"\0" + self.source + b"\0" + index + edit)

        # Conditional decisions certify a comparison with this head only.
        trace = "validation" if self.head else "cold"
        failure = ("invalid ", "refuted ", "unknown ")
        if self.head and reply.startswith("if "):
            _, public, helper, reply = reply.split(" ", 3)
            if not re.fullmatch("[0-6]", public) or not re.fullmatch("[0-7]", helper):
                raise ValueError("Invalid reuse decision.")
            trace = f"public={PUBLIC[int(public)]} helper={HELPER[int(helper)]}"
            accepted = reply.startswith("established exact ") and public != "6"
            if not accepted and not reply.startswith(("refuted ", "unknown ")):
                raise ValueError("Invalid comparison verdict.")
        elif not reply.startswith(failure) and (self.head or not reply.startswith("established ")):
            raise ValueError("Invalid checker verdict.")
        self.trace(trace)
        if reply.startswith("established "):
            verdict = reply.replace("established exact ", "established ", 1) if self.head else reply
            if not re.fullmatch(r"established [1-9][0-9]* [0-9]+", verdict):
                raise ValueError("Invalid domain counts.")
            self.save_index(index)
            self.decision = verdict
            self.source = edit
            self.head = self.request
            if self.graph:
                describe_graph(index, self.request)
        return reply


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tools", type=Path, help="directory containing check")
    parser.add_argument("--graph", action="store_true")
    parser.add_argument("files", nargs="*")
    args = parser.parse_intermixed_args()
    os.umask(0o077)
    with tempfile.TemporaryDirectory(prefix="apace-session.") as directory:
        session = Session(args.tools, Path(directory), args.graph)
        paths = args.files or (line.rstrip("\n") for line in sys.stdin)
        for path in paths:
            try:
                print(session.consider(path), flush=True)
            except (ValueError, IndexError, OSError, subprocess.CalledProcessError) as error:
                sys.exit(f"Request {session.request} failed. {error}")


if __name__ == "__main__":
    main()

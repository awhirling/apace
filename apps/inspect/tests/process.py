#!/usr/bin/env python3
"""Compare the file-mode inspector with the bounded stream build."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile

from checks import compare, equal, invoke
from fixtures import LIMIT, ROOT, fixture, section_table, service
from json_report import reports


def run(work, tools):
    build = ROOT / "apps/inspect/build.py"
    inspector = work / "apace-inspect"
    stream = work / "stream"
    subprocess.run([build, stream], check=True)
    subprocess.run([build, "--process", tools, inspector], check=True)
    source = subprocess.check_output([build, "--process", tools, "--source"])
    (work / "program").write_bytes(source)
    lib = tools / "lib"
    result = subprocess.check_output([lib / "apace-author", "canon", work / "program"],
                                     env=dict(os.environ, APACE_AUTHOR_BUILD=str(lib)))
    equal(result, source, "canonical process source")

    def inspect(*args, **kwargs):
        return invoke(inspector, *args, cwd=work, **kwargs)

    def image(path, status, expected=None):
        data = (work / path).read_bytes()
        reference = invoke(stream, data=data)
        equal(reference.returncode, status, f"stream inspector on {path}")
        if expected is not None:
            equal(reference.stdout, expected, f"fixture rows for {path}")
        for result in (inspect(data=data), inspect("-", data=data), inspect(path, close=0)):
            compare(result, status, reference.stdout, reference.stderr, f"{path} via {result.args}")

    reverse = fixture("reverse.hex")
    (work / "file with spaces").write_bytes(reverse)
    image("file with spaces", 0)
    image(ROOT / "bootstrap/seed/0/expander.elf", 0)
    image(inspector, 0)
    for row in ("reverse", "service/writer"):
        (work / "-").write_bytes(fixture(row + ".apx.hex"))
        image("./-", 0)
    (work / "empty").touch()
    image("empty", 1)
    (work / "short").write_bytes(b"APX")
    image("short", 1)

    table, rows, _ = service(1024, 1024)
    (work / "table").write_bytes(table)
    image("table", 0, rows)
    # Split the pipe in the middle of an input word.
    with subprocess.Popen([inspector, "-"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE) as child:
        child.stdin.write(table[:131])
        child.stdin.flush()
        out, err = child.communicate(table[131:], timeout=60)
        compare(subprocess.CompletedProcess(child.args, child.returncode, out, err), out=rows)
    table, rows, _ = section_table(1024, 1024)
    (work / "table").write_bytes(table)
    image("./table", 0, rows)
    (work / "truncated").write_bytes(table[:8191])
    image("./truncated", 1)

    for size in (8191, 8192, 8193, LIMIT):
        full = reverse.ljust(size, b"\0")
        (work / "full").write_bytes(full)
        image("full", 0)
    full += b"x"
    (work / "full").write_bytes(full)
    compare(inspect(data=full), 64)
    compare(inspect("-", data=full), 64)
    compare(inspect("full"), 64, err=b"The file exceeds 16 MiB.\n")
    compare(inspect("full", "other"), 64, err=b"Usage: apace-inspect [--json] [FILE|-]\n")

    # A read failure must produce no partial report. A failed write is an I/O error.
    compare(inspect(close=0), 65)
    compare(inspect("file with spaces", close=1), 65)
    (work / "link").symlink_to("file with spaces")
    os.mkfifo(work / "pipe")
    for path in (work, "link", "pipe", "missing", "", "/dev/null"):
        compare(inspect(path, data=reverse), 65, err=b"Could not read a regular file.\n")
    print("File, stdin, multi-block reports and inspector I/O checks passed.")
    reports(inspector)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("tools", type=Path)
    args = parser.parse_args()
    if not os.access(args.tools / "apace-process", os.X_OK):
        parser.error("Expected a process tools directory")
    os.umask(0o077)
    os.environ["LC_ALL"] = "C"
    with tempfile.TemporaryDirectory(prefix="inspect-files.") as directory:
        run(Path(directory).resolve(), args.tools.resolve())

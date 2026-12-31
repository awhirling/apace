#!/usr/bin/env python3
"""Exercise the CLI, then the ELF functions through their Apace test entry."""
import os
from pathlib import Path
import platform
import subprocess
import sys
import tempfile

from checks import compare, invoke
from fixtures import LIMIT, ROOT, fixture


APP = ROOT / "apps/inspect"
SUITE = APP / "tests"
AUTHOR_DIR = ROOT / "apps/author"


def run(work):
    workers = Path(os.environ.get("APACE_AUTHOR_BUILD") or AUTHOR_DIR / ".build")
    author = workers / "apace-author"
    if not author.is_file():
        author = AUTHOR_DIR / "apace-author"
    inspector = work / "inspect"
    subprocess.run([APP / "build.py", inspector], check=True)

    def check(data, status=0, out=b"", err=b""):
        compare(invoke(inspector, data=data), status, out, err,
                f"input {data[:8]!r} ({len(data)} bytes)")

    reverse = fixture("reverse.hex")
    expected = (SUITE / "reverse.txt").read_bytes()
    check(reverse, out=expected)
    check((ROOT / "bootstrap/seed/0/expander.elf").read_bytes(), out=(SUITE / "expander.txt").read_bytes())
    check(reverse[:1740], 1, err=b"Invalid or unsupported ELF64 input\n")
    full = reverse.ljust(LIMIT, b"\0")
    check(full, out=expected)
    check(full + b"x", 64)
    # Verify dispatch and both kinds of rejection in the combined command.
    for image in ("reverse", "service/writer"):
        summary = SUITE / "apx" / (Path(image).name + ".txt")
        check(fixture(image + ".apx.hex"), out=summary.read_bytes())
    check(b"APX", 1, err=b"Invalid APX image\n")
    check(b"APX\0\2\0\0\0", 1, err=b"Unsupported APX image\n")

    # A standalone APX reader also receives prefixes too short to identify.
    subprocess.run([author, "build", APP / "apx.apace", work / "apx"], check=True)
    subprocess.run([sys.executable, SUITE / "apx/run.py", work / "apx"], check=True)
    subprocess.run([sys.executable, SUITE / "macho/run.py", inspector], check=True)
    if (platform.system(), platform.machine()) == ("Darwin", "arm64"):
        compiler = workers / "compiler"
        obj = work / "words.o"
        obj.write_bytes(subprocess.check_output([compiler], input=(ROOT / "compiler/fixtures/words.apace").read_bytes()))
        subprocess.run([sys.executable, SUITE / "macho/native.py", inspector, obj, inspector, compiler], check=True)

    # Give the Apace test its own entry. The author sorts the combined stream.
    source = (APP / "inspect.apace").read_bytes().replace(b"(export run)", b"(export)")
    (work / "test.apace").write_bytes(source + (SUITE / "reverse.apace").read_bytes())
    subprocess.run([author, "build", work / "test.apace", work / "test"], check=True)
    compare(invoke(work / "test", data=reverse))
    print("Inspector tests passed.")


if __name__ == "__main__":
    os.umask(0o077)
    os.environ["LC_ALL"] = "C"
    with tempfile.TemporaryDirectory(prefix="apace-inspect.") as directory:
        run(Path(directory).resolve())

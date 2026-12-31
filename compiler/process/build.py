#!/usr/bin/env python3
"""Build a self-contained native process toolchain with C2."""
from pathlib import Path
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from apps.toolchain import Builder, configure, new_directory


def build(compiler, out):
    with tempfile.TemporaryDirectory(prefix='apace-process.') as work:
        tools = Builder(compiler, Path(work))
        tools.author(full=False)
        tools.process_kit(out)


if __name__ == '__main__':
    configure()
    if len(sys.argv) != 3:
        sys.exit('Usage: compiler/process/build.py COMPILER_C NEW_DIRECTORY')
    new_directory(sys.argv[2], lambda out: build(sys.argv[1], out))

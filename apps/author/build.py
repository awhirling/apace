#!/usr/bin/env python3
"""Build the author and verification commands in this checkout."""
import os
from pathlib import Path
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from apps.toolchain import AUTHOR, Builder, ROOT, configure


def build(compiler):
    workers = Path(os.environ.get('APACE_AUTHOR_BUILD', AUTHOR / '.build')).absolute()
    with tempfile.TemporaryDirectory(prefix='apace-author.') as work:
        tools = Builder(compiler, Path(work))
        tools.author(full=True)
        tools.install_author(ROOT, workers)
    print(f"Built {AUTHOR / 'apace-author'}")


if __name__ == '__main__':
    configure()
    if len(sys.argv) != 2:
        sys.exit('Usage: apps/author/build.py COMPILER_C')
    build(sys.argv[1])

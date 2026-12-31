#!/usr/bin/env python3
"""Make the four native commands movable as one private directory."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from apps.toolchain import Builder, ROOT, configure, new_directory


def install(compiler, out):
    lib = out / 'lib'
    bin_dir = out / 'bin'
    bin_dir.mkdir()
    workers = lib / 'apps/author/.build'
    with tempfile.TemporaryDirectory(prefix='apace-tools.') as work:
        tools = Builder(compiler, Path(work))
        tools.author(full=True)
        tools.install_author(lib, workers)
        tools.process_kit(lib / 'process')
    env = dict(os.environ, APACE_AUTHOR_BUILD=str(workers))
    subprocess.run([sys.executable, ROOT / 'compiler/apx/build.py', lib / 'apx'],
                   env=env, check=True)
    subprocess.run([sys.executable, ROOT / 'apps/inspect/build.py', '--process',
                    lib / 'process', bin_dir / 'apace-inspect'], env=env, check=True)
    for name, folder in [('author', 'apps/author'), ('process', 'process'), ('apx', 'apx')]:
        command = 'apace-' + name
        (bin_dir / command).symlink_to(Path('../lib') / folder / command)
    shutil.copy(ROOT / 'license.md', out)
    print(out)


if __name__ == '__main__':
    configure()
    if len(sys.argv) != 3 or not sys.argv[2]:
        sys.exit('Usage: apps/build.py COMPILER_C NEW_DIRECTORY')
    try:
        new_directory(sys.argv[2], lambda out: install(sys.argv[1], out))
    except OSError as error:
        sys.exit(str(error))
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)

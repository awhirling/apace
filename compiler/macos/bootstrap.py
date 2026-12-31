#!/usr/bin/env python3
"""First Apple silicon build using a local Python-equipped Linux amd64 image."""

import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from host_tools import HOST, ROOT, SEED, manifest_entries, note, require, run_test


def build_path(*args):
    command = [sys.executable, '-B', *args]
    return Path(subprocess.check_output(command, cwd=ROOT, text=True).rstrip('\n'))


def cross_build():
    """Inside the isolated Linux container, export only source and object files."""
    require(HOST == 'Linux-x86_64', 'Run the cross build on Linux x86-64.')
    b2 = build_path('compiler/build.py') / 'compiler/b2'
    cross = build_path('compiler/macos/build.py', 'cross', b2)
    for name in ('mac.apace', 'mac0.o', '*.cross.o'):
        for obj in cross.glob(name):
            shutil.copyfile(obj, Path('/result') / obj.name)


def copy_inputs(dest):
    # The full checkout, git metadata and locally built tools stay off the mounts.
    files = {'compiler/build.py', 'compiler/macos/build.py', 'compiler/macos/bootstrap.py',
             'apps/inspect/inspect.apace'}
    for manifest in (SEED / 'sha256sums', ROOT / 'compiler/sha256sums', ROOT / 'compiler/macos/sha256sums'):
        files.add(str(manifest.relative_to(ROOT)))
        files.update(name for digest, name in manifest_entries(manifest))
    for name in files:
        target = dest / name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ROOT / name, target)


def main(image):
    require(HOST == 'Darwin-arm64', 'Run this first build on Apple silicon.')
    require(shutil.which('docker'), 'Docker is required for this build route.')
    with tempfile.TemporaryDirectory(prefix='apace-first.') as work:
        src, out = Path(work) / 'input', Path(work) / 'output'
        out.mkdir()
        copy_inputs(src)
        subprocess.run([
            'docker', 'run', '--rm', '--pull=never', '--platform', 'linux/amd64', '--network', 'none',
            '--read-only', '--tmpfs', '/tmp:exec,nosuid,size=512m', '-v', f'{src}:/src:ro',
            '-v', f'{out}:/result', '-w', '/src', '--entrypoint', 'python3', image,
            '-I', '-B', 'compiler/macos/bootstrap.py', '--cross',
        ], stdout=sys.stderr, check=True)
        native = build_path('compiler/macos/build.py', 'bootstrap', out)
        run_test('compiler/macos/tests/run.py', native / 'mac2')
        print(native)


if __name__ == '__main__':
    os.umask(0o077)
    if sys.argv[1:] == ['--cross']:
        cross_build()
    elif len(sys.argv) != 2 or not sys.argv[1] or sys.argv[1].startswith('-'):
        note('Usage: compiler/macos/bootstrap.py LOCAL_LINUX_IMAGE')
        sys.exit(2)
    else:
        main(sys.argv[1])

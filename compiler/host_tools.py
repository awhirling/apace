"""Host operations shared by the bootstrap and native compiler checks."""

import hashlib
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parent.parent
SEED = ROOT / 'bootstrap/seed/0'
HOST = f'{platform.system()}-{platform.machine()}'
B2_HASH = 'bb7180d6dc02129755a7c3c33efa33866e2980cc4febbe9d73f5ed85484bd874'
FIXTURES = [ROOT / f'{name}.apace' for name in (
    'docs/fixtures/reverse', 'docs/fixtures/staged', 'bootstrap/fixtures/bump',
    'bootstrap/fixtures/rotate', 'compiler/fixtures/reordered', 'compiler/fixtures/words',
    'compiler/fixtures/reads', 'compiler/fixtures/borrow', 'compiler/fixtures/faults',
    'compiler/fixtures/options', 'compiler/fixtures/table', 'compiler/fixtures/records',
    'bootstrap/planner', 'bootstrap/expander', 'compiler/b', 'apps/inspect/inspect',
)]


def require(ok, reason):
    if not ok:
        raise SystemExit(reason)


def note(message):
    print(message, file=sys.stderr, flush=True)


def verify_digest(path, expected):
    actual = hashlib.sha256(Path(path).read_bytes()).hexdigest()
    require(actual == expected, f'Wrong digest for {path}. Expected {expected}, got {actual}.')


def manifest_entries(path):
    for record in path.read_text('ascii').splitlines():
        digest, sep, name = record.partition('  ')
        require(sep and name and not Path(name).is_absolute() and '..' not in Path(name).parts,
                f'Invalid path in {path}.')
        yield digest, name


def verify_manifest(path, base=ROOT, log=None):
    for digest, name in manifest_entries(path):
        verify_digest(base / name, digest)
        if log is not None:
            print(f'{name}: OK', file=log)


def verify_inputs():
    verify_manifest(ROOT / 'compiler/macos/sha256sums')
    verify_manifest(ROOT / 'compiler/sha256sums')
    verify_manifest(SEED / 'sha256sums')


def compare(left, right):
    require(left.read_bytes() == right.read_bytes(), f'Files differ: {left} and {right}')


def copy_b2(source, work):
    path = work / 'b2'
    shutil.copyfile(source, path)
    verify_digest(path, B2_HASH)
    path.chmod(0o700)
    return path


def compile_image(compiler, source, output):
    """A failed producer must never supply input to the next stage."""
    with Path(source).open('rb') as src, Path(output).open('wb') as dst:
        result = subprocess.run([compiler], stdin=src, stdout=dst, stderr=subprocess.PIPE)
    require(result.returncode == 0 and not result.stderr and Path(output).stat().st_size,
            f'{compiler} failed on {source} (status {result.returncode}, '
            f'diagnostic {result.stderr.hex() or "none"}).')


def link_mac(exe):
    subprocess.run(['xcrun', 'clang', '-arch', 'arm64', '-mmacosx-version-min=11.0',
                    '-Wl,-adhoc_codesign', f'{exe}.o', '-o', exe], check=True)
    subprocess.run(['codesign', '--verify', '--strict', exe], check=True)
    arch = subprocess.check_output(['lipo', '-archs', exe]).strip()
    require(arch == b'arm64', f'Expected arm64 for {exe}.')


def run_test(script, *args):
    subprocess.run([sys.executable, '-B', ROOT / script, *args], cwd=ROOT,
                   stdout=sys.stderr, check=True)


def build_directory(prefix, build):
    """Publish the directory only after every check succeeds."""
    os.umask(0o077)
    os.environ['LC_ALL'] = 'C'
    work = Path(tempfile.mkdtemp(prefix=prefix)).absolute()
    try:
        build(work)
    except BaseException:
        shutil.rmtree(work)
        raise
    print(work)

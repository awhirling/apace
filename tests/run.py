#!/usr/bin/env python3
"""Run independent suites with a private copy of the source and native commands."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
DEFAULT = ('author', 'inspect', 'apx', 'verification', 'examples', 'conformance')
SUITES = (*DEFAULT, 'process', 'tools')


def run(script, *args):
    subprocess.run([sys.executable, '-B', script, *args], check=True)


def run_suite(suite, work, compiler):
    print(f'\nRunning {suite}', flush=True)
    if suite == 'author':
        run('apps/author/tests/run.py')
        run('apps/author/tests/rebase.py')
        run('apps/package/tests/run.py')
        run('verification/adoption/tests.py')
    elif suite == 'inspect':
        run('apps/inspect/tests/run.py')
    elif suite == 'tools':
        run('tests/tools.py', compiler)
    elif suite == 'process':
        tools = work / 'process tools'
        run('compiler/process/build.py', compiler, tools)
        run('compiler/process/tests/run.py', compiler, tools)
        run('apps/inspect/tests/process.py', tools)
        platform = 'macos' if sys.platform == 'darwin' else 'linux'
        run(f'compiler/process/{platform}/tests/run.py', tools / 'lib/compiler', compiler)
    elif suite == 'apx':
        tools = work / 'images'
        run('compiler/apx/build.py', tools)
        run('apps/inspect/build.py', tools / 'apace-inspect')
        run('compiler/apx/tests/run.py', tools)
    elif suite == 'conformance':
        run('compiler/conformance/run.py', compiler)
        run('verification/execution/run.py')
    elif suite == 'verification':
        verify = work / 'verification'
        verify.mkdir()
        shutil.copy(Path(os.environ['APACE_AUTHOR_BUILD']) / 'check', verify)
        for tool in ('evaluate', 'tests/oracle'):
            path = Path('verification') / (tool + '.apace')
            source = work / path.name
            source.write_bytes(Path('verification/core.apace').read_bytes() + path.read_bytes())
            subprocess.run(['apps/author/apace-author', 'build', source, verify / path.stem], check=True)
        run('verification/tests/run.py', verify)
        for name in ('run', 'product', 'application'):
            run(f'verification/scalar/tests/{name}.py')
        run('verification/translation/run.py')
    elif suite == 'examples':
        for case in ('trust', 'release', 'service', 'service-release', 'installer',
                     'host', 'provider', 'host-evidence', 'recovery'):
            print(f'Checking {case}', flush=True)
            run(f'docs/fixtures/{case}/check.py')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('compiler', type=Path, metavar='COMPILER_C')
    parser.add_argument('suites', nargs='*', help=', '.join(SUITES))
    args = parser.parse_args()
    if set(args.suites) - set(SUITES):
        parser.error('Choose from ' + ', '.join(SUITES))
    compiler = args.compiler.resolve(strict=True)
    os.umask(0o077)
    os.environ.update(LC_ALL='C', PYTHONDONTWRITEBYTECODE='1')
    with tempfile.TemporaryDirectory(prefix='apace-tests.') as directory:
        work = Path(directory).resolve()
        os.environ.update(APACE_AUTHOR_BUILD=str(work / 'tools'), APACE_TASK_DIR=str(work / 'tasks'),
                          TMPDIR=str(work))
        # The in-tree commands are generated executables. Build private copies
        # without replacing a working installation or reading issued tasks.
        tree = work / 'src'
        for name in ('apps', 'bootstrap', 'compiler', 'docs', 'stdlib', 'tests', 'verification'):
            shutil.copytree(ROOT / name, tree / name, symlinks=True,
                            ignore=shutil.ignore_patterns('.build', '__pycache__'))
        for name in ('license.md', 'readme.md', 'AGENTS.md'):
            shutil.copy(ROOT / name, tree)
        os.chdir(tree)
        try:
            run('apps/author/build.py', compiler)
            for suite in args.suites or DEFAULT:
                with tempfile.TemporaryDirectory(dir=work) as scratch:
                    run_suite(suite, Path(scratch), compiler)
        finally:
            os.chdir(ROOT)
    print('All requested suites passed.')


if __name__ == '__main__':
    try:
        main()
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)

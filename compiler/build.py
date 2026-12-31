#!/usr/bin/env python3
"""Recover the development seed and compiler B in an isolated Linux environment."""

import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
MANIFEST = HERE / 'sha256sums'

# Check the host helper before importing it. The checkout and this driver
# must be trusted independently, just as for the two seed inputs.
if hashlib.sha256(MANIFEST.read_bytes()).hexdigest() != '660c155f61196a850dad18d4b6760ac88faa499c03db0da5176bbf7a5125ddbf':
    sys.exit('Wrong digest for compiler/sha256sums.')
helper = hashlib.sha256((HERE / 'host_tools.py').read_bytes()).hexdigest()
if f'{helper}  compiler/host_tools.py' not in MANIFEST.read_text('ascii').splitlines():
    sys.exit('Wrong digest for compiler/host_tools.py.')

sys.path.insert(0, str(HERE))
from host_tools import (B2_HASH, FIXTURES, HOST, ROOT, SEED, compare, compile_image,
                        note, require, run_test, verify_digest, verify_manifest)


def expect(program, data, output, status=0, diagnostic=b''):
    result = subprocess.run([program], input=data, capture_output=True)
    require((result.returncode, result.stdout, result.stderr) == (status, output, diagnostic),
            f'{program} failed the byte comparison (status {result.returncode}, '
            f'diagnostic {result.stderr.hex()}).')


def check_image(image, fixture):
    require(image.read_bytes() == bytes.fromhex(fixture.read_text('ascii')),
            f'{image} differs from {fixture}.')


def rebuild_seed(work, checksums):
    note('Recovering the planner and expander')
    first, rebuilt = work / 'first', work / 'rebuilt'
    first.mkdir()
    rebuilt.mkdir()
    x, p = first / 'expander.elf', first / 'planner.elf'
    shutil.copyfile(SEED / x.name, x)
    compare(SEED / x.name, x)
    x.chmod(0o700)

    fixtures = ROOT / 'docs/fixtures'
    bootstrap = ROOT / 'bootstrap'
    reverse_plan = fixtures / 'reverse.plan'
    reverse = fixtures / 'reverse.apace'
    compile_image(x, reverse_plan, first / 'reverse')
    check_image(first / 'reverse', fixtures / 'reverse.hex')
    bad = reverse_plan.read_bytes().splitlines(keepends=True)
    bad[71] = b'ifnz 44 73\n'
    bad_plan = b''.join(bad)
    expect(x, bad_plan, b'', 1)

    compile_image(x, SEED / 'planner.plan', p)
    products = SEED / 'products.sha256'
    planner_manifest = work / 'planner.sha256'
    planner_manifest.write_bytes(products.read_bytes().splitlines(keepends=True)[0])
    verify_manifest(planner_manifest, first, checksums)
    p.chmod(0o700)
    compile_image(p, reverse, first / 'reverse.plan')
    compare(reverse_plan, first / 'reverse.plan')
    bad_source = reverse.read_bytes().replace(b'(use flip @1', b'(use flip @0')
    diagnostic = bytes.fromhex('02ea02000000000000')
    expect(p, bad_source, b'', 1, diagnostic)

    compile_image(p, bootstrap / 'planner.apace', first / 'planner.plan')
    compare(SEED / 'planner.plan', first / 'planner.plan')
    compile_image(p, bootstrap / 'expander.apace', first / 'expander.plan')
    verify_manifest(products, first, checksums)
    for tool in (p, x):
        compile_image(x, tool.with_suffix('.plan'), rebuilt / tool.name)
        compare(tool, rebuilt / tool.name)

    note('Repeating the seed checks with the rebuilt pair')
    p, x = rebuilt / p.name, rebuilt / x.name
    p.chmod(0o700)
    x.chmod(0o700)
    compile_image(p, reverse, rebuilt / 'reverse.plan')
    compare(reverse_plan, rebuilt / 'reverse.plan')
    compile_image(x, rebuilt / 'reverse.plan', rebuilt / 'reverse')
    compare(first / 'reverse', rebuilt / 'reverse')
    expect(p, bad_source, b'', 1, diagnostic)
    expect(x, bad_plan, b'', 1)
    for tool in (x, p):
        plan = tool.with_suffix('.plan')
        compile_image(p, bootstrap / f'{tool.stem}.apace', plan)
        compare(first / plan.name, plan)
        compile_image(x, plan, work / f'again-{tool.stem[0]}')
        compare(tool, work / f'again-{tool.stem[0]}')

    compile_image(p, fixtures / 'staged.apace', rebuilt / 'staged.plan')
    compare(fixtures / 'staged.plan', rebuilt / 'staged.plan')
    compile_image(x, rebuilt / 'staged.plan', rebuilt / 'staged')
    check_image(rebuilt / 'staged', bootstrap / 'fixtures/staged.hex')
    (rebuilt / 'reverse').chmod(0o700)
    (rebuilt / 'staged').chmod(0o700)
    expect(rebuilt / 'reverse', b'ab', b'ba')
    expect(rebuilt / 'staged', b'\x01"', b'"\x01')
    expect(rebuilt / 'staged', b'\x00"', b'\x00"')
    return rebuilt


def rebuild_compiler(rebuilt, b):
    note('Building compiler B and checking the self-builds')
    b.mkdir()
    source = HERE / 'b.apace'
    compile_image(rebuilt / 'planner.elf', source, b / 'b.plan')
    verify_digest(b / 'b.plan', '6f37cbee8b7005ccca76e64d0b0f01430e81fc4e90170aa3eee22661ec7369f5')
    compile_image(rebuilt / 'expander.elf', b / 'b.plan', b / 'b0')
    verify_digest(b / 'b0', 'd412db4eced0b8afbf3a83659e1da774354c925132794e1a1ad35f6e78cd111c')
    for stage in range(3):
        compiler = b / f'b{stage}'
        compiler.chmod(0o700)
        forward = b / (f'forward{stage}' if stage < 2 else 'reordered')
        compile_image(compiler, HERE / 'fixtures/reordered.apace', forward)
        if stage == 0:
            verify_digest(forward, '990ca190cd039426675e7659fe0c720d23ad189919f73958313483f5dc37f11b')
        else:
            compare(b / 'forward0', forward)
        output = b / (f'b{stage + 1}' if stage < 2 else 'again')
        compile_image(compiler, source, output)
        if stage == 0:
            verify_digest(output, B2_HASH)
        else:
            compare(compiler, output)
    (b / 'reordered').chmod(0o700)


def test_compiler(rebuilt, b):
    note('Comparing images, diagnostics and runtime behavior')
    for source in FIXTURES:
        if source.stem in ('reordered', 'b', 'inspect'):
            continue
        image = b / source.stem
        compile_image(b / 'b0', source, b / 'from0')
        compile_image(b / 'b1', source, b / 'from1')
        compile_image(b / 'b2', source, image)
        compare(b / 'from0', image)
        compare(b / 'from1', image)
        image.chmod(0o700)
    run_test('compiler/tests/diagnostics.py', b / 'b0', b / 'b1', b / 'b2')
    run_test('compiler/tests/fixtures.py', b)

    note('Reproducing both original plans and executables with B2-built tools')
    for name in ('planner', 'expander'):
        plan = b / f'{name}.plan'
        compile_image(b / 'planner', ROOT / f'bootstrap/{name}.apace', plan)
        compare(rebuilt / plan.name, plan)
    for name in ('planner', 'expander'):
        image = b / f'{name}.elf'
        compile_image(b / 'expander', b / f'{name}.plan', image)
        compare(rebuilt / image.name, image)


def main():
    if len(sys.argv) != 1:
        note('Usage: compiler/build.py')
        sys.exit(2)
    require(HOST == 'Linux-x86_64', 'Rebuild compiler B in an isolated Linux x86-64 environment.')
    os.umask(0o077)
    work = Path(tempfile.mkdtemp(prefix='apace.')).absolute()
    try:
        note('Checking the compiler and seed inputs')
        with (work / 'checksums').open('w') as log:
            verify_manifest(MANIFEST, log=log)
            verify_manifest(SEED / 'sha256sums', log=log)
            rebuilt = rebuild_seed(work, log)
        b = work / 'compiler'
        rebuild_compiler(rebuilt, b)
        test_compiler(rebuilt, b)
    except BaseException:
        note(f'Rebuild failed. Retained files in {work}')
        raise
    note(f'Verified development compiler at {b / "b2"}')
    print(work)


if __name__ == '__main__':
    main()

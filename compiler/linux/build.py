#!/usr/bin/env python3
"""Reproduce the Linux child_role experiment from a verified B2."""

from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from host_tools import (FIXTURES, HOST, ROOT, build_directory, compare, compile_image,
                        copy_b2, note, require, run_test, verify_digest, verify_manifest)

LINUX = ROOT / 'compiler/linux'


def assemble(draft=False):
    if not draft:
        verify_manifest(LINUX / 'sha256sums')
    records = (LINUX.parent / 'b.apace').read_bytes().splitlines(keepends=True)
    replacement = (LINUX / 'child.apace').read_bytes()
    key = replacement.split(maxsplit=2)[1]
    program = b''.join(replacement if line.split(maxsplit=2)[1] == key else line for line in records)
    if not draft:
        import hashlib
        expected = 'dbf4360b502b0759fce714a989130b2bda0939378861e0bb503c4ddac01e3cc9'
        require(hashlib.sha256(program).hexdigest() == expected, 'Unexpected Linux compiler source.')
    return program


def build(work, source):
    program = work / 'linux.apace'
    program.write_bytes(assemble())
    note('Checking B2 and building the Linux development compiler')
    verify_manifest(LINUX.parent / 'sha256sums')
    b2 = copy_b2(source, work)
    compiler = b2
    for stage in range(3):
        image = work / f'd{stage}'
        compile_image(compiler, program, image)
        if stage == 0:
            verify_digest(image, 'dddf00eef0540d3603fb1f146c8460e9cf19a88f281750812ceacae8cd2da27b')
        else:
            compare(compiler, image)
        image.chmod(0o700)
        compiler = image

    note('Comparing B2 and D2 images, runtime behavior and diagnostics')
    images = work / 'images'
    images.mkdir()
    for fixture in FIXTURES:
        if fixture.stem == 'inspect':
            continue
        image = images / fixture.stem
        compile_image(b2, fixture, work / 'reference')
        compile_image(compiler, fixture, image)
        compare(work / 'reference', image)
        image.chmod(0o700)
    compare(b2, images / 'b')
    run_test('compiler/tests/fixtures.py', images)
    run_test('compiler/tests/diagnostics.py', b2, compiler)
    (work / 'reference').unlink()


def main(args):
    if args in (['assemble'], ['assemble', '--draft']):
        sys.stdout.buffer.write(assemble('--draft' in args))
    elif len(args) == 2 and args[0] == 'native' and Path(args[1]).is_file():
        require(HOST == 'Linux-x86_64', 'Run native on Linux x86-64.')
        build_directory('apace-linux.', lambda work: build(work, Path(args[1]).absolute()))
    else:
        note('Usage: compiler/linux/build.py assemble [--draft] | native LINUX_B2')
        sys.exit(2)


if __name__ == '__main__':
    main(sys.argv[1:])

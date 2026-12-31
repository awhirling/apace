#!/usr/bin/env python3
"""Rebuild the Apple silicon bootstrap compiler from pinned sources."""

from pathlib import Path
import shutil
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from host_tools import (FIXTURES, HOST, ROOT, build_directory, compare, compile_image,
                        copy_b2, link_mac, note, require, run_test, verify_digest, verify_inputs)

MAC = ROOT / 'compiler/macos'
CROSS_HASH = '9ad1da1c748ea2b53fefc0f446ba01cd67c28a49d0c5a930e44b150432bdc5f2'


def assemble(output, draft=False):
    if not draft:
        verify_inputs()
    # Take only whole shared definitions from B. The Apple silicon driver
    # and front end keep their own source, including the original driver ID.
    records = (MAC.parent / 'b.apace').read_bytes().splitlines()
    shared = {b'shift_bit)', b'take_octet)', b'diagnostic)', b'array_words)', b'transfer)'}
    lines = [record for record in records[1:] if record.split(maxsplit=4)[3] in shared]
    for name in ('driver', 'frontend', 'arm64', 'macho', 'optimize', 'layout', 'memory', 'words'):
        lines.extend((MAC / f'{name}.apace').read_bytes().splitlines())
    output.write_bytes(b'\n'.join([records[0], *sorted(lines)]) + b'\n')
    if not draft:
        verify_digest(output, '9101a37a5f52a9a3dedc93a8e5d8de8949e5bd227efe48a4a19808a8d6dca99f')


def build(work, mode, source):
    program = work / 'mac.apace'
    assemble(program)
    if mode == 'cross':
        note('Building the Linux cross compiler with B2')
        b2 = copy_b2(source, work)
        first = work / 'cross'
        compile_image(b2, program, first)
        verify_digest(first, CROSS_HASH)
        first.chmod(0o700)
    elif mode == 'native':
        # An older trusted compiler can emit different instructions here.
        # The following self-build must reproduce the pinned object.
        note('Building with the supplied native compiler')
        first = work / 'start'
        compile_image(source, program, work / 'start.o')
        link_mac(first)
    else:
        # Never execute a transferred program or link a transferred fixture.
        compare(source / 'mac.apace', program)
        shutil.copyfile(source / 'mac0.o', work / 'mac0.o')

    if mode != 'bootstrap':
        compile_image(first, program, work / 'mac0.o')
    verify_digest(work / 'mac0.o', '5c17532ab805b5dec58e155b250895f45399cf30741834d9390f2ed728378776')

    if mode == 'cross':
        note('Checking diagnostics and compiling reference objects')
        run_test('compiler/tests/diagnostics.py', first)
        for fixture in FIXTURES:
            compile_image(first, fixture, work / f'{fixture.stem}.cross.o')
        first.unlink()
        b2.unlink()
        return

    note('Comparing three native compiler objects')
    compiler = work / 'mac0'
    link_mac(compiler)
    for stage in (1, 2):
        obj = work / f'mac{stage}.o'
        compile_image(compiler, program, obj)
        compare(compiler.with_suffix('.o'), obj)
        compiler = obj.with_suffix('')
        link_mac(compiler)

    note('Comparing fixture objects')
    for fixture in FIXTURES:
        obj = work / f'{fixture.stem}.o'
        compile_image(compiler, fixture, obj)
        if mode == 'bootstrap':
            compare(source / f'{fixture.stem}.cross.o', obj)
        else:
            compile_image(first, fixture, work / 'reference.o')
            compare(work / 'reference.o', obj)
    if mode == 'native':
        for name in ('start', 'start.o', 'reference.o'):
            (work / name).unlink()


def main(args):
    if args in (['assemble'], ['assemble', '--draft']):
        import tempfile
        with tempfile.TemporaryDirectory() as tmp:
            program = Path(tmp) / 'mac.apace'
            assemble(program, '--draft' in args)
            sys.stdout.buffer.write(program.read_bytes())
        return
    if len(args) != 2 or args[0] not in ('cross', 'native', 'bootstrap') or not args[1]:
        note('Usage: compiler/macos/build.py assemble [--draft] | cross LINUX_B2 | '
             'bootstrap CROSS_DIRECTORY | native MAC_COMPILER')
        sys.exit(2)
    mode, source = args[0], Path(args[1]).absolute()
    if mode == 'cross':
        require(HOST == 'Linux-x86_64', 'Run cross on Linux x86-64.')
    else:
        require(HOST == 'Darwin-arm64', f'Run {mode} on Apple silicon.')
    if mode == 'bootstrap':
        require(source.is_dir(), f'Missing cross directory {source}.')
    else:
        require(source.is_file(), f'Missing compiler {source}.')
    build_directory('apace-mac.', lambda work: build(work, mode, source))


if __name__ == '__main__':
    main(sys.argv[1:])

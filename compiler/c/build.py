#!/usr/bin/env python3
"""Build compiler C on one host, including native or cross reconstruction."""

from pathlib import Path
import shutil
import sys
import tempfile

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from host_tools import (FIXTURES, HOST, ROOT, build_directory, compare, compile_image, link_mac,
                        note, require, run_test, verify_digest, verify_inputs, verify_manifest)
from bridge import build_bridge
from macos import build as mac
from storage import storage_bytes

C = ROOT / 'compiler/c'
SOURCE_HASH = {
    'linux': '6308ec9b205e490a5cc35c8bb0b4fe473922318ebfcc1250715b8bfd22693d01',
    'macos': 'ff652765f2974f57eb4f76432a264f7dcb7008448f8aec8cbe56ddd0b93a14f0',
}


def definitions(path):
    # Formatted records begin in column one. Keep the bootstrap independent
    # of apace-author. Only whitespace and whole-record order change here.
    record = []
    for line in path.read_bytes().splitlines():
        if line.startswith(b'(') and record:
            yield b' '.join(record)
            record.clear()
        record.extend(line.split())
    if record:
        yield b' '.join(record)


def assemble(target, output, draft):
    if not draft:
        verify_manifest(C / 'sha256sums')
        verify_inputs()
    records = []
    for directory in (C, C / target):
        for path in sorted(directory.glob('*.apace')):
            records.extend(definitions(path))
    if target == 'macos':
        # C replaces some ARM64 helpers by stable ID. Reuse every other
        # whole definition, including the layout and object writer.
        local = {line.split(maxsplit=2)[1] for line in records}
        for name in ('memory', 'optimize', 'words', 'arm64', 'layout', 'macho'):
            for line in definitions(mac.MAC / f'{name}.apace'):
                if line.split(maxsplit=2)[1] not in local:
                    records.append(line)
    records.sort(key=lambda line: line.split(maxsplit=2)[1])
    output.write_bytes(b'\n'.join(records) + b'\n')
    if not draft:
        verify_digest(output, SOURCE_HASH[target])


def cross_build(work, bridge, program):
    cross = work / 'cross'
    compile_image(bridge, program, cross)
    verify_digest(cross, 'e7cb8dcddb771aa5cd4070e789c47a039dff74f0a506c11d44c7043e0ff2e12b')
    cross.chmod(0o700)
    reference = work / 'reference'
    mac.assemble(work / 'reference.apace')
    compile_image(work / 'b2', work / 'reference.apace', reference)
    verify_digest(reference, mac.CROSS_HASH)
    reference.chmod(0o700)
    compile_image(cross, program, work / 'c0.o')
    compile_image(reference, program, work / 'reference.o')
    compare(work / 'reference.o', work / 'c0.o')
    return reference


def self_build(work, program, ext, draft):
    for stage in range(3):
        compiler = work / f'c{stage}'
        obj = work / f'c{stage}{ext}'
        if stage:
            previous = work / f'c{stage - 1}'
            compile_image(previous, program, obj)
            # A compiler edit can change the first generation's output.
            if not draft or stage == 2:
                compare(previous.with_suffix(ext), obj)
        if ext:
            link_mac(compiler)
        else:
            compiler.chmod(0o700)
    return compiler


def build(work, mode, source, target):
    program = work / f'{target}.apace'
    draft = mode == 'develop'
    assemble(target, program, draft)
    ext = '.o' if target == 'macos' else ''
    reference = source
    if mode == 'bootstrap':
        compare(source / 'macos.apace', program)
        shutil.copyfile(source / 'c0.o', work / 'c0.o')
    elif HOST == 'Linux-x86_64' and not draft:
        bridge = build_bridge(source, work)
        if mode == 'cross':
            reference = cross_build(work, bridge, program)
        else:
            reference = work / 'b2'
            compile_image(bridge, program, work / 'c0')
            verify_digest(work / 'c0', 'de2a27e5eaab82e389d30070816cd5a3be98eef13d86dfc0574049e8b29ef7b0')
    else:
        compile_image(source, program, work / f'c0{ext}')
    if ext and not draft:
        verify_digest(work / 'c0.o', 'ab738288adf205c08669f577d98c75621eb9badf08bd6533427791a5d668a6cb')

    if mode == 'cross':
        compiler = work / 'cross'
        size = storage_bytes(compiler)
    else:
        note(f'Comparing C0, C1 and C2 for {target}')
        compiler = self_build(work, program, ext, draft)
        size = storage_bytes(compiler.with_suffix(ext))
    require(size <= 469762048, f'{compiler.name} exceeds the writable storage budget.')
    note(f'{compiler.name} requires {size} bytes of writable storage')
    note('Comparing diagnostics and reference programs')
    run_test('compiler/tests/diagnostics.py', compiler)
    images = work / 'images'
    images.mkdir()
    for fixture in FIXTURES:
        image = images / f'{fixture.stem}{ext}'
        compile_image(compiler, fixture, image)
        if mode == 'bootstrap':
            compare(source / 'images' / image.name, image)
        elif not draft:
            compile_image(reference, fixture, work / 'expected')
            compare(work / 'expected', image)
        if target == 'linux':
            image.chmod(0o700)
    if target == 'linux':
        if not draft:
            compare(work / 'b2', images / 'b')
        run_test('compiler/tests/fixtures.py', images)
    elif draft:
        run_test('compiler/macos/tests/run.py', compiler)
    if mode != 'cross':
        run_test('compiler/c/tests/run.py', compiler, program)
        run_test('compiler/conformance/run.py', compiler)
    (work / 'expected').unlink(missing_ok=True)


def usage():
    note('Usage: compiler/c/build.py assemble linux|macos [--draft] | native COMPILER_B | '
         'develop COMPILER_C | cross LINUX_B2 | bootstrap CROSS_DIRECTORY')
    sys.exit(2)


def main(args):
    if len(args) < 2 or not args[1]:
        usage()
    mode = args[0]
    if mode == 'assemble':
        if args[1] not in SOURCE_HASH or args[2:] not in ([], ['--draft']):
            usage()
        with tempfile.TemporaryDirectory() as tmp:
            program = Path(tmp) / 'program.apace'
            assemble(args[1], program, '--draft' in args)
            sys.stdout.buffer.write(program.read_bytes())
        return
    if len(args) != 2 or mode not in ('native', 'cross', 'bootstrap', 'develop'):
        usage()
    require(HOST in ('Linux-x86_64', 'Darwin-arm64'), 'Use Apple silicon or Linux x86-64.')
    if mode == 'cross':
        require(HOST == 'Linux-x86_64', 'Run cross on Linux x86-64.')
    if mode == 'bootstrap':
        require(HOST == 'Darwin-arm64', 'Run bootstrap on Apple silicon.')
    source = Path(args[1]).absolute()
    if not (source.is_dir() if mode == 'bootstrap' else source.is_file()):
        usage()
    target = 'linux' if HOST == 'Linux-x86_64' and mode != 'cross' else 'macos'
    build_directory('apace-c.', lambda work: build(work, mode, source, target))


if __name__ == '__main__':
    main(sys.argv[1:])

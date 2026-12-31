#!/usr/bin/env python3
"""Build the APX 0 target with Compiler C and the frozen revision 0 planner."""

import hashlib
import os
from pathlib import Path
import subprocess
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from apps.toolchain import AUTHOR, ROOT, configure, copy_files, new_directory


HERE = Path(__file__).resolve().parent
SEED = ROOT / 'bootstrap'
DIGEST = '3e6e94ada41262c78fdb07099769826f1fc6cdc550806625c78dc7c4cccfdb91'


def splice(source, start, end, replacement):
    """Replace one region, preserving the first shared form that follows it."""
    before, found, body = source.partition(start)
    if not found or end not in body:
        raise SystemExit(f'Cannot find the expander region from {start!r} to {end!r}.')
    return before + replacement + body[body.index(end):]


def expand(source):
    # A private input starts with the 16 bytes of the run ID. Plan offsets
    # include this prefix. The first instruction follows the ten trap bytes.
    source = source.replace('50331648', '50331664').replace('(u32 485)', '(u32 89)')
    source = source.replace('(body ', '(body (use stack_bytes @d741f3611435bc7d48ca71a471bcee57) '
                            '(use image_prefix @abb640de9d5c6a87b8ac09e551fc9f8a) ')
    source = source.replace('(if (gt used (u32 50331664))',
                            '(if (or (gt used (u32 50331664)) (le used (u32 16)))')
    source = source.replace('(le used delta)', '(le (sub used (u32 16)) delta)')
    source = source.replace('(at input delta)', '(at input (add delta (u32 16)))')
    source = source.replace('(first header) (u32 321)', '(add (first header) (u32 16)) (u32 74)')

    # Preserve the row budget. The Linux image reserves 470 bytes outside
    # the rows, while APX uses 74 bytes at the front and none at the end.
    source = source.replace('(u32 16777067)', '(u32 16776820)')
    source = source.replace('(let adapter ', '(let extent ')
    source = splice(source, '(let entry_call ', '(loop (walk ',
                    '(let stack (call stack_bytes input used (add (first header) (u32 16)) rows target) '
                    '(let file_size extent (if (and (gt stack (u32 0)) (le (u32 16777216) (at table target))) ')
    source = splice(source, '(let start_addr ', '(let row (sub tick',
                    '(let prefix (call image_prefix input params extent (call offset_of (at table target)) stack) '
                    '(next (pair (loop (dst (first walk)) (i (range (u32 74))) '
                    '(next (put dst i (at prefix i))) (finish dst)) '
                    '(pair (add (first header) (u32 16)) (pair (u32 0) (pair (u32 0) (u32 74))))))) ')
    source = splice(source, '(if (eq row rows) ', '(let fresh ',
                    '(if (eq row rows) (if (and (eq pc extent) (eq pos used)) '
                    '(stop (pair 0 (pair (first walk) extent))) '
                    '(stop (pair 1 (pair (fill u8 16777216 0) (u32 0))))) ')
    return source.replace('(if (eq tick rows) adapter ', '(if (eq tick rows) extent ')


def assemble():
    # Keep the frozen row decoder and instruction templates. Only the trap
    # destinations and the outer file layout differ from the ELF expander.
    for line in (SEED / 'expander.apace').read_text('ascii').splitlines(keepends=True):
        if '(label resolve) ' in line:
            line = line.replace('(add (u32 241) (mul (sub status (u32 64)) (u32 10)))',
                                '(add (u32 64) (mul (sub status (u32 67)) (u32 2)))')
            line = line.replace('(u32 301)', '(u32 70)').replace('(u32 311)', '(u32 72)')
        elif '(label expand) ' in line:
            line = expand(line)
        yield line
    yield (HERE / 'image.apace').read_text('ascii')


def install(output, image, author, workers):
    lib = output / 'lib'
    lib.mkdir()
    for name, source in [('plan', SEED / 'planner.apace'), ('expand', image),
                         ('elf', SEED / 'expander.apace')]:
        subprocess.run([author, 'build', source, lib / name], check=True)
    readers = ('apace-author', 'apace-read', 'apace-diagnose', 'author',
               'byte-expand', 'byte-origin', 'specialize', 'usage.txt')
    copy_files(lib, (workers / name for name in readers))
    copy_files(lib, workers.glob('*.awk'))
    copy_files(output, [workers / 'apace-apx'])


def main(args):
    if len(args) != 1 or not args[0]:
        print(f'Usage: {sys.argv[0]} NEW_DIRECTORY | --source', file=sys.stderr)
        return 2
    configure()
    workers = Path(os.environ.get('APACE_AUTHOR_BUILD') or AUTHOR / '.build').absolute()
    os.environ['APACE_AUTHOR_BUILD'] = str(workers)
    author = workers / 'apace-author'
    if not author.is_file():
        author = AUTHOR / 'apace-author'
    with tempfile.TemporaryDirectory(prefix='apx-build.') as work:
        assembled = Path(work) / 'assembled'
        assembled.write_text(''.join(assemble()), encoding='ascii')
        program = subprocess.check_output([author, 'canon', assembled])
        if args[0] == '--source':
            sys.stdout.buffer.write(program)
            return 0
        if hashlib.sha256(program).hexdigest() != DIGEST:
            raise SystemExit('The assembled expander changed. Review the --source output.')
        image = Path(work) / 'image'
        image.write_bytes(program)
        new_directory(args[0], lambda out: install(out, image, author, workers))
    return 0


if __name__ == '__main__':
    try:
        sys.exit(main(sys.argv[1:]))
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
    except OSError as error:
        sys.exit(str(error))

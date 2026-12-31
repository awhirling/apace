#!/usr/bin/env python3
"""Assemble the shared ELF, APX and Mach-O readers with one entry point."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


APP = Path(__file__).resolve().parent
HEADER = b'(apace 0)\n'


def private(source):
    if source.count(b'(export run)') != 1:
        raise SystemExit('Expected exactly one reader entry point.')
    return source.replace(b'(export run)', b'(export)')


def assemble(author, tools):
    def reader(name):
        source = subprocess.check_output([author, 'canon', APP / name])
        if not source.startswith(HEADER):
            raise SystemExit(f'Expected a complete program in {name}.')
        return private(source[len(HEADER):])

    program = (HEADER + reader('inspect.apace') + reader('apx.apace')
               + (APP / 'macho.apace').read_bytes() + (APP / 'json.apace').read_bytes())
    entry = (APP / 'entry.apace').read_bytes()
    if tools is None:
        return program + entry
    return (program + private(entry) + (tools / 'lib/library.apace').read_bytes()
            + (APP / 'process.apace').read_bytes())


def main(args):
    os.umask(0o077)
    os.environ['LC_ALL'] = 'C'
    tools = None
    if len(args) == 3 and args[0] == '--process':
        tools = Path(args[1]).resolve()
        args = args[2:]
    if (len(args) != 1 or not args[0] or args[0] == '--process'
            or (tools and not os.access(tools / 'apace-process', os.X_OK))):
        print(f'Usage: {sys.argv[0]} [--process PROCESS_TOOLS] OUTPUT | --source', file=sys.stderr)
        return 2

    author_dir = APP.parent / 'author'
    workers = tools / 'lib' if tools else Path(
        os.environ.get('APACE_AUTHOR_BUILD') or author_dir / '.build').absolute()
    os.environ['APACE_AUTHOR_BUILD'] = str(workers)
    author = workers / 'apace-author'
    if tools is None and not author.is_file():
        author = author_dir / 'apace-author'
    with tempfile.TemporaryDirectory(prefix='inspect-build.') as work:
        source = Path(work) / 'program'
        source.write_bytes(assemble(author, tools))
        if args[0] == '--source':
            command = [author, 'canon', source]
        elif tools:
            command = [tools / 'apace-process', source, args[0]]
        else:
            command = [author, 'build', source, args[0]]
        return subprocess.run(command).returncode


if __name__ == '__main__':
    try:
        sys.exit(main(sys.argv[1:]))
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
    except OSError as error:
        sys.exit(str(error))

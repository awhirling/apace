#!/usr/bin/env python3
"""Run executable fixtures on either target, comparing both byte streams and exit status."""

from pathlib import Path
import struct
import subprocess
import sys


def test(images):
    def check(name, data, answer, status=0):
        result = subprocess.run([images / name], input=data, capture_output=True)
        if (result.returncode, result.stdout, result.stderr) != (status, answer, b''):
            sys.exit(f'{name} failed on {data!r} (status {result.returncode}, expected {status}, '
                     f'stdout {result.stdout!r}, stderr {result.stderr!r})')

    for name in ('reverse', 'reordered'):
        check(name, b'', b'')
        check(name, b'a', b'a')
        check(name, b'ab', b'ba')
        check(name, b'abc', b'', 64)
    check('bump', b'', b'')
    check('bump', b'A', b'B')
    check('bump', b'\xff', b'\0')
    check('bump', b'ab', b'', 64)
    check('rotate', b'abc', b'bca')
    check('staged', b'\1A', b'A\1')
    check('staged', b'\0A', b'\0A')
    check('staged', b'\2A', b'', 67)
    check('table', b'\0A', b'\0')
    check('table', b'\1A', b'A')
    check('table', b'\xffA', b'\0')
    check('records', b'\0A', b'\x11')
    check('records', b'\1A', b'A')
    check('records', b'\2A', b'', 71)
    for n, value in enumerate([0, 1, 2, 255]):
        check('options', bytes([n]), bytes([value]))
    check('words', b'', struct.pack('<5I', 0, 255, 256, 0x12345678, 0xffffffff))
    check('reads', b'abc', b'\x60')
    check('borrow', b'abcd', b'\x9ebcd')
    check('faults', b'\0', b'\x81')
    for n in range(1, 7):
        check('faults', bytes([n]), b'', 70)


if __name__ == '__main__':
    if len(sys.argv) != 2 or not Path(sys.argv[1]).is_dir():
        print('Usage: fixtures.py EXECUTABLE_DIRECTORY', file=sys.stderr)
        sys.exit(2)
    test(Path(sys.argv[1]).absolute())

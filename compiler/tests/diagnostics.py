#!/usr/bin/env python3
"""Compare the exact nine-byte diagnostics, including the planner's byte offsets."""

from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[2]


def cases():
    reverse = (ROOT / 'docs/fixtures/reverse.apace').read_bytes()
    bump = (ROOT / 'bootstrap/fixtures/bump.apace').read_bytes()
    staged = (ROOT / 'docs/fixtures/staged.apace').read_bytes()
    rotate = (ROOT / 'bootstrap/fixtures/rotate.apace').read_bytes()
    fixtures = ROOT / 'compiler/fixtures'
    table = (fixtures / 'table.apace').read_bytes()
    options = (fixtures / 'options.apace').read_bytes()
    records = (fixtures / 'records.apace').read_bytes()
    yield 'crlf', '010900000000000000', reverse.replace(b'\n', b'\r\n', 1)
    yield 'no-lf', '015203000000000000', reverse[:850]
    yield 'missing', '02ea02000000000000', reverse.replace(b'(use flip @1', b'(use flip @0')
    yield 'literal', '016501000000000000', bump.replace(b'255', b'256')
    yield 'type', '026c01000000000000', bump.replace(b'(add value 1)', b'(add value (u32 1))')
    yield 'name', '043901000007000000', bump.replace(b'(let value ', b'(let ' + b'x' * 129 + b' ')
    yield 'scope', '023502000000000000', staged.replace(b'(finish bytes)', b'(finish i)')
    yield 'stop', '026601000000000000', rotate.replace(b'(stop (first (second s)))', b'(stop 0)')
    yield 'cycle', '021902000000000000', (fixtures / 'cycle.apace').read_bytes()
    yield 'nominal', '02e400000000000000', (fixtures / 'nominal.apace').read_bytes()
    yield 'order', '02be01000000000000', table.replace(b'(present false) (value 0)', b'(value 0) (present false)')
    yield 'incomplete', '018201000000000000', options.replace(b' (none (stop sum_bytes))', b'')
    yield 'duplicate', '02bd01000000000000', options.replace(
        b'((some n) (next (add sum_bytes n)))', b'(none (next sum_bytes))')
    yield 'unknown', '02e702000000000000', options.replace(
        b'(if (gt end cursor) (some 1) none)', b'(let x none (some 1))')
    yield 'large', '040401000008000000', records.replace(b' 2 (make', b' 4294967295 (make')


def main(compilers):
    if not compilers:
        print('Usage: diagnostics.py COMPILER [COMPILER ...]', file=sys.stderr)
        return 2
    for name, expected, source in cases():
        for compiler in compilers:
            result = subprocess.run([Path(compiler).absolute()], input=source, capture_output=True)
            if (result.returncode, result.stdout, result.stderr.hex()) != (1, b'', expected):
                sys.exit(f'{compiler} failed {name} (status {result.returncode}, '
                         f'stderr {result.stderr.hex()}, expected {expected})')


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))

#!/usr/bin/env python3
"""Measure native compilers on identical inputs, alternating the run order."""

import argparse
from pathlib import Path
from statistics import median
import subprocess
import time


def chain(count):
    """Print a named draft that stresses lookup of single call sites."""
    print('(apace 0)')
    for i in range(count):
        body = '(fill u8 4096 0)' if i == 0 else (
            f'(let data (call stage{i - 1}) (put data {i % 256} {i % 256}))')
        print(f'(fn stage{i} (export) (contract (in) (out (array u8 4096)) '
              f'(require true) (ensure true)) (body {body}))')
    print('(fn run_chain (export run) (contract (in (data (array u8 0)) (used u32)) '
          '(out (pair u8 (pair (array u8 4096) u32))) (require true) (ensure true)) '
          f'(body (let final (call stage{count - 1}) (pair 0 (pair final (u32 256))))))')


def measure(compilers, source):
    def elapsed(tool):
        with source.open('rb') as src:
            start = time.perf_counter_ns()
            subprocess.run([tool], stdin=src, stdout=subprocess.DEVNULL, check=True)
            return (time.perf_counter_ns() - start) / 1_000_000

    times = {tool: [] for tool in compilers}
    for tool in times:
        elapsed(tool)
    for iteration in range(21):
        for tool in (times if iteration % 2 == 0 else reversed(times)):
            times[tool].append(elapsed(tool))
    for tool, runs in times.items():
        resident, retired = [], []
        for _ in range(5):
            with source.open('rb') as src:
                result = subprocess.run(['/usr/bin/time', '-l', tool], stdin=src,
                                        stderr=subprocess.PIPE, stdout=subprocess.DEVNULL,
                                        text=True, check=True)
            for line in result.stderr.splitlines():
                if line.endswith('maximum resident set size'):
                    resident.append(int(line.split()[0]))
                if line.endswith('instructions retired'):
                    retired.append(int(line.split()[0]))
        if len(resident) != 5 or len(retired) != 5:
            raise SystemExit('Missing memory or instruction counts from /usr/bin/time -l.')
        print(f'{source} {tool} {median(runs):.2f} ms, {median(resident) / 2**20:.2f} MiB, '
              f'{median(retired)} instructions')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--chain', type=int, help='print a draft with this many helpers')
    parser.add_argument('--prior', type=Path, help='second compiler for comparison')
    parser.add_argument('compiler', type=Path, nargs='?')
    parser.add_argument('sources', type=Path, nargs='*')
    args = parser.parse_args()
    if args.chain is not None:
        if args.compiler or args.prior or not 1 <= args.chain <= 1023:
            parser.error('Use --chain with a count from 1 to 1023 and no other arguments.')
        chain(args.chain)
    else:
        if not args.sources:
            parser.error('Supply a compiler path and one or more canonical input files.')
        tools = [tool.absolute() for tool in (args.compiler, args.prior) if tool]
        for source in args.sources:
            measure(tools, source)


if __name__ == '__main__':
    main()

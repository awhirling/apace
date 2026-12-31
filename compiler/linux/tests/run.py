#!/usr/bin/env python3
"""Exercise both child_role definitions at positions the parser never produces."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from host_tools import ROOT, compile_image, require, run_test
from macos import build as mac


def probe(author, work, source, status, answer):
    # Replace only the stream entry. The existing binding selects the
    # definition under test in both copies. Compile and run both with D2.
    focus = subprocess.check_output([author, 'focus', source, 'compile'], text=True)
    base = focus.split()[1]
    proposal = f"""(change {base}
  (set compile
    (contract
      (in (input (array u8 0)) (used u32))
      (out (pair u8 (pair (array u8 4) u32)))
      (require true) (ensure true)))
  (set compile
    (body
      (let header (put (fill u8 4 0) 0 (call child_role 14 0 (u32 0) (u32 1)))
      (let middle (put header 1 (call child_role 14 0 (u32 1) (u32 3)))
      (let last (put middle 2 (call child_role 14 0 (u32 4294967294) (u32 4294967295)))
      (let invalid (put last 3 (call child_role 14 0 (u32 4294967295) (u32 0)))
        (pair 0 (pair invalid (u32 4))))))))))
"""
    program = work / 'probe.apace'
    program.write_bytes(subprocess.check_output([author, 'change', source], input=proposal.encode()))
    exe = work / 'probe'
    compile_image(work / 'd2', program, exe)
    exe.chmod(0o700)
    result = subprocess.run([exe], input=b'', capture_output=True)
    require((result.returncode, result.stdout, result.stderr) == (status, answer, b''),
            f'Unexpected child_role result in {source} (status {result.returncode}, expected {status}).')


def test(b2, temp):
    os.environ['TMPDIR'] = str(temp)
    work = Path(subprocess.check_output([sys.executable, ROOT / 'compiler/linux/build.py',
                                         'native', b2], text=True).strip())
    # Use C2 for all authoring and verification tools. B2 is the input for
    # reproducing both historical compilers, never the application compiler.
    c = Path(subprocess.check_output([sys.executable, ROOT / 'compiler/c/build.py',
                                      'native', b2], text=True).strip())
    run_test('apps/build.py', c / 'c2', temp / 'tools')
    author = temp / 'tools/bin/apace-author'
    original = ROOT / 'compiler/b.apace'
    changed = work / 'linux.apace'
    print('Checking the frozen overflow and the development result')
    probe(author, work, original, 70, b'')
    probe(author, work, changed, 0, bytes([92, 15, 82, 15]))

    print('Checking child_role over all 80 input bits')
    result = subprocess.run([author, 'scalar', original, 'child_role', '--json'], capture_output=True)
    require(result.returncode == 1, 'Expected the original helper to fault.')
    fault = json.loads(result.stdout)
    require(fault['reason'] == 'body_fault' and fault['example']['input'] == [14, 0, 4294967295, 0],
            'Unexpected original fault.')
    reference = work / 'mac.apace'
    mac.assemble(reference)
    report = json.loads(subprocess.check_output([author, 'scalar', changed, 'child_role', reference, '--json']))
    require(report['status'] == 'established' and report['returned'] == 0 and
            all(report[key] == 2**80 for key in ('checked', 'admitted', 'admitted_after')),
            'Expected all 80 input bits to agree.')
    print('Linux development compiler checks passed')


if __name__ == '__main__':
    if len(sys.argv) != 2:
        print('Usage: compiler/linux/tests/run.py PATH_TO_LINUX_B2', file=sys.stderr)
        sys.exit(2)
    os.umask(0o077)
    with tempfile.TemporaryDirectory(prefix='apace-linux-tests.') as tmp:
        test(Path(sys.argv[1]).absolute(), Path(tmp).absolute())

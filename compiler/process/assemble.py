#!/usr/bin/env python3
"""Assemble the process profile from Compiler C's pinned canonical records."""

import hashlib
from pathlib import Path
import subprocess
import sys


HERE = Path(__file__).resolve().parent
SOURCES = {
    'linux': '66bf2e521caecea0f97fb1331342339a1bbd542d0696a7aaa31499d3609b5f8e',
    'macos': '80c4a018ef5fc963c624f03d2cafcd836cbebbf0ca153cf02b5988c72cc52d01',
}


def adapt(records, name, *changes):
    """Require each splice to match the reviewed definition exactly."""
    source = records[name]
    for old, new, *count in changes:
        if source.count(old) != (count[0] if count else 1):
            raise SystemExit(f'Unexpected {name} definition at {old!r}.')
        source = source.replace(old, new)
    records[name] = source


def linux(records):
    # Require the exact import and a run entry with zero stream capacities.
    adapt(records, 'compile',
          ('(use failure @', '(use process_import @9551cbdd56c0a534d74f3efa895a903d) (use failure @'),
          ('(eq (at rhs inside) (u32 4))',
           '(and (eq (at rhs inside) (u32 4)) (and (eq (at rhs input_type) (u32 0)) '
           '(and (eq (at rhs bytes_type) (u32 0)) (call process_import source length))))'))
    # Preserve the private code, local branches and exit paths.
    adapt(records, 'linux_emit_elf',
          ('(use failure @', '(use process_image @cab55e4dc21b79cbcb66c2b356a5ee13) '
           '(use process_table @0d4649fb8ce581944e1838e503229b1e) (use failure @'),
          ('(eq (second walk) file_bytes)',
           '(and (eq (second walk) file_bytes) (le (call process_table adapter) (u32 16776639)))'),
          ('(pair 0 (pair (first walk) file_bytes))',
           '(call process_image (first walk) adapter (mul high (u32 4)) '
           '(mul (at places entry) (u32 4)) (at offsets (at targets (add entry (u32 1)))))'))


def macos(records):
    adapt(records, 'compile',
          ('(use failure @', '(use process_entry @e1d6c63db64fe7539a19595c04a15458) (use failure @'),
          ('(eq (at rhs inside) (u32 4))',
           '(and (eq (at rhs inside) (u32 4)) '
           '(call process_entry source length (at rhs input_type) (at rhs bytes_type)))'))
    # Keep code layout, branch sizing and row validation from the stream compiler.
    adapt(records, 'emit_macho',
          ('(use adapter @da64000000000000000000000000001b)',
           '(use adapter @8ac8d114e38a1308daf0bf5e6402f99e)'),
          ('(use object_tail @da64000000000000000000000000001d)',
           '(use object_tail @bde3b8b3b3763c623ef880fb2ac595e9)'),
          ('(use literal_word @da640000000000000000000000000023)',
           '(use literal_word @da640000000000000000000000000023) '
           '(use process_word @f4d4052f2e40b542f542bb2072dcf641)'),
          ('(let word (at (first current) 0)',
           '(let word (call process_word row positions (at (first current) 0))'))
    # Count 16 KiB regions, including the one-past-end index.
    for name in ('hot_pages', 'page_flags', 'page_map', 'allocate'):
        adapt(records, name, ('28673', '32769', 2 if name == 'page_map' else 1))
    adapt(records, 'hot_pages', ('469762048', '536870912'))
    adapt(records, 'lower_rows', ('(le sa max_bytes)', '(gt (u32 536870912) sa)'))

    # Shared process frames replace the ordinary size-based frame order.
    adapt(records, 'emit_program',
          ('(let placement (call relocate (first (second (first (second slotspass)))) '
           '(first (second (second (second slotspass)))) nodes roles defns defined '
           '(second (first (first (second slotspass)))) link ends) (let places (first placement)',
           '(let places (first (second (first (second slotspass))))'),
          (') (call failure (first slotspass))', ' (call failure (first slotspass))'))
    # A sibling can overwrite the previous callee. Only run starts zeroed.
    initial = '(call initial_count i dest entry callers up roles kinds ends val starts places)'
    adapt(records, 'allocate_slots',
          ('(let shared (if write_here (u32 0) (if (eq (at roles alias_node) 82) '
           '(at progress alias_node) (if (le (u32 1024) item_words) '
           '(call borrow_result i parent callers roles kinds link) (u32 0))))', '(let shared (u32 0)'),
          (initial, f'(if (eq fn_now entry) {initial} (at val (add i (u32 3))))'))


def frames(records, allocator):
    # Reuse completed edge cursors for callee-first order, with the tail in caller[0].
    adapt(records, 'check_cycles',
          ('(out (pair u8 (pair u32 u8)))', '(out (pair (pair u8 (pair u32 u8)) (array u32 524424)))'),
          ('(first result)', '(first (first result))', 2),
          ('(stop (pair 0 (pair (u32 0) 0)))', '(stop (pair (pair 0 (pair (u32 0) 0)) next_edge))'),
          ('(stop (pair 2 (pair (at loc use_id) 0)))',
           '(stop (pair (pair 2 (pair (at loc use_id) 0)) next_edge))'),
          ('(finish (pair 2 (pair used 0)))',
           '(finish (pair (pair 2 (pair used 0)) (second (second (second graph)))))'),
          ('(put (first (second graph)) visiting 2) '
           '(pair (first (second (second graph))) (second (second (second graph))))',
           '(put (first (second graph)) visiting 2) '
           '(pair (put (first (second (second graph))) (u32 0) visiting) '
           '(put (put (second (second (second graph))) (at caller (u32 0)) visiting) visiting (u32 0)))'))
    adapt(records, 'compile',
          ('(first graphpass)', '(first (first graphpass))'),
          ('(call failure graphpass)', '(call failure (first graphpass))'),
          ('(call emit_program used ', '(call emit_program (second graphpass) used '))

    # Limit individual values and projections to 256 MiB and call chains to 512 MiB.
    # Reset both frame-local cursors after recording each function's word count.
    adapt(records, 'frame_words', ('117440512', '67108864', 2))
    adapt(records, allocator,
          ('(gt end_slot max_words)', '(gt end_slot (u32 134217728))'),
          ('(gt limit max_words)', '(gt limit (u32 134217728))', 2),
          ('(or (gt limit (u32 134217728)) ',
           '(or (or (gt limit (u32 134217728)) (gt (second source_path) max_words)) '),
          ('(gt dest max_words)', '(gt dest (u32 134217728))'),
          ('(put (first (second (first slots))) i high)',
           '(put (first (second (first slots))) fn_now high)'),
          ('(pair (first (second (second slots))) (pair (first (second (second (second slots)))) i))',
           '(pair (u32 0) (pair (u32 0) i))'))

    # Include the last frame, then resolve local offsets before lowering.
    adapt(records, 'emit_program',
          ('(in (used u32)', '(in (order (array u32 524424)) (used u32)'),
          ('(use failure @', '(use process_layout @a078f304ca4a4c2e3ed817056d990341) (use failure @'),
          ('(if (eq (first (first slotspass)) 0) (let borrowed ',
           '(if (eq (first (first slotspass)) 0) '
           '(let layout (call process_layout nodes defined roles ends link order '
           '(put (first (second (first (second slotspass)))) (second (second (second (second '
           '(second slotspass))))) (first (second (second (second slotspass)))))) '
           '(if (eq (first (second layout)) (u32 0)) (let borrowed '),
          ('(let places (first (second (first (second slotspass))))', '(let places (first layout)'),
          ('(let high (first (second (second (second slotspass))))', '(let high (second (second layout))'),
          ('(call failure (first slotspass))',
           '(call failure (pair 4 (pair (at loc (first (second layout))) 8))))) '
           '(call failure (first slotspass))'))


def writer(target):
    # Match both complete lines including the final newline. Construct the array
    # here so the process compiler can bootstrap the native authoring tool.
    prefix = b'(apace 0)\n' + (HERE / 'import.apace').read_bytes()
    if len(prefix) != 216:
        raise SystemExit('Unexpected size for the process import.')
    expression = '(fill u8 216 0)'
    for i, byte in enumerate(prefix):
        expression = f'(put {expression} {i} {byte})'
    name, var = ('object', 'expected') if target == 'linux' else ('process', 'prefix')
    text = (HERE / target / f'{name}.apace').read_text('ascii')
    return text.replace(f'(let {var} (fill u8 216 0)', f'(let {var} {expression}').splitlines()


def assemble(target):
    base = subprocess.check_output([sys.executable, HERE.parent / 'c/build.py', 'assemble', target])
    header, *lines = base.decode('ascii').splitlines()
    records = {line.split(' ', 4)[3][:-1]: line for line in lines}
    if target == 'linux':
        linux(records)
        frames(records, 'linux_allocate_slots')
    else:
        macos(records)
        frames(records, 'allocate_slots')
    extra = (HERE / 'frames.apace').read_text('ascii').splitlines() + writer(target)
    merged = sorted([*records.values(), *extra], key=lambda line: line.split(' ', 2)[1])
    data = ('\n'.join([header, *merged]) + '\n').encode('ascii')
    if hashlib.sha256(data).hexdigest() != SOURCES[target]:
        raise SystemExit(f'The assembled {target} process compiler did not match its pinned source.')
    return data


if __name__ == '__main__':
    if len(sys.argv) != 2 or sys.argv[1] not in SOURCES:
        print(f'Usage: {sys.argv[0]} linux|macos', file=sys.stderr)
        raise SystemExit(2)
    sys.stdout.buffer.write(assemble(sys.argv[1]))

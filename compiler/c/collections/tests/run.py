#!/usr/bin/env python3
import subprocess
import sys

from collection_cases import TESTS, invoke, run_suite


def suite(t):
    for name, bound in [("grow", 1536), ("types", 1536), ("slices", 1024), ("owners", 1536)]:
        t.init(TESTS / f"{name}.draft")
        t.check(bound)
        t.reject(bound - 1, "above the")
        t.run(bound, name)

    # Each position stays tied to its input, including when types coincide.
    two = """(fn advance (export)
        (contract (in (a (vector u8)) (b (vector u8)))
          (out (pair (same a) (same b))) (require true) (ensure true))
        (body (pair a b)))"""
    t.program("(let a (vector u8 1) (let b (vector u8 1) (unpack (x y) (call advance a b) (discard y (discard x true)))))", two)
    t.check(1024)
    t.run(1024, "two")
    t.program("(let a (vector u8 1) (unpack (x y) (call advance a a) (discard x (discard y true))))", two)
    t.reject(1024, "already moved")
    t.program("(let a (vector u8 1) (let b (vector u8 1) (unpack (x y) (call advance a b) (discard a (discard y true)))))", two)
    t.reject(1024, "already moved")
    t.program("(let a (vector u8 1) (let b (vector u8 1) (unpack (x y) (call advance a b) (discard x true))))", two)
    t.reject(1024, "Return or discard")
    t.program("(let a (vector u8 1) (let b (vector u8 1) (borrow (r a 0 0) (unpack (x y) (call advance a b) (discard x (discard y true))))))", two)
    t.reject(1024, "borrowed vector")
    t.program("true", two.replace("(pair a b)", "(pair b a)"))
    t.reject(1024, "original owners")
    t.program("true", two.replace("(pair a b)", "(pair a (vector u8 1))"))
    t.reject(1024, "original owners")
    t.program("true", two.replace("(pair a b)", "(if true (pair a b) (pair b a))"))
    t.reject(1024, "same owners")
    t.program("true", two.replace("(same b)", "(same a)"))
    t.reject(1024, "parameter order")
    t.program("true", two.replace("(pair a b)", "a"))
    t.reject(1024, "one successor")
    t.program("(unpack (x y) (call advance (vector bool 1) (vector u8 1)) (discard x (discard y true)))", two)
    t.reject(1024, "Wrong vector element type")

    # A read loan from a third owner can accompany two moves. The temporary
    # allocation in the callee counts in addition to all three caller blocks.
    mixed = '''(fn write_both (export)
        (contract (in (a (vector u8)) (input (slice u8)) (b (vector u8)))
          (out (pair (same a) (same b))) (require true) (ensure true))
        (body
          (let temp (edit (bytes 1 "t") 1)
            (unpack (x ok) (push a (at input 0))
              (unpack (y ready) (push b (at input 1))
                (discard temp (pair x y)))))))'''
    t.program(
        '''(let data (edit (bytes 2 "ab") 2)
            (let a (vector u8 1)
            (let b (vector u8 1)
              (let good (borrow (part data 0 2)
                  (unpack (x y) (call write_both a part b)
                    (let correct (and (eq (load x 0) 97) (eq (load y 0) 98))
                      (discard x (discard y correct)))))
                (discard data good)))))''',
        mixed,
    )
    t.check(2048)
    t.reject(2047, "2048 bytes")
    t.run(2048, "mixed")

    # One process using record projections, native views, distinct owners and
    # both directions of the fixed-array / collection transfer.
    t.init(TESTS.parent / "packet.draft")
    t.check(1024)
    t.reject(1023, "1024 bytes")
    t.run(1024, "packet", b"hello world\n")

    # A guarded native view parameter can fund an edit. A word view that
    # reaches the next block must include the old allocation during growth.
    t.program(
        "(let words (fill u32 130 (u32 44)) (call check_range (view words 1 129)))",
        """(fn check_range (export)
               (contract (in (items (view u32))) (out bool)
                 (require (le (len items) (u32 129))) (ensure true))
               (body
                 (let data (edit items (len items))
                   (let value (load data 128) (discard data (eq value (u32 44)))))))""",
    )
    t.check(1536)
    t.reject(1535, "1536 bytes")
    t.run(1536, "word_view")
    t.program(
        """(let base (fill u8 8192 1)
            (let xs (fill_at base 2 5 42)
            (let part (view xs 2 5)
            (let v (edit part (len part))
            (let ok (eq (load v 4) 42) (discard v ok))))))""",
    )
    t.check(512)
    t.run(512, "bounded_view")

    # Use the array returned by the process library directly, without an as
    # annotation. The length of the view bounds the new vector.
    t.program(
        """(let arg (call io_arg (u32 0))
            (let path (view (first arg) 0 (min (second arg) (u32 512)))
            (let bytes (edit path (len path))
            (let ok (eq (load bytes 0) (at path 0)) (discard bytes ok)))))""",
    )
    t.check(512)
    t.run(512, "argument_view")

    # No heap mode is necessary for the fixed-storage operations. They must
    # give identical results with the collection checker enabled at zero bytes.
    t.program(
        '''(let x (bytes 4 "abcd")
            (let v (view x 1 2)
            (let y (copy x 0 v)
            (let z (fill_at y 3 1 33)
               (and (eq (at z 0) 98) (eq (at z 3) 33))))))''',
    )
    invoke(t.build("ordinary"))
    t.check(0)
    t.run(0, "fixed")

    t.program(
        """(let x (fill u8 2 0) (let v (vector u8 1)
            (let y (copy x 0 v) (discard v true))))""",
    )
    t.reject(512, "Borrow or freeze")
    t.program(
        """(let x (fill u8 3 0) (let v (edit (view x 1 2) 2)
            (borrow (r v 0 2) (let y (copy x 0 r) (discard v true)))))""",
    )
    t.reject(512, "borrowed vector")

    # Check the full destination range, including an empty one past the end.
    for start, length in [(1, 2), (3, 0)]:
        t.program(f'''(let x (fill u8 2 0) (let s (freeze (edit (view x 0 {length}) 2))
            (let y (copy x {start} s) true)))''')
        t.fault(512, 71)

    t.init(TESTS.parent / "reverse.draft")
    t.reject(15871, "15872 bytes")
    reverse = t.build("reverse", "--heap-bytes", 15872)
    for size in (0, 1, 511, 512, 513, 8191):
        data = "".join(chr(65 + i % 26) for i in range(size))
        if invoke(reverse, data).stdout != data[::-1].encode():
            raise AssertionError(f"Wrong reversal of {size} bytes")

    # An empty collection claims no blocks. Sequential and alternative lifetimes
    # share a budget. A 513-byte limit charges the old block during replacement.
    t.program("(unpack (v ok) (push (vector u8 0) 42) (discard v (not ok)))")
    t.check(0)
    t.run(0, "empty")
    t.program("(discard (vector u8 512) (if true (discard (vector u32 128) true) (discard (vector bool 512) false)))")
    t.check(512)
    t.program("(let v (vector u8 513) (discard v true))")
    t.reject(1024, "1536 bytes")
    refused = t.work / "refused"
    invoke(t.compiler, "--heap-bytes", 1024, t.source, refused, status=1)
    if refused.exists():
        raise AssertionError("Published an executable over budget")
    missing = invoke(t.compiler, "--check", t.source, status=1)
    if b"--heap-bytes" not in missing.stderr:
        raise AssertionError(missing.stderr)
    for bad in ("-1", "1.5", "01", "512000000000"):
        invoke(t.compiler, "--heap-bytes", bad, "--check", t.source, status=2)

    t.program(
        "(let v (vector u32 1) (let ok (call helper) (discard v ok)))",
        """(fn helper (export) (contract (in) (out bool) (require true) (ensure true))
                (body (discard (vector u8 512) true)))""",
    )
    t.check(1024)
    t.reject(512, "1024 bytes")
    t.program("(discard (vector u32 (min used (u32 129))) true)")
    t.check(1536)
    t.program("(discard (vector u32 used) true)")
    t.reject(1536, "above the")
    # A count spanning the entire u32 range needs more than 32 bits in bytes.
    # Check decimal formatting at both sides of the bound and the largest budget.
    t.reject(34_359_737_855, "34359737856 bytes")
    t.check(34_359_737_856)
    t.check(34_359_737_856, budget=511_999_999_999)

    # The guard must run before entering the body, even on a private call.
    t.program(
        "(call guarded (u32 513))",
        """(fn guarded (export) (contract (in (n u32)) (out bool)
                (require (le n (u32 512))) (ensure true))
                (body (discard (vector u8 n) true)))""",
    )
    t.check(512)
    t.fault(512, 68)

    # The caller retains a block while a helper edits an immutable slice.
    t.program(
        '(let rows (freeze (edit (bytes 3 "abc") 3)) (call copy_rows rows))',
        """(fn copy_rows (export) (contract (in (rows (slice u8))) (out bool)
                (require (le (len rows) (u32 512))) (ensure true))
                (body (discard (edit rows (len rows)) true)))""",
    )
    t.check(1024)
    t.reject(1023, "1024 bytes")
    t.run(1024, "copy_rows")

    # Only guaranteed facts may lower the admission bound.
    t.program("(if (le used (u32 512)) (discard (vector u8 used) true) false)")
    t.check(512)
    t.program("(if (gt used (u32 512)) false (discard (vector u8 used) true))")
    t.check(512)
    t.program("(and (gt (u32 513) used) (discard (vector u8 used) true))")
    t.check(512)
    t.program("(if (and (le used (u32 513)) (le used (u32 512))) (discard (vector u8 used) true) true)")
    t.check(512)
    t.program("(if (le used (u32 512)) true (discard (vector u8 used) true))")
    t.reject(512, "above the")
    t.program("(let ok (if (le used (u32 512)) true false) (discard (vector u8 used) ok))")
    t.reject(512, "above the")
    t.program("(if (or (le used (u32 512)) true) (discard (vector u8 used) true) false)")
    t.reject(512, "above the")
    t.program("(if (le used (u32 513)) (if (eq used (u32 1)) true (discard (vector u8 used) true)) true)")
    t.check(1536)
    t.program("(discard (vector u8 (min (u32 512) used)) true)")
    t.check(512)
    t.program("(let v (vector u8 1) (discard v (eq (len v) (u32 0))))")
    t.reject(512, "already moved")
    t.program("(let v (vector u8 1) (unpack (x ok) (push v (load v 0)) (discard x ok)))")
    t.reject(512, "already moved")
    t.program("(let v (vector u8 1) (let copy v (discard copy (discard v true))))")
    t.reject(512, "already moved")
    t.program("(let v (vector u8 1) true)")
    t.reject(512, "Return or discard")
    t.program("(let v (vector u8 1) (if true (discard v true) false))")
    t.reject(512, "different owners")
    t.program("(let v (vector u8 1) (or true (discard v false)))")
    t.reject(512, "different owners")
    t.program("(let v (vector u8 1) (borrow (part v 0 0) (discard v true)))")
    t.reject(512, "borrowed vector")
    t.program("(let v (vector u8 1) (borrow (part v 0 0) (let escaped part (discard v true))))")
    t.reject(512, "cannot escape")
    t.program("(let v (vector u8 1) (loop (x true) (i (range (u32 1))) (stop x) (finish (discard v x))))")
    t.reject(512, "different owners")
    t.program("(let v (vector u8 1) (loop (x v) (i (range (u32 1))) (next (discard x (vector u8 1))) (finish (discard x true))))")
    t.reject(512, "original owner")
    t.program("(let v (vector u8 1) (eq (field v slot) (u32 0)))")
    t.reject(512, "cannot be copied")
    t.program("(let v (vector u8 1) (let x (first (push v 42)) (discard x true)))")
    t.reject(512, "cannot be copied")
    t.program(
        "(let v (vector bool 1) (let x (call wrong v) (discard x true)))",
        """(fn wrong (export) (contract (in (v (vector bool))) (out (same v)) (require true) (ensure true))
                (body (discard v (vector bool 1))))""",
    )
    t.reject(512, "original input owner")
    t.program("(call io_resize (u32 0) (u32 1))")
    t.reject(512, "Raw scratch")
    t.program("(call io_copy_words (u32 0) (u32 0) (u32 0) (u32 0) (u32 0))")
    t.reject(512, "Raw scratch")
    t.program("(call io_buffer_open (u32 0) (u32 1))")
    t.reject(512, "Raw scratch")
    t.program("(let cv_fake true cv_fake)")
    t.reject(512, "private")
    t.program("(discard (vector u8 1) true)")
    t.source.write_bytes(t.source.read_bytes().replace(b"(label io_fetch)", b"(label changed)"))
    t.reject(512, "Modified or duplicated")
    bindings = "".join(f"(let v{i} (vector u8 1) " for i in range(1, 18))
    releases = "".join(f"(discard v{i} " for i in range(1, 18))
    t.program(bindings + releases + "true" + ")" * 34)
    t.reject(65536, "16")
    for body in (
        "(let v (vector u8 1) (let b (load v 0) (discard v true)))",
        "(let data (fill u8 2 0) (discard (edit data 1) true))",
        "(discard (truncate (vector bool 1) 1) true)",
        "(let v (vector u8 1) (let b (borrow (r v 1 0) true) (discard v b)))",
    ):
        t.program(body)
        t.fault(512, 68)


if __name__ == "__main__":
    run_suite(suite)
    for script in ("records.py", "rows.py", "owned-rows.py", "packed.py"):
        subprocess.run([sys.executable, TESTS / script, sys.argv[1]], check=True)
    print("Dynamic collection ownership, execution and storage budgets passed.")

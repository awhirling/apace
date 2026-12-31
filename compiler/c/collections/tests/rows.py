#!/usr/bin/env python3
from collection_cases import TESTS, run_suite


def suite(t):
    # A nested table and its frozen input fit in two blocks.
    t.init(TESTS.parent / "catalog.draft")
    t.check(1024)
    t.reject(1023, "1024 bytes")
    t.run(1024, "catalog", b"abc\n")

    # Two children of the same type, with an additional allocation before both.
    duo = "(type duo (shape (record (tag u8) (left (vector u8)) (right (vector u8)))))"
    new_duo = '(make $duo (tag 7) (left (edit (bytes 1 "a") 1)) (right (edit (bytes 1 "b") 1)))'
    envelope = "(type envelope (shape (record (meta (slice u8)) (part $duo) (other $duo))))"
    package = "(type bundle (shape (record (inner $envelope))))"
    nested_types = f"{package} {envelope} {duo}"
    row = f'(make $bundle (inner (make $envelope (meta (freeze (edit (bytes 1 "x") 1))) (part {new_duo}) (other {new_duo}))))'
    update = """(fn update (export)
      (contract (in (v $bundle)) (out (same v))
        (require (eq (len (field (field (field v inner) part) left)) (u32 1)))
        (ensure (eq (field (field (field result inner) part) tag)
                    (field (field (field v inner) part) tag))))
      (body
        (unpack (e) v
        (unpack (meta a b) e
        (unpack (tag left right) a
          (make $bundle (inner
            (make $envelope (meta meta)
              (part (make $duo (tag tag) (left (store left 0 42)) (right right)))
              (other b)))))))))"""
    t.program(
        f"""(let row (call update {row})
          (let ok (and (eq (load (field (field (field row inner) part) left) 0) 42)
            (and (eq (field (field (field row inner) other) tag) 7)
                 (eq (at (field (field row inner) meta) 0) 120)))
            (discard row ok)))""",
        f"{nested_types} {update}",
    )
    t.check(2560)
    t.reject(2559, "2560 bytes")
    t.run(2560, "nested")

    t.program(
        f"""(let x {row} (let y x
            (discard y (eq (field (field (field x inner) part) tag) 7))))""",
        nested_types,
    )
    t.reject(2560, "already moved")
    t.program(
        f"""(let x {row} (borrow (part (field (field (field x inner) other) left) 0 1)
            (discard x true)))""",
        nested_types,
    )
    t.reject(2560, "borrowed vector")
    t.program(f"(let x {row} (discard (field x inner) true))", nested_types)
    t.reject(2560, "unpack the record")
    t.program(
        f"""(let x {new_duo} (discard (make $envelope
            (meta (freeze (vector u8 1))) (part x) (other x)) true))""",
        nested_types,
    )
    t.reject(2560, "already moved")
    t.program(
        "true",
        f"""{nested_types} (fn swap (export)
            (contract (in (v $envelope)) (out (same v)) (require true) (ensure true))
            (body (unpack (s a b) v (make $envelope (meta s) (part b) (other a)))))""",
    )
    t.reject(2560, "original input owner")
    t.program(
        "true",
        """(type chain (shape (record (child $link) (values (vector u8)))))
            (type link (shape (record (rest $chain))))""",
    )
    t.reject(512, "Cyclic record layout")
    t.program("(discard (vector $bundle 0) true)", nested_types)
    t.check(0)
    t.program("true", f"{nested_types} (type stored (shape (record (rows (slice $envelope)))))")
    t.check(0)

    # 42 three-word rows fit in one block. The next row crosses the block
    # boundary. The budget includes the old block until growth completes.
    point = "(type point (shape (record (offset u32) (tag u8) (marked bool))))"
    value = "(make $point (offset (u32 12345)) (tag 15) (marked true))"
    t.program(
        f"""(let v (vector $point 43) (unpack (a ok) (push v {value})
            (let row (load a 0) (discard a (and ok (and (field row marked) (eq (field row offset) (u32 12345))))))))""",
        point,
    )
    t.check(1536)
    t.run(1536, "points")
    changed = "(make $point (offset (u32 4294967295)) (tag 25) (marked false))"
    t.program(
        f"""(let a (edit (fill $point 42 {value}) 43)
          (unpack (b pushed) (push a {changed})
            (unpack (c refused) (push b {value})
            (let d (store c 41 {changed})
            (let ok (and (and pushed (not refused))
                  (and (eq (len d) (u32 43)) (and (eq (field (load d 41) tag) 25)
                     (and (eq (field (load d 42) offset) (u32 4294967295))
                          (eq (field (load d 40) tag) 15)))))
            (let recovered (borrow (part d 41 2)
               (let copy_rows (edit part (len part))
               (let frozen (freeze (truncate copy_rows 1))
                (and (not (field (at frozen 0) marked)) (eq (len frozen) (u32 1))))))
              (discard d (and ok recovered))))))))""",
        point,
    )
    t.check(2048)
    t.run(2048, "crossing")
    t.program(
        f"""(let xs (freeze (edit (fill $point 2 {value}) 2))
           (let dest (fill $point 3 {changed})
           (let ys (copy dest 1 xs)
             (and (eq (field (at ys 2) tag) 15) (eq (field (at ys 0) tag) 25)))))""",
        point,
    )
    t.check(512)
    t.run(512, "copy_record_rows")
    entry = "(type entry (shape (record (coord $point) (span (pair u8 u32)) (raw (array u8 130)) (maybe (option $point)))))"
    data = f"(make $entry (coord {value}) (span (pair 7 (u32 40))) (raw (put (fill u8 130 1) 129 42)) (maybe (some {changed})))"
    t.program(
        f"""(let values (edit (fill $entry 1 {data}) 1)
          (let row (load values 0)
            (discard values (and (eq (field (field row coord) tag) 15)
              (and (eq (second (field row span)) (u32 40))
              (and (eq (at (field row raw) 129) 42)
                (match (field row maybe) (none false) ((some item) (eq (field item tag) 25)))))))))""",
        f"{entry} {point}",
    )
    t.check(1536)
    t.run(1536, "composite_rows")

    # A slice returned from a helper carries its row type and payload bound.
    snapshot = """(fn snapshot (export)
        (contract (in (item $point)) (out (slice $point))
          (require true) (ensure (eq (len result) (u32 2))))
        (body (freeze (edit (fill $point 2 item) 2))))"""
    t.program(
        f"""(let xs (call snapshot {value})
            (unpack (v ok) (extend (vector $point 2) xs)
            (let valid (and ok (eq (field (load v 1) tag) 15))
              (discard v valid))))""",
        f"{point} {snapshot}",
    )
    t.check(1024)
    t.run(1024, "returned_rows")
    other = "(type other (shape (record (offset u32) (tag u8) (marked bool))))"
    t.program(
        f"""(let xs (call snapshot {value})
            (unpack (v ok) (extend (vector $other 2) xs) (discard v ok)))""",
        f"{point} {other} {snapshot}",
    )
    t.reject(1024, "same element type")
    t.program("(discard (vector $point (u32 1431655766)) true)", point)
    t.reject(511999999999, "word index range")

    # A large index must fail before multiplying by the stride. Check the
    # entire copy range even when the source slice is empty.
    for body in (
        f"""(let v (edit (fill $point 2 {value}) 2)
                (let x (load v (u32 1431655766)) (discard v true)))""",
        f"""(let v (edit (fill $point 2 {value}) 2)
                (discard (store v (u32 2863311531) {changed}) true))""",
        """(let v (vector $point 1)
                (let ok (borrow (xs v 0 (u32 1431655766)) true) (discard v ok)))""",
        f"""(let xs (freeze (vector $point 0))
                (let dst (fill $point 1 {value}) (let ys (copy dst 2 xs) true)))""",
    ):
        t.program(body, point)
        t.fault(512, 68)

    # Fixed arrays inside a row can themselves contain ordinary records.
    group = "(type group (shape (record (list (array $point 4)) (summary (option u32)))))"
    data = f"(make $group (list (fill $point 4 {value})) (summary none))"
    t.program(
        f"""(let v (edit (fill $group 1 {data}) 1)
            (let row (load v 0)
              (discard v (and (eq (field (at (field row list) 3) tag) 15)
                (match (field row summary) (none true) ((some n) false))))))""",
        f"{group} {point}",
    )
    t.check(512)
    t.run(512, "row_arrays")

    # A fixed array of zero-width records has indices but no words to copy.
    # The dynamic representation still needs a stride for its length and limit.
    zero = "(type nothing (shape (record (items (array u8 0)))))"
    t.program(
        """(let srcs (fill $nothing 1 (make $nothing (items (fill u8 0 0))))
            (let rows (freeze (edit srcs 1))
            (let dest (copy srcs 0 rows)
              (and (eq (len rows) (u32 1))
                   (eq (len (field (at dest 0) items)) (u32 0))))))""",
        zero,
    )
    t.check(512)
    t.run(512, "empty_record_rows")
    t.program(
        """(let srcs (fill $nothing 1 (make $nothing (items (fill u8 0 0))))
            (eq (len (field (at srcs 1) items)) (u32 0)))""",
        zero,
    )
    t.fault(0, 71)


if __name__ == "__main__":
    run_suite(suite)

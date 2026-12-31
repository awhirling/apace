#!/usr/bin/env python3
from collection_cases import TESTS, run_suite


def suite(t):
    # The factory, loop and helper all preserve the three
    # distinct allocations. A call must not charge the incoming record again.
    t.init(TESTS.parent / "records.draft")
    t.check(1536)
    t.reject(1535, "1536 bytes")
    t.run(1536, "records", b"abc\n")

    duo = "(type duo (shape (record (tag u8) (left (vector u8)) (right (vector u8)))))"
    new_duo = '(make $duo (tag 7) (left (edit (bytes 1 "a") 1)) (right (edit (bytes 1 "b") 1)))'
    keep = """(fn keep (export)
        (contract (in (d $duo)) (out (same d)) (require true) (ensure true))
        (body (unpack (n a b) d (make $duo (tag n) (left a) (right b)))))"""
    t.program(
        f"""(let original {new_duo}
            (let d (if true (call keep original) original)
              (unpack (n a b) d
                (let ok (and (eq n 7) (and (eq (load a 0) 97) (eq (load b 0) 98)))
                  (discard a (discard b ok))))))""",
        f"{duo} {keep}",
    )
    t.check(1024)
    t.run(1024, "repack")

    # Interleave an owned record and an unrelated vector in a call.
    mix = """(fn mixed (export)
        (contract (in (d $duo) (idx (vector u32)))
          (out (pair (same d) (same idx))) (require true)
          (ensure (eq (limit (field (first result) left)) (limit (field d left)))))
        (body (pair d idx)))"""
    t.program(
        f"""(unpack (d ids) (call mixed {new_duo} (vector u32 1))
            (let ok (eq (load (field d left) 0) 97)
              (discard d (discard ids ok))))""",
        f"{duo} {mix}",
    )
    t.check(1536)
    t.run(1536, "mixed_record")

    # Two records of the same type must return all four original owners.
    together = """(fn together (export)
        (contract (in (d $duo) (e $duo))
          (out (pair (same d) (same e))) (require true)
          (ensure (and (eq (field (second result) tag) (field e tag))
            (eq (len (field (first result) left)) (len (field d left))))))
        (body (unpack (tag a b) d
          (unpack (n x y) e (pair
            (make $duo (tag tag) (left (store a 0 33)) (right b))
            (make $duo (tag n) (left (store x 0 55)) (right y)))))))"""
    t.program(
        f"""(unpack (a b) (call together {new_duo} {new_duo})
            (let ok (and (eq (load (field a left) 0) 33) (eq (load (field b left) 0) 55))
              (discard a (discard b ok))))""",
        f"{duo} {together}",
    )
    t.check(2048)
    t.run(2048, "two_records")
    swapped = together.replace("(right b)", "(right temp)").replace("(right y)", "(right b)")
    t.program("true", duo + " " + swapped.replace("(right temp)", "(right y)"))
    t.reject(2048, "original owners in parameter order")
    t.program(
        f"""(let d {new_duo} (let e (loop (s d) (i (range (u32 0))) (next s) (finish s))
            (discard e true)))""",
        duo,
    )
    t.check(1024)
    t.run(1024, "empty_loop")

    # Releasing the whole record makes its storage immediately reusable.
    t.program(f"(discard {new_duo} (discard {new_duo} true))", duo)
    t.check(1024)
    t.run(1024, "reuse_record")
    t.program(
        f"""(let d {new_duo} (let e (loop (s d) (i (range (u32 1))) (stop s) (finish s))
            (discard e true)))""",
        duo,
    )
    t.check(1024)
    t.run(1024, "stop_record")

    t.program(f"(let d {new_duo} true)", duo)
    t.reject(1024, "Return or discard")
    t.program(f"(let d {new_duo} (let e d (discard e (eq (field d tag) 7))))", duo)
    t.reject(1024, "already moved")
    t.program(f"(let d {new_duo} (discard d (eq (len (field d left)) (u32 0))))", duo)
    t.reject(1024, "already moved")
    t.program(f"(let d {new_duo} (discard (field d right) true))", duo)
    t.reject(1024, "unpack the record")
    t.program(f"(let d {new_duo} (borrow (r (field d left) 0 1) (discard d true)))", duo)
    t.reject(1024, "borrowed vector")
    t.program(f"(unpack (n a) {new_duo} (discard a true))", duo)
    t.reject(1024, "Bind all 3")
    t.program(f"(unpack (n a b) {new_duo} (discard b true))", duo)
    t.reject(1024, "Return or discard")
    t.program("(let v (vector u8 1) (discard (make $duo (tag 0) (left v) (right v)) true))", duo)
    t.reject(1024, "already moved")
    t.program("(discard (make $duo (tag 0) (left (vector u32 1)) (right (vector u8 1))) true)", duo)
    t.reject(1024, "owned vector of u8")
    t.program("true", duo + " " + keep.replace("(left a) (right b)", "(left b) (right a)"))
    t.reject(1024, "original input owner")
    t.program("true", duo + " " + keep.replace("(left a)", "(left (discard a (vector u8 1)))"))
    t.reject(1024, "original input owner")
    t.program(
        f"""(let d {new_duo} (let e (if true d (unpack (n a b) d
            (make $duo (tag n) (left b) (right a)))) (discard e true)))""",
        duo,
    )
    t.reject(1024, "same owner")
    t.program(
        f"""(let d {new_duo} (loop (s d) (i (range (u32 1)))
            (unpack (n a b) s (next (make $duo (tag n) (left b) (right a))))
            (finish (discard s true))))""",
        duo,
    )
    t.reject(1024, "loop's original owner")
    t.program("true", f"{duo} (type hidden (shape (record (inner (option $duo)))))")
    t.reject(1024, "cannot be copied")
    t.program(f"(let d {new_duo} (let bad (fill $duo 2 d) true))", duo)
    t.reject(1024, "cannot be copied")

    # Frozen payloads retain their identity when moved into and out of a
    # record. A 513-byte limit accounts for two blocks and a growth overlap.
    text_type = "(type text (shape (record (data (slice u8)))))"
    text = '(make $text (data (freeze (edit (bytes 2 "ok") 513))))'
    t.program(
        '''(let s (freeze (edit (bytes 2 "ok") 513))
            (let line (make $text (data s))
              (unpack (contents) line (eq (at contents 1) 107))))''',
        text_type,
    )
    t.check(1536)
    t.reject(1535, "1536 bytes")
    t.run(1536, "frozen_record")
    t.program(
        f"""(let line {text}
            (let dst (fill u8 2 0)
            (let data (copy dst 0 (field line data))
            (let ok (eq (at data 1) 107) (discard line ok)))))""",
        text_type,
    )
    t.check(1536)
    t.run(1536, "copied_record")
    t.program(
        """(let v (vector u8 1) (borrow (r v 0 0)
            (discard (make $text (data r)) (discard v true))))""",
        text_type,
    )
    t.reject(512, "cannot escape")
    t.program(
        """(let s (freeze (vector u8 1)) (let line (make $text (data s))
            (let ok (eq (len s) (u32 0)) (discard line ok))))""",
        text_type,
    )
    t.reject(512, "already moved")

    # Passing a slice field borrows it through the call. It stays in the record.
    reader = """(fn check_read (export)
        (contract (in (s (slice u8)) (ok bool)) (out bool) (require true) (ensure true))
        (body (and ok (eq (at s 0) 111))))"""
    t.program(
        f"""(let line {text} (let ok (call check_read (field line data) true)
            (discard line ok)))""",
        f"{text_type} {reader}",
    )
    t.check(1536)
    t.run(1536, "read_field")
    t.program(f"(let line {text} (call check_read (field line data) (discard line true)))", f"{text_type} {reader}")
    t.reject(1536, "borrowed vector")

    # Ordinary fields remain available as sources for native array operations.
    packet_type = "(type packet (shape (record (header (array u8 2)) (data (vector u8)))))"
    t.program(
        '''(let row (make $packet (header (bytes 2 "ab")) (data (vector u8 2)))
            (let tmp (edit (view (field row header) 0 2) 2)
            (let ok (eq (load tmp 1) 98) (discard tmp (discard row ok)))))''',
        packet_type,
    )
    t.check(1024)
    t.run(1024, "view_in_record")

    # Each step owns a frozen field for just one iteration. Read it in the
    # outgoing value before cleanup. The outer frozen binding stays live.
    t.program(
        f"""(unpack (outer) {text}
            (let last (loop (s 0) (i (range (u32 48)))
              (unpack (inner) {text}
                (if (gt i (u32 40)) (stop (at inner 1)) (next (at inner 0))))
              (finish s))
            (and (eq last 107) (eq (at outer 0) 111))))""",
        text_type,
    )
    t.check(2560)
    t.run(2560, "cleanup_step")

    # Factory invocations have independent identities. The helper borrowing
    # each frozen field can allocate a temporary using its checked length.
    factory = """(fn new_text (export)
        (contract (in (c u8)) (out $text) (require true)
           (ensure (eq (len (field result data)) (u32 1))))
        (body (make $text (data (freeze (edit (fill u8 1 c) 1))))))"""
    check_text = """(fn matches (export)
        (contract (in (line $text) (c u8)) (out (pair (same line) bool))
          (require (eq (len (field line data)) (u32 1)))
          (ensure (eq (len (field (first result) data)) (u32 1))))
        (body
          (let temp (edit (field line data) (len (field line data)))
          (let same_char (eq (load temp 0) c)
            (discard temp (pair line same_char))))))"""
    t.program(
        """(let a (call new_text 97)
            (let b (call new_text 98)
            (unpack (line ok) (call matches a 97)
            (let good (and ok (eq (at (field b data) 0) 98))
              (discard line (discard b good))))))""",
        f"{text_type} {factory} {check_text}",
    )
    t.check(1536)
    t.reject(1535, "1536 bytes")
    t.run(1536, "two_factories")
    t.program(
        "true",
        f"""{duo} (fn bad_contract (export)
            (contract (in (row $duo)) (out (same row)) (require true)
              (ensure (eq (field (field result left) size) (u32 0))))
            (body row))""",
    )
    t.reject(1024, "Read a collection field with len or limit")

    # Every owned field counts toward the simultaneous owner limit.
    for n in (16, 17):
        shape = "".join(f" (v{i} (vector u8))" for i in range(1, n + 1))
        value = "".join(f" (v{i} (vector u8 1))" for i in range(1, n + 1))
        t.program(f"(discard (make $many{value}) true)", f"(type many (shape (record{shape})))")
        if n == 16:
            t.check(8192)
            t.run(8192, "many_fields")
        else:
            t.reject(16384, "At most 16 owned fields")


if __name__ == "__main__":
    run_suite(suite)

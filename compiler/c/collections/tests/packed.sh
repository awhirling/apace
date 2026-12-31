# Sourced by run.sh. 99 one-byte payloads and a 1024-byte payload occupy
# 755 words including the row index. The helper also has a growth charge.
case_name=messages
"$p" --init "$dir/../messages.draft" > "$work/input"
check 7168 7168
reject 7167 '7168 bytes'
run 7168 messages

# Grow a row in front of a long suffix. A block boundary falls inside the
# suffix and another inside the new row. Check every directory entry after
# growth, replacement with an empty child, truncation and refill.
packet='(type packet (shape (record (data (vector u8)) (number u32))))
(fn valid (export)
  (contract (in (rows (slice $packet)) (length u32)) (out bool)
    (require true) (ensure true))
  (body
    (loop (ok true) (i (range (len rows)))
      (borrow (item rows i)
        (next (and ok (and (eq (field item number) i)
          (if (eq i (u32 3))
            (and (eq (len (field item data)) length)
              (or (eq length (u32 0)) (eq (load (field item data) 512) 99)))
            (eq (load (field item data) 0) (convert u8 i)))))))
      (finish ok))))'
small='(make $packet (data (edit (fill u8 1 (convert u8 i)) 4)) (number i))'
large='(make $packet (data (edit (fill u8 513 99) 513)) (number (u32 3)))'
empty='(make $packet (data (vector u8 513)) (number (u32 3)))'
program "(let rows (loop (xs (vector \$packet 40)) (i (range (u32 40)))
      (unpack (ys ok) (push xs $small) (next ys)) (finish xs))
    (let grown (store rows 3 $large)
    (let first_ok (borrow (items grown 0 40) (call valid items (u32 513)))
    (let shrunk (store grown 3 $empty)
    (let second_ok (borrow (items shrunk 0 40) (call valid items (u32 0)))
    (unpack (again accepted) (push (truncate shrunk 3) $large)
      (let final_ok (borrow (items again 0 4) (call valid items (u32 513)))
        (discard again (and first_ok (and second_ok (and accepted final_ok)))))))))))" "$packet"
check 4608 4608
run 4608 moved_rows

# Copy a nonzero subrange with unequal rows to a nonempty destination.
# Rebase the directory, refuse the next extend without touching the data
# and use the copied bytes after dropping both source tables.
program "(let i (u32 0)
  (unpack (a ok) (push (vector \$packet 3) $small)
  (unpack (b ok2) (push a $large)
  (unpack (c ok3) (push b $empty)
  (let saved (borrow (part c 1 2) (freeze (edit part 2)))
  (discard c
  (unpack (x ok4) (push (vector \$packet 3) $small)
  (unpack (y accepted) (extend x saved)
  (unpack (z refused) (extend y saved)
  (let large_ok (borrow (item z 1) (eq (load (field item data) 512) 99))
  (let end_ok (borrow (item z 2) (eq (len (field item data)) (u32 0)))
  (let start_ok (borrow (item z 0) (eq (field item number) (u32 0)))
     (discard z (and (and accepted (not refused))
          (and large_ok (and start_ok end_ok))))))))))))))))" "$packet"
check 5632 5632
run 5632 moved_range

# The first iteration borrows an empty prefix. The next sees the row that
# was appended after the borrow. Do not infer a zero bound for the edit.
program "(let i (u32 0)
   (let output (loop (rows (vector \$packet 2)) (j (range (u32 2)))
      (let copy (borrow (part rows 0 (len rows)) (edit part 2))
        (discard copy (unpack (more ok) (push rows $small) (next more))))
      (finish rows))
    (let ok (eq (len output) (u32 2)) (discard output ok))))" "$packet"
check 1024 1024
run 1024 previous_iteration

# A helper can return a frozen table to a second factory. Its storage
# stays compact after the caller unpacks the record and edits the slice.
batch='(type batch (shape (record (items (slice $packet)))))
(fn snapshot (export)
  (contract (in) (out (slice $packet)) (require true) (ensure true))
  (body
    (let i (u32 3)
    (unpack (rows ok) (push (vector $packet 100)
      (make $packet (data (edit (bytes 1 "a") 1024)) (number i)))
      (freeze rows)))))
(fn build (export)
  (contract (in) (out $batch) (require true) (ensure true))
  (body (make $batch (items (call snapshot)))))'
program '(unpack (items) (call build)
    (let rows (edit items 100)
       (let ok (borrow (p rows 0)
          (and (eq (field p number) (u32 3))
               (eq (load (field p data) 0) 97)))
         (discard rows ok))))' "$packet $batch"
check 2048 2048
reject 2047 '2048 bytes'
run 2048 compact_return

# A factory returning a mutable table must allow its caller to keep
# growing it, even when the table starts empty.
factory='(type queue (shape (record (items (vector $packet)))))
(fn create (export)
  (contract (in) (out $queue) (require true) (ensure true))
  (body (make $queue (items (vector $packet 2)))))'
program "(unpack (items) (call create)
  (unpack (rows ok) (push items $large)
    (let valid (borrow (p rows 0) (eq (load (field p data) 512) 99))
      (discard rows valid))))" "$packet $factory"
check 3584 3584
run 3584 mutable_return

# Store must never turn into a push at the end of a table. Invalid read,
# write and loan indices must fault before the directory is accessed.
for action in "(discard (store rows 1 $empty) true)" \
              '(let item (load rows (u32 4294967295)) (discard item (discard rows true)))' \
              '(let ok (borrow (p rows 1) true) (discard rows ok))'; do
    program "(unpack (rows added) (push (vector \$packet 2) $empty) $action)" "$packet"
    "$p" --heap-bytes 4096 "$work/input" "$work/packed_fault"
    rc=0
    "$work/packed_fault" || rc=$?
    test "$rc" = 68
    rm "$work/packed_fault"
done

# Reuse one row repeatedly, then resize rows on either side and append.
# A replacement next to a shortened row must preserve its neighbors.
filled="(loop (xs (vector \$packet 12)) (i (range (u32 9)))
    (unpack (ys ok) (push xs $small) (next ys)) (finish xs))"
gapped="(loop (xs $filled) (j (range (u32 10)))
    (if (eq (band j (u32 1)) (u32 0))
        (next (store xs 3 $large))
        (next (store xs 3 $empty)))
    (finish xs))"
program "(let a $gapped
  (let b (store a 4 (make \$packet (data (edit (bytes 1 \"a\") 4)) (number (u32 4))))
  (let right (borrow (r b 4) (eq (load (field r data) 0) 97))
  (let c (store b 7 $large)
  (let d (store c 1 $large)
  (let e (store d 7 (make \$packet (data (edit (fill u8 1 7) 4)) (number (u32 7))))
  (let f (store e 1 (make \$packet (data (edit (fill u8 1 1) 4)) (number (u32 1))))
  (let g (store f 4 (make \$packet (data (edit (fill u8 1 4) 4)) (number (u32 4))))
  (let i (u32 9)
  (unpack (h added) (push g $small)
    (let ok (borrow (part h 0 10) (call valid part (u32 0)))
      (discard h (and right (and added ok))))))))))))))" "$packet"
run 13824 moved_gap

# A range can cross the hole, start exactly after it, or end before it.
# Extend another gapped table from a loan and read it after dropping the source.
program "(let a $gapped
  (let b $gapped
  (let left (borrow (part a 1 3) (edit part 3))
  (let cross (borrow (part a 2 4) (edit part 4))
  (let output (borrow (part a 4 3)
       (unpack (after ok) (extend b part) after))
  (discard a
  (let left_ok (borrow (r left 2) (eq (len (field r data)) (u32 0)))
  (let cross_ok (borrow (r cross 3) (eq (load (field r data) 0) 5))
  (let right_ok (borrow (r output 11) (eq (load (field r data) 0) 6))
  (let kept (borrow (part output 0 9) (call valid part (u32 0)))
    (discard left (discard cross (discard output
       (and kept (and left_ok (and cross_ok right_ok))))))))))))))))" "$packet"
run 23552 gap_ranges

# Moving an entire table inside a record must omit the unused space.
# Read it in place and then detach it from its containing table.
program "(let a $gapped
  (unpack (table ok) (push (vector \$batch 1) (make \$batch (items (freeze a))))
  (let before (borrow (r table 0) (call valid (field r items) (u32 0)))
  (unpack (saved) (load table 0)
    (discard table (and before (call valid saved (u32 0))))))))" "$packet $batch"
run 31232 gap_nested

# Eight rows of 16 words fill a block. Keep two separate holes across
# truncation and copy a subrange that crosses both. Growing row 3 then
# needs 28 words. Only 16 are free at the end, but the holes supply 23.
program '(let initial (loop (rows (vector $packet 8)) (i (range (u32 8)))
    (unpack (more ok) (push rows
      (make $packet (data (edit (fill u8 48 (convert u8 i)) 160)) (number i)))
      (next more))
    (finish rows))
  (let a (store initial 1 (make $packet (data (vector u8 160)) (number (u32 1))))
  (let b (store a 5 (make $packet (data (edit (bytes 4 "five") 160)) (number (u32 5))))
  (let c (truncate b 7)
  (let copy (borrow (part c 1 6) (edit part 6))
  (let changed (store c 3 (make $packet (data (edit (fill u8 160 77) 160)) (number (u32 3))))
  (let old (borrow (r copy 2) (eq (load (field r data) 47) 3))
  (let last (borrow (r copy 5) (eq (load (field r data) 47) 6))
  (let empty_ok (borrow (r changed 1) (eq (len (field r data)) (u32 0)))
  (let large (borrow (r changed 3) (eq (load (field r data) 159) 77))
  (let small (borrow (r changed 5) (eq (load (field r data) 3) 101))
  (let tail (borrow (r changed 6) (eq (load (field r data) 47) 6))
    (discard changed (discard copy
      (and (and old last) (and (and empty_ok large) (and small tail)))))))))))))))))' "$packet"
check 4096 4096
run 4096 scattered_copy

# Exercise repeated edits to one row and scattered edits across the table.
# Both must fit the same budget, including the index and incoming owner.
# Guard the work without a timing threshold. Moving the index during growth
# needs at most 256 words. Shifting distant rows would exceed that limit.
lib=$(dirname "$p")/lib
for case_name in resize scatter; do
    "$p" --init "$dir/$case_name.draft" > "$work/input"
    check 139264 139264
    reject 139263 '139264 bytes'
    run 139264 "$case_name"

    "$lib/lower.sh" 139264 "$work/input" > "$work/lowered.apace"
    APACE_AUTHOR_BUILD="$lib" "$lib/apace-author" focus "$work/lowered.apace" io_copy_words > "$work/focus"
    base=$(awk 'NR == 1 { print $2 }' "$work/focus")
    APACE_AUTHOR_BUILD="$lib" "$lib/apace-author" change "$work/lowered.apace" > "$work/guarded.apace" <<EOF_GUARD
(change $base
  (set io_copy_words
    (contract (in (dst u32) (to u32) (src u32) (from u32) (count u32))
      (out bool) (require (or (not (eq dst src)) (le count (u32 256)))) (ensure true))))
EOF_GUARD
    "$p" --canonical "$work/guarded.apace" "$work/guarded_$case_name"
    "$work/guarded_$case_name"
done

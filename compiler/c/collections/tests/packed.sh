# Sourced by run.sh. 99 one-byte payloads and a 1024-byte payload occupy
# 755 words including the row index. The helper also has a growth charge.
case_name=messages
"$p" --init "$dir/../messages.draft" > "$work/input"
check 7168 7168
reject 7167 '7168 bytes'
run 7168 messages

# Move a long suffix in both directions. A block boundary falls inside the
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

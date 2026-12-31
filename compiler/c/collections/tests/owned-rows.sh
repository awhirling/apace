# Sourced by run.sh. Rows own dynamic buffers and frozen slices.
case_name=alphabet
"$p" --init "$dir/../alphabet.draft" > "$work/input"
check 2560 2560
reject 2559 '2560 bytes'
"$p" --canonical --heap-bytes 2560 "$work/input" "$work/alphabet"
printf 'abcdefghijklmnopqrstuvwxyz\n' > "$work/expected"
"$work/alphabet" > "$work/actual"
cmp "$work/expected" "$work/actual"

entry='(type entry (shape (record (tag u8) (data (vector u8)))))'
row='(make $entry (tag 7) (data (edit (bytes 5 "hello") 8)))'
program "(unpack (xs ok) (push (vector \$entry 25) $row)
    (let item (load xs 0)
      (discard xs
        (let good (and ok (and (eq (field item tag) 7)
             (and (eq (limit (field item data)) (u32 8))
                  (eq (load (field item data) 4) 111))))
          (discard item good)))))" "$entry"
check 1024 1024
reject 1023 '1024 bytes'
run 1024 one
program "(unpack (xs ok) (push (vector \$entry 25) $row)
    (let good (borrow (item xs 0)
       (and (eq (field item tag) 7)
        (and (eq (limit (field item data)) (u32 8))
           (borrow (tail (field item data) 2 3) (eq (at tail 2) 111)))))
      (discard xs good)))" "$entry"
check 1024 1024
run 1024 lent
program "(unpack (xs ok) (push (vector \$entry 25) $row)
    (borrow (item xs 0) (discard xs true)))" "$entry"
reject 1024 'borrowed vector'

# Nested vectors, ordinary fields and packed booleans. Read the second
# group through two loans, then detach both levels and drop the originals.
deep='(type group (shape (record (batch (vector $leaf)))))
(type leaf (shape (record (key u8) (flags (vector bool)))))
(fn create (export)
  (contract (in (flag bool)) (out $group) (require true)
    (ensure (eq (len (field result batch)) (u32 1))))
  (body
    (unpack (flags ok) (push (vector bool 6) flag)
    (unpack (items added) (push (vector $leaf 3) (make $leaf (key 2) (flags flags)))
      (make $group (batch items))))))'
program '(unpack (a one) (push (vector $group 2) (call create false))
   (unpack (b two) (push a (call create true))
   (let good (borrow (g b 1)
      (borrow (e (field g batch) 0)
        (and (eq (field e key) 2) (load (field e flags) 0))))
   (let item (load b 1)
     (discard b (let child (load (field item batch) 0)
        (discard item (let saved (and good (load (field child flags) 0))
          (discard child saved)))))))))' "$deep"
check 1536 1536
reject 1535 '1536 bytes'
run 1536 deep_table

# The two entries have different logical limits. The width accommodates
# both. Mutating a detached row cannot change its source until store.
big='(make $entry (tag 8) (data (edit (bytes 6 "second") 13)))'
program "(unpack (a one) (push (vector \$entry 2) $row)
    (unpack (b two) (push a $big)
    (unpack (tag data) (load b 0)
    (let edited (store data 0 90)
    (let before (borrow (item b 0) (eq (load (field item data) 0) 104))
    (let c (store b 1 (make \$entry (tag tag) (data edited)))
    (let after (borrow (item c 1)
      (and (eq (limit (field item data)) (u32 8)) (eq (load (field item data) 0) 90)))
        (discard c (and before after)))))))))" "$entry"
check 1024 1024
run 1024 replace_row

# Propagate a limit through a read and a differently named destination
# field. 20 * (2 header + 1 tag + 4 payload) words require two blocks.
other='(type other (shape (record (x (vector u8)) (key u8))))'
program "(unpack (src_rows ok) (push (vector \$entry 1) $big)
    (unpack (tag data) (load src_rows 0)
    (discard src_rows
      (unpack (rows added) (push (vector \$other 20) (make \$other (x data) (key tag)))
        (let good (borrow (item rows 0)
            (and (eq (limit (field item x)) (u32 13)) (eq (load (field item x) 5) 100)))
          (discard rows good))))))" "$entry $other"
check 2048 2048
reject 2047 '2048 bytes'
run 2048 propagated

# Freeze, extend from a loan with a nonzero start and edit independently.
program "(unpack (a one) (push (vector \$entry 2) $row)
    (unpack (b two) (push a $big)
    (let other (borrow (subrows b 1 1) (edit subrows 2))
    (discard b
      (let frozen (freeze other)
      (unpack (v ok) (extend (vector \$entry 1) frozen)
       (let good (borrow (r v 0)
           (and (eq (len (field r data)) (u32 6)) (eq (load (field r data) 5) 100)))
         (discard v good))))))))" "$entry"
check 1024 1024
run 1024 transferred_rows

# Refusal consumes the incoming row too. Repeating it would exhaust all
# slots if the temporary owner were kept alive. The original row survives.
program "(unpack (a ok) (push (vector \$entry 1) $row)
    (let b (loop (state a) (i (range (u32 40)))
        (unpack (after accepted) (push state $big) (next after))
        (finish state))
    (unpack (c refused) (push b $big)
    (let good (borrow (item c 0)
        (and (not refused) (and (eq (field item tag) 7) (eq (load (field item data) 4) 111))))
      (discard c good)))))" "$entry"
check 1024 1024
run 1024 full_rows
program "(unpack (a ok) (push (vector \$entry 1) $big)
    (unpack (b added) (push (truncate a 0) $row)
      (let good (borrow (item b 0)
          (and (eq (limit (field item data)) (u32 8)) (eq (len (field item data)) (u32 5))))
        (discard b good))))" "$entry"
check 1024 1024
run 1024 refill_rows
program '(unpack (xs ok) (push (vector $entry 1) (make $entry (tag 0) (data (vector u8 0))))
    (let item (load xs 0) (discard xs
      (let empty (eq (limit (field item data)) (u32 0)) (discard item empty)))))' "$entry"
check 512 512
run 512 empty_field

# The loan keeps the containing table alive. A field can be edited to
# make a new owner but the borrowed binding itself cannot be transferred.
program "(unpack (xs ok) (push (vector \$entry 1) $row)
    (let owned (borrow (item xs 0) item) (discard owned (discard xs ok))))" "$entry"
reject 1024 'borrowed row cannot escape'
program "(unpack (xs ok) (push (vector \$entry 1) $row)
    (borrow (item xs 0) (discard (field item data) true)))" "$entry"
reject 1024 'unpack the record'
program "(let item $row (unpack (xs ok) (push (vector \$entry 0) item)
    (discard xs (discard item true))))" "$entry"
reject 1024 'already moved'
program "(unpack (xs ok) (push (vector \$entry 1) $row)
    (let item (load xs 0) (discard xs true)))" "$entry"
reject 1024 'Return or discard'
program "(unpack (xs ok) (push (vector \$entry 1) $row)
    (let ys (store xs 0 (vector u8 4)) (discard ys true)))" "$entry"
reject 1536 'Expected an owned entry record'
program "(unpack (xs ok) (push (vector \$entry 1) $row)
    (let rows (freeze xs) (let dst (fill u8 1 0) (let x (copy dst 0 rows) true))))" "$entry"
reject 1024 'cannot be copied into a fixed array'
program true '(type recursive (shape (record (rows (vector $recursive)))))'
reject 0 'Cyclic record element layout'

# A 513-byte child crosses a storage block. Its packed row uses 132
# words. The table and input use two blocks each, plus one growth block.
# After insertion the loan and scratch fit below that peak. Loading
# a separate row while holding scratch raises the peak to six blocks.
long_row='(make $entry (tag 1) (data (edit (put (fill u8 513 5) (u32 512) 99) 513)))'
for mode in loan load; do
    read_row='(borrow (item rows 0) (eq (load (field item data) 512) 99))'
    bound=2560
    if [ "$mode" = load ]; then
        read_row='(let item (load rows 0)
            (let ok (eq (load (field item data) 512) 99) (discard item ok)))'
        bound=3072
    fi
    program "(unpack (rows added) (push (vector \$entry 1) $long_row)
        (let scratch (edit (bytes 1 \"x\") 1) (let valid $read_row
            (discard scratch (discard rows valid)))))" "$entry"
    check "$bound" "$bound"
    reject "$((bound - 1))" "$bound bytes"
    run "$bound" "large_$mode"
done

# Size a table using a guarded runtime limit. Check word-index overflow
# again after incorporating the child payload.
program '(unpack (rows ok) (push (vector $entry 4)
       (make $entry (tag 1) (data (vector u8 (min used (u32 513))))))
    (let equal (borrow (item rows 0) (eq (limit (field item data)) used))
       (discard rows equal)))' "$entry"
check 5632 5632
reject 5631 '5632 bytes'
run 5632 runtime_limit
program '(unpack (rows ok) (push (vector $entry (u32 1073741825))
       (make $entry (tag 1) (data (vector u8 8))))
    (discard rows true))' "$entry"
reject 511999999999 'word index range'

# A nested record owns a frozen table of frozen strings. Borrow through
# all layers, then read the children after releasing each parent.
types='(type part (shape (record (label_bytes (slice u8)))))
(type meta (shape (record (parts (slice $part)))))
(type document (shape (record (key u32) (extra $meta))))'
program '(unpack (a one) (push (vector $part 2)
    (make $part (label_bytes (freeze (edit (bytes 2 "hi") 2)))))
  (unpack (b two) (push a
    (make $part (label_bytes (freeze (edit (bytes 5 "world") 5)))))
  (unpack (table reached)
    (push (vector $document 1)
      (make $document (key (u32 7)) (extra (make $meta (parts (freeze b))))))
    (let borrowed (borrow (d table 0)
       (borrow (x (field (field d extra) parts) 1)
         (let block (fill u8 8 0)
         (let text (copy block 1 (field x label_bytes))
           (eq (at text 5) 100)))))
    (let doc (load table 0)
    (discard table
      (let item (at (field (field doc extra) parts) 1)
        (discard doc (let ok (eq (at (field item label_bytes) 3) 108)
          (discard item (and borrowed ok)))))))))))' "$types"
check 1024 1024
run 1024 frozen_levels

#!/bin/sh
# Exercise the public authoring, checking and linking path on either host.
set -eu
umask 077
export LC_ALL=C
dir=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
p=$1
work=$(mktemp -d "${TMPDIR:-/tmp}/apace-vectors.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

check() {
    "$p" --heap-bytes "$1" --check "$work/input" > "$work/log" 2> "$work/error" || {
        cat "$work/error" >&2
        exit 1
    }
    grep -Fxq 'Compiled successfully.' "$work/log"
    grep -Fq "Vector storage bound: $2 bytes" "$work/error"
}
reject() {
    rc=0
    "$p" --check --heap-bytes "$1" "$work/input" > "$work/log" 2> "$work/error" || rc=$?
    if [ "$rc" != 1 ] || [ -s "$work/log" ] || ! grep -Fq "$2" "$work/error"; then
        echo "Expected '$2' from $case_name." >&2
        cat "$work/error" >&2
        exit 1
    fi
}
program() {
    case_name=$1
    cat > "$work/draft" <<EOF
(apace 0)
${2:-}
(fn test (export run)
  (contract (in (src (array u8 0)) (used u32))
    (out (pair u8 (pair (array u8 0) u32))) (require true) (ensure true))
  (body (pair (if $1 0 1) (pair src used))))
EOF
    "$p" --init "$work/draft" > "$work/input"
}
run() {
    "$p" --canonical --heap-bytes "$1" "$work/input" "$work/$2"
    "$work/$2"
}
for case_name in grow types slices owners; do
    case $case_name in
        owners) file="$dir/owners.draft"; bound=1536 ;;
        grow) file="$dir/grow.draft"; bound=1536 ;;
        types) file="$dir/types.draft"; bound=1536 ;;
        slices) file="$dir/slices.draft"; bound=1024 ;;
    esac
    "$p" --init "$file" > "$work/input"
    check "$bound" "$bound"
    reject "$((bound - 1))" 'above the'
    run "$bound" "$case_name"
done

# Each position stays tied to its input, including when types coincide.
two='(fn advance (export)
    (contract (in (a (vector u8)) (b (vector u8)))
      (out (pair (same a) (same b))) (require true) (ensure true))
    (body (pair a b)))'
program '(let a (vector u8 1) (let b (vector u8 1) (unpack (x y) (call advance a b) (discard y (discard x true)))))' "$two"
check 1024 1024
run 1024 two
program '(let a (vector u8 1) (unpack (x y) (call advance a a) (discard x (discard y true))))' "$two"
reject 1024 'already moved'
program '(let a (vector u8 1) (let b (vector u8 1) (unpack (x y) (call advance a b) (discard a (discard y true)))))' "$two"
reject 1024 'already moved'
program '(let a (vector u8 1) (let b (vector u8 1) (unpack (x y) (call advance a b) (discard x true))))' "$two"
reject 1024 'Return or discard'
program '(let a (vector u8 1) (let b (vector u8 1) (borrow (r a 0 0) (unpack (x y) (call advance a b) (discard x (discard y true))))))' "$two"
reject 1024 'borrowed vector'
program true "$(printf '%s\n' "$two" | sed 's/(pair a b)/(pair b a)/')"
reject 1024 'original owners'
program true "$(printf '%s\n' "$two" | sed 's/(pair a b)/(pair a (vector u8 1))/')"
reject 1024 'original owners'
program true "$(printf '%s\n' "$two" | sed 's/(pair a b)/(if true (pair a b) (pair b a))/')"
reject 1024 'same owners'
program true "$(printf '%s\n' "$two" | sed 's/(same b)/(same a)/')"
reject 1024 'parameter order'
program true "$(printf '%s\n' "$two" | sed 's/(pair a b)/a/')"
reject 1024 'one successor'
program '(unpack (x y) (call advance (vector bool 1) (vector u8 1)) (discard x (discard y true)))' "$two"
reject 1024 'Wrong vector element type'

# A read loan from a third owner can accompany two moves. The temporary
# allocation in the callee counts in addition to all three caller blocks.
mixed='(fn write_both (export)
    (contract (in (a (vector u8)) (input (slice u8)) (b (vector u8)))
      (out (pair (same a) (same b))) (require true) (ensure true))
    (body
      (let temp (edit (bytes 1 "t") 1)
        (unpack (x ok) (push a (at input 0))
          (unpack (y ready) (push b (at input 1))
            (discard temp (pair x y)))))))'
program '(let data (edit (bytes 2 "ab") 2)
    (let a (vector u8 1)
    (let b (vector u8 1)
      (let good (borrow (part data 0 2)
          (unpack (x y) (call write_both a part b)
            (let correct (and (eq (load x 0) 97) (eq (load y 0) 98))
              (discard x (discard y correct)))))
        (discard data good)))))' "$mixed"
check 2048 2048
reject 2047 '2048 bytes'
run 2048 mixed

# One process using record projections, native views, distinct owners and
# both directions of the fixed-array / collection transfer.
case_name=packet
"$p" --init "$dir/../packet.draft" > "$work/input"
check 1024 1024
reject 1023 '1024 bytes'
"$p" --canonical --heap-bytes 1024 "$work/input" "$work/packet"
printf 'hello world\n' > "$work/expected"
"$work/packet" > "$work/actual"
cmp "$work/expected" "$work/actual"

# A guarded native view parameter can fund an edit. A word view that
# reaches the next block must include the old allocation during growth.
program '(let words (fill u32 130 (u32 44)) (call check_range (view words 1 129)))' \
    '(fn check_range (export)
       (contract (in (items (view u32))) (out bool)
         (require (le (len items) (u32 129))) (ensure true))
       (body
         (let data (edit items (len items))
           (let value (load data 128) (discard data (eq value (u32 44)))))))'
check 1536 1536
reject 1535 '1536 bytes'
run 1536 word_view
program '(let base (fill u8 8192 1)
    (let xs (fill_at base 2 5 42)
    (let part (view xs 2 5)
    (let v (edit part (len part))
    (let ok (eq (load v 4) 42) (discard v ok))))))'
check 512 512
run 512 bounded_view

# Use the array returned by the process library directly, without an as
# annotation. The length of the view bounds the new vector.
program '(let arg (call io_arg (u32 0))
    (let path (view (first arg) 0 (min (second arg) (u32 512)))
    (let bytes (edit path (len path))
    (let ok (eq (load bytes 0) (at path 0)) (discard bytes ok)))))'
check 512 512
run 512 argument_view

# No heap mode is necessary for the fixed-storage operations. They must
# give identical results with the collection checker enabled at zero bytes.
program '(let x (bytes 4 "abcd")
    (let v (view x 1 2)
    (let y (copy x 0 v)
    (let z (fill_at y 3 1 33)
       (and (eq (at z 0) 98) (eq (at z 3) 33))))))'
"$p" "$work/input" "$work/ordinary"
"$work/ordinary"
check 0 0
run 0 fixed

program '(let x (fill u8 2 0) (let v (vector u8 1)
    (let y (copy x 0 v) (discard v true))))'
reject 512 'Borrow or freeze'
program '(let x (fill u8 3 0) (let v (edit (view x 1 2) 2)
    (borrow (r v 0 2) (let y (copy x 0 r) (discard v true)))))'
reject 512 'borrowed vector'

# Check the full destination range, including an empty one past the end.
bad_range() {
    program "(let x (fill u8 2 0) (let s (freeze (edit (view x 0 $2) 2))
        (let y (copy x $1 s) true)))"
    "$p" --heap-bytes 512 "$work/input" "$work/bad-copy"
    status=0
    "$work/bad-copy" > "$work/out" 2> "$work/err" || status=$?
    test "$status" = 71 && test ! -s "$work/out" && test ! -s "$work/err" || exit 1
    rm "$work/bad-copy"
}
bad_range 1 2
bad_range 3 0

case_name=reverse
"$p" --init "$dir/../reverse.draft" > "$work/input"
reject 15871 '15872 bytes'
"$p" --heap-bytes 15872 "$work/input" "$work/reverse"
for n in 0 1 511 512 513 8191; do
    arg=$(awk -v n="$n" 'BEGIN {for(i=0;i<n;i++) printf "%c",65+i%26}')
    awk -v n="$n" 'BEGIN {for(i=n-1;i>=0;i--) printf "%c",65+i%26}' > "$work/expected"
    "$work/reverse" "$arg" > "$work/actual"
    cmp "$work/expected" "$work/actual"
done

# An empty collection claims no blocks. Sequential and alternative lifetimes
# share a budget. A 513-byte limit charges the old block during replacement.
program '(unpack (v ok) (push (vector u8 0) 42) (discard v (not ok)))'
check 0 0
run 0 empty
program '(discard (vector u8 512) (if true (discard (vector u32 128) true) (discard (vector bool 512) false)))'
check 512 512
program '(let v (vector u8 513) (discard v true))'
reject 1024 '1536 bytes'
if "$p" --heap-bytes 1024 "$work/input" "$work/refused" 2> "$work/error"; then exit 1; fi
test ! -e "$work/refused"
if "$p" --check "$work/input" > "$work/log" 2> "$work/error"; then exit 1; fi
grep -Fq -- '--heap-bytes' "$work/error"
for bad in -1 1.5 01 512000000000; do
    if "$p" --heap-bytes "$bad" --check "$work/input" > "$work/log" 2> "$work/error"; then exit 1; fi
done
program '(let v (vector u32 1) (let ok (call helper) (discard v ok)))' \
    '(fn helper (export) (contract (in) (out bool) (require true) (ensure true))
        (body (discard (vector u8 512) true)))'
check 1024 1024
reject 512 '1024 bytes'
program '(discard (vector u32 (min used (u32 129))) true)'
check 1536 1536
program '(discard (vector u32 used) true)'
reject 1536 'above the'
# The guard must run before entering the body, even on a private call.
program '(call guarded (u32 513))' \
    '(fn guarded (export) (contract (in (n u32)) (out bool)
        (require (le n (u32 512))) (ensure true))
        (body (discard (vector u8 n) true)))'
check 512 512
"$p" --heap-bytes 512 "$work/input" "$work/guarded"
rc=0
"$work/guarded" || rc=$?
test "$rc" = 68

# The caller retains a block while a helper edits an immutable slice.
program '(let rows (freeze (edit (bytes 3 "abc") 3)) (call copy_rows rows))' \
    '(fn copy_rows (export) (contract (in (rows (slice u8))) (out bool)
        (require (le (len rows) (u32 512))) (ensure true))
        (body (discard (edit rows (len rows)) true)))'
check 1024 1024
reject 1023 '1024 bytes'
run 1024 copy_rows

# Only guaranteed facts may lower the admission bound.
program '(if (le used (u32 512)) (discard (vector u8 used) true) false)'
check 512 512
program '(if (gt used (u32 512)) false (discard (vector u8 used) true))'
check 512 512
program '(and (gt (u32 513) used) (discard (vector u8 used) true))'
check 512 512
program '(if (and (le used (u32 513)) (le used (u32 512))) (discard (vector u8 used) true) true)'
check 512 512
program '(if (le used (u32 512)) true (discard (vector u8 used) true))'
reject 512 'above the'
program '(let ok (if (le used (u32 512)) true false) (discard (vector u8 used) ok))'
reject 512 'above the'
program '(if (or (le used (u32 512)) true) (discard (vector u8 used) true) false)'
reject 512 'above the'
program '(if (le used (u32 513)) (if (eq used (u32 1)) true (discard (vector u8 used) true)) true)'
check 1536 1536
program '(discard (vector u8 (min (u32 512) used)) true)'
check 512 512
program '(let v (vector u8 1) (discard v (eq (len v) (u32 0))))'
reject 512 'already moved'
program '(let v (vector u8 1) (unpack (x ok) (push v (load v 0)) (discard x ok)))'
reject 512 'already moved'
program '(let v (vector u8 1) (let copy v (discard copy (discard v true))))'
reject 512 'already moved'
program '(let v (vector u8 1) true)'
reject 512 'Return or discard'
program '(let v (vector u8 1) (if true (discard v true) false))'
reject 512 'different owners'
program '(let v (vector u8 1) (or true (discard v false)))'
reject 512 'different owners'
program '(let v (vector u8 1) (borrow (part v 0 0) (discard v true)))'
reject 512 'borrowed vector'
program '(let v (vector u8 1) (borrow (part v 0 0) (let escaped part (discard v true))))'
reject 512 'cannot escape'
program '(let v (vector u8 1) (loop (x true) (i (range (u32 1))) (stop x) (finish (discard v x))))'
reject 512 'different owners'
program '(let v (vector u8 1) (loop (x v) (i (range (u32 1))) (next (discard x (vector u8 1))) (finish (discard x true))))'
reject 512 'original owner'
program '(let v (vector u8 1) (eq (field v slot) (u32 0)))'
reject 512 'cannot be copied'
program '(let v (vector u8 1) (let x (first (push v 42)) (discard x true)))'
reject 512 'cannot be copied'
program '(let v (vector bool 1) (let x (call wrong v) (discard x true)))' \
    '(fn wrong (export) (contract (in (v (vector bool))) (out (same v)) (require true) (ensure true))
        (body (discard v (vector bool 1))))'
reject 512 'original input owner'
program '(call io_resize (u32 0) (u32 1))'
reject 512 'Raw scratch'
program '(call io_copy_words (u32 0) (u32 0) (u32 0) (u32 0) (u32 0))'
reject 512 'Raw scratch'
program '(call io_buffer_open (u32 0) (u32 1))'
reject 512 'Raw scratch'
program '(let cv_fake true cv_fake)'
reject 512 'private'
program '(discard (vector u8 1) true)'
sed 's/(label io_fetch)/(label changed)/' "$work/input" > "$work/changed"
mv "$work/changed" "$work/input"
reject 512 'Modified or duplicated'
many=$(awk 'BEGIN {
    for(i=1;i<=17;i++) printf "(let v%d (vector u8 1) ",i
    for(i=1;i<=17;i++) printf "(discard v%d ",i
    printf "true"
    for(i=1;i<=34;i++) printf ")"
}')
program "$many"
reject 65536 '16'
for body in '(let v (vector u8 1) (let b (load v 0) (discard v true)))' \
    '(let data (fill u8 2 0) (discard (edit data 1) true))' \
    '(discard (truncate (vector bool 1) 1) true)' \
    '(let v (vector u8 1) (let b (borrow (r v 1 0) true) (discard v b)))'; do
    program "$body"
    "$p" --heap-bytes 512 "$work/input" "$work/fault"
    rc=0
    "$work/fault" || rc=$?
    test "$rc" = 68
    rm "$work/fault"
done
. "$dir/records.sh"
. "$dir/rows.sh"
. "$dir/owned-rows.sh"
. "$dir/packed.sh"
echo 'Dynamic collection ownership, execution and storage budgets passed.'

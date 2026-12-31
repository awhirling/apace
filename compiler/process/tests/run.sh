#!/bin/sh
# Compile the same Apace application on each host and compare observable behavior.
set -eu
umask 077
export LC_ALL=C
if [ "$#" -lt 1 ] || [ "$#" -gt 2 ] || [ ! -x "$1" ]; then
    echo "Usage: $0 STREAM_COMPILER [PROCESS_TOOLS]" >&2
    exit 2
fi
case $1 in /*) compiler=$1 ;; *) compiler=$PWD/$1 ;; esac
tmp=${TMPDIR:-/tmp}
case $tmp in /*) ;; *) tmp=$PWD/$tmp ;; esac
work=$(mktemp -d "$tmp/apace-process-tests.XXXXXXXX")
holder=
cleanup() {
    if [ -n "$holder" ]; then
        kill "$holder" 2>/dev/null || :
        wait "$holder" 2>/dev/null || :
    fi
    rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
dir=$(CDPATH='' cd -P "$(dirname "$0")/.." && pwd)
if [ "$#" = 2 ]; then
    tools=$2
else
    tools="$work/process tools"
    "$dir/build.sh" "$compiler" "$tools"
fi
{
    echo '(apace 0)'
    cat "$dir/import.apace" "$dir/io.apace" "$dir/stat.apace" "$dir/tests/cases.apace"
} > "$work/test.apace"
build="$tools/apace-process"
"$dir/../c/collections/tests/run.sh" "$build"
app="$work/process cases"
"$build" "$work/test.apace" "$app"

# Start from a named draft too. init must resolve io_argc and add the
# process import alongside the library, with no hand-written IDs.
cat > "$work/count.draft" <<'EOF'
(apace 0)
(fn count_arguments (export run)
  (contract (in (input (array u8 0)) (used u32))
    (out (pair u8 (pair (array u8 0) u32))) (require true) (ensure true))
  (body (pair (convert u8 (call io_argc)) (pair (bytes 0 "") (u32 0)))))
EOF
"$build" --init "$work/count.draft" > "$work/count.apace"
"$build" "$work/count.apace" "$work/count"

# An edit can contain quoted bytes and span source lines. Report compiler
# offsets against that input, including the shorter, unexpanded literal.
sed '/(label count_arguments)/s/(pair (convert u8 (call io_argc))/\
    (pair (at (bytes 5 "abc") (u32 0))/' "$work/count.apace" > "$work/quoted.apace"
test "$("$build" --check "$work/quoted.apace")" = 'Compiled successfully.'
sed 's/(bytes 5 "abc") (u32 0)/(bytes 5 "abc") (u32 4294967296)/' "$work/quoted.apace" > "$work/bad.apace"
check_location() {
    file=$1
    shift
    location=$(awk 'index($0, "4294967296") { print NR ":" index($0, "4294967296") }' "$file")
    status=0
    "$build" --check "$@" "$file" > "$work/out" 2> "$work/err" || status=$?
    test "$status" = 1
    test ! -s "$work/out"
    grep -Fq "$file:$location: A u32 literal cannot exceed 4294967295." "$work/err"
}
check_location "$work/bad.apace"
export APACE_AUTHOR_BUILD="$tools/lib"
"$tools/lib/apace-author" canon "$work/bad.apace" > "$work/bad.canon"
check_location "$work/bad.canon" --canonical

# Two private arrays together exceed the aggregate limit of both B and C.
# The process compiler can check them without linking or running anything.
{
    cat "$work/count.apace"
    sed 's/268423120/240000000/g' "$dir/linux/tests/reserve.apace"
} > "$work/large.apace"
"$tools/lib/apace-author" canon "$work/large.apace" > "$work/large.canon"
if "$compiler" < "$work/large.canon" > /dev/null 2> "$work/err"; then exit 1; fi
test "$("$build" --check - < "$work/large.apace")" = 'Compiled successfully.'
test "$("$build" --canonical --check "$work/large.canon")" = 'Compiled successfully.'
status=0
"$build" --check "$work/count.apace" "$work/unwanted" > "$work/out" 2> "$work/err" || status=$?
test "$status" = 2
test ! -e "$work/unwanted"

# The three 192 MiB frames fit when siblings reuse storage. Skip the large
# fills at runtime. Smaller calls exercise fresh zeros, borrowed parameters
# and results retained by a caller across later calls.
"$build" --init "$dir/tests/frames.draft" > "$work/frames.apace"
"$build" "$work/frames.apace" "$work/frames"
"$work/frames"

# The disconnected reserve almost fills the process budget. Connecting it
# through the last permitted use must fail even though the body never calls it.
{
    printf '(apace 0)\n'
    cat "$dir/import.apace"
    sed 's/268423120/268435000/g' "$dir/linux/tests/reserve.apace"
    awk '
        /\(label application\)/ {
            for (i=1; i<=253; i++) pad=pad "(use alias" i " @00000000000000000000000000000001) "
            sub(/\(let data /, pad "(let data ")
        }
        {print}
    ' "$dir/linux/tests/calls.apace"
} > "$work/separate"
"$build" --canonical --check "$work/separate" > /dev/null
sed 's/(let data /(use reserve @07e2d60a3d733bb53099ced1cbe05196) (let data /' "$work/separate" > "$work/connected"
sed 's/(let data /(use extra @00000000000000000000000000000001) (let data /' "$work/connected" > "$work/excess"
sed '/(label reserve)/s/(body /(body (use cycle @07e2d60a3d733bb53099ced1cbe05196) /' "$work/separate" > "$work/cycle"
sed 's/268435000/268435457/' "$work/separate" > "$work/huge"
check_frame_error() {
    status=0
    "$tools/lib/compiler" < "$1" > "$work/out" 2> "$work/err" || status=$?
    test "$status" = 1 && test ! -s "$work/out" || exit 1
    od -An -tu1 "$work/err" | awk -v category="$2" -v detail="$3" '
        NF { n++; ok = NF == 9 && $1 == category && $6 == detail && !$7 && !$8 && !$9 }
        END { exit !(n == 1 && ok) }
    '
}
check_frame_error "$work/connected" 4 8
check_frame_error "$work/excess" 4 6
check_frame_error "$work/cycle" 2 0
check_frame_error "$work/huge" 4 8

"$build" --init "$dir/tests/scratch.draft" > "$work/scratch.apace"
"$build" "$work/scratch.apace" "$work/scratch"
"$work/scratch"

"$build" --init "$dir/tests/buffers.draft" > "$work/buffers.apace"
"$build" "$work/buffers.apace" "$work/buffers"
"$work/buffers"

# Allow a header and one data record. Simulate a failed resize while
# byte 513 would still fit the logical limit. Reuse the surviving block.
author=$tools/lib/apace-author
"$author" focus "$work/buffers.apace" io_resize > "$work/focus"
base=$(awk 'NR == 1 { print $2 }' "$work/focus")
"$author" change "$work/buffers.apace" > "$work/refused.apace" <<EOF
(change $base
  (set io_resize
    (body (and (le count (u32 2)) (eq (call io_request (u32 25) id count) (u32 0)))))
  (set entry
    (body
      (let ok
        (match (call io_buffer_open (u32 513))
          (none false)
          ((some id)
            (and (call io_buffer_extend id (fill u8 8192 65) (u32 512))
            (and (not (call io_buffer_push id 66))
            (and (call has_length id (u32 512))
            (and (call has_byte id (u32 511) 65)
            (and (call io_buffer_truncate id (u32 511))
            (and (call io_buffer_push id 67)
            (and (call has_byte id (u32 511) 67)
                 (call io_buffer_close id))))))))))
        (pair (if ok 0 1) (pair input (u32 0)))))))
EOF
"$build" "$work/refused.apace" "$work/refused"
"$work/refused"

# Seek to 4 GiB - 1 and 4 GiB without writing a large file. The first
# position has a low word of UINT_MAX. Dropping the second's high word
# would read A instead of EOF. Failed seeks must leave input untouched.
"$build" --init "$dir/tests/seek.draft" > "$work/seek.apace"
"$build" "$work/seek.apace" "$work/seek"
printf AB > "$work/data"
"$work/seek" < "$work/data"
printf AB | cmp - "$work/data"
printf AB | "$work/seek" pipe
"$build" --init "$dir/tests/file-limit.draft" > "$work/file-limit.apace"
"$build" "$work/file-limit.apace" "$work/file-limit"
(ulimit -f 0 && "$work/file-limit")
# Shells use either 512 or 1,024 bytes per block.
(ulimit -f 1 && "$work/file-limit" limited)
"$build" --init "$dir/show.draft" > "$work/show.apace"
"$build" --canonical "$work/show.apace" "$work/show"
"$work/show" "$work/test.apace" <&- > "$work/shown"
cmp "$work/test.apace" "$work/shown"
ln -s test.apace "$work/alias"
if "$work/show" "$work/alias" > "$work/partial"; then exit 1; fi
test ! -s "$work/partial"

reject() {
    if "$build" "$1" "$2" > "$work/out" 2> "$work/err"; then
        echo "Unexpected build success for $1" >&2
        exit 1
    fi
    test -s "$work/err"
}
# These are valid B programs. Require both the driver and the underlying
# compiler to reject lookalike imports and either nonzero stream capacity.
sed '2s/4294967295/0/' "$work/count.apace" > "$work/changed.apace"
sed 's/@00000000000000000000000000000001/@00000000000000000000000000000002/g' \
    "$work/count.apace" > "$work/id.apace"
sed 's/(input (array u8 0))/(input (array u8 1))/' "$work/count.apace" > "$work/input.apace"
sed 's/(out (pair u8 (pair (array u8 0)/(out (pair u8 (pair (array u8 1)/; s/(fill u8 0 0)/(fill u8 1 0)/' \
    "$work/count.apace" > "$work/output.apace"
for file in "$work/changed.apace" "$work/id.apace" "$work/input.apace" "$work/output.apace" \
    "$dir/../fixtures/words.apace"; do
    "$compiler" < "$file" > /dev/null
    if "$build" --check "$file" > "$work/out" 2> "$work/err"; then exit 1; fi
    test ! -s "$work/out"
    test -s "$work/err"
    reject "$file" "$work/rejected"
    test ! -e "$work/rejected"
    status=0
    "$tools/lib/compiler" < "$file" > "$work/out" 2> "$work/err" || status=$?
    test "$status" = 1
    test ! -s "$work/out"
    test "$(wc -c < "$work/err")" -eq 9
done
printf keep > "$work/existing"
reject "$work/test.apace" "$work/existing"
test "$(cat "$work/existing")" = keep
ln -s missing "$work/link"
reject "$work/test.apace" "$work/link"
test -L "$work/link"
test ! -e "$work/missing"

cd "$work"
expect_status() {
    expected=$1
    shift
    status=0
    "$app" "$@" || status=$?
    if [ "$status" -ne "$expected" ]; then
        echo "Process case ${1:-no-argument} exited $status, expected $expected" >&2
        exit 1
    fi
}

# argc includes argv[0]. Preserve the largest status, then check the
# ordinary B narrowing fault when one more argument no longer fits.
(
    app="$work/count"
    set --
    while [ "$#" -lt 254 ]; do set -- "$@" x; done
    expect_status 255 "$@"
    expect_status 70 "$@" x
)

# Empty, whitespace, maximum and oversized arguments. The process entry
# never reads stdin on its own and must preserve a nonzero application status.
expect_status 64 < /dev/null
long=$(dd if=/dev/zero bs=8191 count=1 2>/dev/null | tr '\000' x)
test "${#long}" = 8191
for value in '' "$(printf 'a b\nc')" "$long"; do
    expect_status 23 a '' "$value" <&- > out 2> err
    printf '%s' "$value" | cmp - out
    printf '!' | cmp - err
done
expect_status 0 o "${long}y"

# A full scratch block with little-endian words at offsets 1 and 8188.
# The only write that should succeed ends exactly at the end of the array.
{
    printf 'xabcd'
    dd if=/dev/zero bs=8183 count=1 2>/dev/null
    printf '\376\377\377\377'
} > block
expect_status 0 b < block > out
printf xxy | cmp - out
cat block block > input
printf '\000\377\015\012\200' >> input
cat input | expect_status 0 c > out
cmp input out
expect_status 0 c < /dev/null > out
test ! -s out
expect_status 3 c < input >&-
(
    trap '' XFSZ
    ulimit -f 1
    expect_status 3 c < input > partial
)
test -s partial
test "$(wc -c < partial)" -lt "$(wc -c < input)"

# The program creates d/x, links it to j, moves d/x to k exclusively,
# replaces m with j, then removes d. Both final names must share the inode.
mkdir 'store root'
printf original > 'store root/k'
printf original > 'store root/m'
ln -s m 'store root/s'
ln -s . 'store root/h'
expect_status 0 f 'store root'
printf 'A\000\377' | cmp - 'store root/k'
test 'store root/k' -ef 'store root/m'
test ! -e 'store root/d'
test ! -e 'store root/j'
test -L 'store root/s'
test -L 'store root/h'
mkdir names
name=$(printf 'entry with\nline break')
: > "names/$name"
expect_status 0 n names > out
printf '%s' "$name" | cmp - out

# The holder writes one line after acquiring its lock, then waits for a
# byte on stdin. This orders the competing opens without a timing assumption.
mkfifo ready release
printf retained > lock
"$app" h lock < release > ready &
holder=$!
exec 3> release
IFS= read -r marker < ready
test "$marker" = x
expect_status 0 p lock
printf x >&3
exec 3>&-
wait "$holder"
holder=
expect_status 0 l lock
printf retained | cmp - lock
echo "Process arguments, streams, byte buffers, scratch vectors, bounds, files, directories and locks passed."

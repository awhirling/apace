#!/bin/sh
# Exercise the actual C front end and the target's exact storage boundary.
set -eu
umask 077
export LC_ALL=C
. "$(dirname "$0")/../../macos/tools.sh"

test "$#" = 2 && test -x "$1" && test -f "$2" ||
    fail "Usage: $0 NATIVE_COMPILER ASSEMBLED_SOURCE"
case $1 in /*) compiler=$1 ;; *) compiler=$PWD/$1 ;; esac
case $2 in /*) program=$2 ;; *) program=$PWD/$2 ;; esac
cd "$(dirname "$0")/../../.."
work=$(mktemp -d "$TMPDIR/apace-c-test.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

build() {
    case $host in
        Linux-x86_64) image=$work/$1 ;;
        Darwin-arm64) image=$work/$1.o ;;
        *) fail 'Use Apple silicon or Linux x86-64.' ;;
    esac
    compile "$compiler" "$work/$1.apace" "$image"
    if test "$host" = Darwin-arm64; then link_mac "$work/$1"; else chmod 700 "$image"; fi
}
reject() {
    sed "s/u8 4096/u8 $1/" compiler/c/tests/capacity.apace > "$work/large.apace"
    status=0
    "$compiler" < "$work/large.apace" > "$work/out" 2> "$work/err" || status=$?
    test "$status" = 1 && test ! -s "$work/out" || fail "Expected rejection for $1 bytes"
    printf '%b' "$2" > "$work/diagnostic"
    cmp "$work/diagnostic" "$work/err"
}

# Use the shared token and scheduling cases against C's own definitions.
sed '1d;/(label compile) /d' "$program" > "$work/definitions"
sort -k2,2 "$mac/tests/frontend.apace" "$work/definitions" > "$work/frontend.apace"
build frontend
"$work/frontend" < "$mac/tests/tokens.txt" > "$work/out" 2> "$work/err"
test ! -s "$work/out" && test ! -s "$work/err" || fail 'Unexpected front-end test output'

# C specializes only the requested sizes. Each instance can bind a matching
# helper. Execute both real reader sizes and an empty array on the same run.
cp compiler/c/tests/sizes.apace "$work/sizes.apace"
build sizes
awk 'BEGIN { for (i=1;i<8192;i++) printf "a"; printf "Z" }' > "$work/data"
"$work/sizes" < "$work/data" > "$work/out"
printf 'Za*' > "$work/expected"
cmp "$work/expected" "$work/out"

# A template, its contract and its constants leave no runtime definitions.
# The ordinary spelling and expanded spelling must generate identical code.
cp compiler/c/tests/capacity.apace "$work/plain.apace"
build plain
plain_image=$image
cat > "$work/instance.apace" <<'EOF'
(apace 0)
(const block_size u32 (mul (const base_size) 2))
(const base_size u32 2048)
(const yes bool true)
(const status u8 (sub 1 1))
(template echo_size size (contract (in (src (array u8 (const size))) (used u32)) (out (pair u8 (pair (array u8 1) u32))) (require (const yes)) (ensure true)) (body (pair (const status) (pair (put (fill u8 1 0) (u32 0) (if (eq used (u32 1)) (at src (u32 0)) 0)) (u32 1)))))
(fn @87a4116396b69f3a512a59a983d2d00e (label echo) (export run) (of echo_size (const block_size)))
EOF
build instance
cmp "$plain_image" "$image"

bad_instance() {
    code=$1
    sed "$2" "$work/sizes.apace" > "$work/bad.apace"
    status=0
    "$compiler" < "$work/bad.apace" > "$work/out" 2> "$work/err" || status=$?
    test "$status" = 1 && test ! -s "$work/out" || fail "Expected rejection for $2"
    set -- $(od -An -v -tu1 "$work/err")
    test "$#" = 9 && test "$1:$6" = "$code" || fail "Expected $code, got $*"
}
bad_instance 5:1 's/(of last_byte 8192 /(of last_byte 8192 (u32 1) /'
bad_instance 5:2 's/(const valid bool/(const wide bool/'
bad_instance 5:4 's/(const small) 128/(const missing) 128/'
bad_instance 5:5 's/(sub 44 2)/(sub 0 1)/'
bad_instance 5:5 's/(sub 44 2)/256/'
bad_instance 5:6 's/(of read_at 0)/(of read_at (const value))/'
bad_instance 5:6 's/array u8 (const small)/array u8 (const valid)/'
bad_instance 5:7 's/(add 8191 1)/(const wide)/'
bad_instance 5:8 's/(of last_byte 0 /(of nonexistent 0 /'
bad_instance 5:10 '/^(fn .* (of /d'
bad_instance 5:11 's/(add 8191 1)/(add 4294967295 1)/'
bad_instance 5:11 's/(add 8191 1)/(mul 65536 65536)/'
# A different array length reaches the normal type checker.
bad_instance 2:0 's/(of last_byte 8192 /(of last_byte 8191 /'

# Small input can expand past the ordinary stream limit. No partial image
# may reach the linker, even if the last copy crosses the limit by one byte.
awk 'BEGIN {
    print "(apace 0)"
    printf "(template large n (contract (in) (out u32) (require true) (ensure true)) (body "
    for (i=0;i<140;i++) printf "(add (u32 1) "
    printf "(const n)"
    for (i=0;i<140;i++) printf ")"
    print "))"
    for (i=1;i<=600;i++) printf "(fn @%032x (label test%d) (export) (of large 1))\n", i, i
}' > "$work/sizes.apace"
bad_instance 5:9 ''

# Exercise variable-width fields, views passed across frames, overlapping
# ranges and repeated updates. The two large loops must reuse their state.
exercise() {
    cp "compiler/c/tests/$1.apace" "$work/$1.apace"
    build "$1"
    printf '%s' "$2" > "$work/input"
    printf '%b' "$3" > "$work/expected"
    "$work/$1" < "$work/input" > "$work/actual"
    cmp "$work/expected" "$work/actual"
}
exercise records 123456789 'e49E!Y'
exercise views 123456789abc '6g\00004'
exercise ranges abcdefghijkl ababcAAAAhil
exercise updates ABCD BCA
compiler/c/storage.sh "$image" 3700000 > /dev/null

# Rejections happen at compile time. Runtime index faults must leave no
# partial output, even for zero-length or very large ranges.
invalid() {
    sed "$2" "$work/$1.apace" > "$work/bad.apace"
    status=0
    "$compiler" < "$work/bad.apace" > "$work/out" 2> "$work/err" || status=$?
    test "$status" = 1 && test ! -s "$work/out" || fail "Expected rejection for $2"
    set -- $(od -An -v -tu1 "$work/err")
    test "$#" = 9 && test "$1" = 2 || fail "Expected a type error, got $*"
}
invalid records 's/(last u32)/(code u32)/'
invalid records 's/(info (pair u32 bool))/(info (pair u8 bool))/'
invalid records 's/(data (array u8 9)) (info/(data (array u8 8)) (info/'
invalid records 's/(last (u32 33))/(missing (u32 33))/'
invalid views 's/(view u8)/(view u32)/'
invalid views 's/(view data 2 4)/(view (fill u8 12 0) 2 4)/'
invalid views 's/(at d 1)/(put d 1 0)/'
invalid views 's/(at d 1)/(first (pair 0 d))/'
invalid views 's/(view tail_view i 1)/(view tail_view true 1)/'
invalid views 's/(out u8)/(out (view u8))/'
invalid ranges 's/(view marked 2 3)/(view filled 2 3)/'
invalid ranges 's/(fill_at src 3 4 65)/(fill_at src 3 4 (u32 65))/'

# Test recursive and oversized layouts independently of any constructor.
sed '1a\
(type @00000000000000000000000000000001 (label more) (shape (record (data (array u8 0)) (tag u32))))
' compiler/c/tests/capacity.apace > "$work/layout.apace"
build layout
invalid layout 's/(tag u32)/(tag @00000000000000000000000000000001)/'
invalid layout 's/(tag u32)/(tag (array @00000000000000000000000000000001 1))/'
sed 's/(array u8 0)/(array u8 469762048)/' "$work/layout.apace" > "$work/overflow"
status=0
"$compiler" < "$work/overflow" > "$work/out" 2> "$work/err" || status=$?
test "$status" = 1 && test ! -s "$work/out" || fail 'Expected record size rejection'
set -- $(od -An -v -tu1 "$work/err")
test "$#" = 9 && test "$1:$6" = 4:8 || fail "Expected size error, got $*"

fault() {
    sed "$2" "$work/$1.apace" > "$work/fault.apace"
    build fault
    status=0
    printf 123456789abc | "$work/fault" > "$work/out" 2> "$work/err" || status=$?
    test "$status" = 71 && test ! -s "$work/out" && test ! -s "$work/err" ||
        fail "Expected index fault for $2, got $status"
}
fault views 's/(view tail_view i 1)/(view tail_view i 2)/'
fault views 's/(view xs (len xs) 0)/(view xs (u32 4294967295) 0)/'
fault views 's/(view xs (len xs) 0)/(view xs 1 (u32 4294967295))/'
fault views 's/(at d 1)/(at d 2)/'
fault views 's/(view src used (u32 0))/(view src used (u32 1))/'
fault views 's/(view data 2 4)/(view data (u32 4294967295) 1)/'
fault ranges 's/(copy filled 2 /(copy filled 4 /'
fault ranges 's/(fill_at src 3 4 65)/(fill_at src 3 (u32 4294967295) 65)/'
fault ranges 's/(fill_at end 12 0 0)/(fill_at end 13 0 0)/'

# The native adapters have different fixed overheads. Put the output past
# the large input, then read just one byte so the test stays inexpensive.
case $host in
    Linux-x86_64) capacity=469762012 ;;
    Darwin-arm64) capacity=469762016 ;;
esac
sed "s/u8 4096/u8 $capacity/" compiler/c/tests/capacity.apace > "$work/full.apace"
build full
test "$(compiler/c/storage.sh "$image" 469762048)" = 469762048
status=0
compiler/c/storage.sh "$image" 469762047 > "$work/out" 2> "$work/err" || status=$?
test "$status" = 1 && test ! -s "$work/out" && test -s "$work/err" || fail 'Missed application budget'
printf X > "$work/input"
"$work/full" < "$work/input" > "$work/out" 2> "$work/err"
test ! -s "$work/err" && cmp "$work/input" "$work/out" || fail 'Wrong reply at the storage limit'
# The first overflow is in frame layout, the second in type measurement.
reject "$((capacity + 1))" '\004\001\001\000\000\0010\000\000\000'
reject 469762049 '\004\0135\000\000\000\0010\000\000\000'
echo 'C records, views, bulk operations, specialization and storage limits passed'

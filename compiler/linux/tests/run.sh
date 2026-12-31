#!/bin/sh
# Exercise the actual helper with positions that the parser never produces.
set -eu
umask 077
export LC_ALL=C
unset CDPATH
if test "$#" -ne 1; then
    echo "Usage: $0 PATH_TO_LINUX_B2" >&2
    exit 2
fi

work=$("$(dirname "$0")/../build.sh" native "$1")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
cd "$(dirname "$0")/../../.."
export TMPDIR="$work" APACE_AUTHOR_BUILD="$work/author"
apps/author/build.sh "$work/b2"
a=apps/author/apace-author

# Replace only the stream entry in temporary copies. Both probes invoke the
# real child_role by its existing binding. Compile and run them both with D2.
probe() {
    "$a" focus "$1" compile > "$work/focus"
    base=$(awk 'NR == 1 { print $2 }' "$work/focus")
    "$a" change "$1" > "$work/probe.apace" <<END
(change $base
  (set compile
    (contract
      (in (input (array u8 0)) (used u32))
      (out (pair u8 (pair (array u8 4) u32)))
      (require true) (ensure true)))
  (set compile
    (body
      (let header (put (fill u8 4 0) 0 (call child_role 14 0 (u32 0) (u32 1)))
      (let middle (put header 1 (call child_role 14 0 (u32 1) (u32 3)))
      (let last (put middle 2 (call child_role 14 0 (u32 4294967294) (u32 4294967295)))
      (let invalid (put last 3 (call child_role 14 0 (u32 4294967295) (u32 0)))
        (pair 0 (pair invalid (u32 4))))))))))
END
    "$work/d2" < "$work/probe.apace" > "$work/probe" 2> "$work/error"
    test -s "$work/probe" && test ! -s "$work/error" || exit 1
    chmod 700 "$work/probe"
    status=0
    "$work/probe" < /dev/null > "$work/out" 2> "$work/error" || status=$?
    if test "$status" -ne "$2" || test -s "$work/error" || ! cmp "$3" "$work/out"; then
        echo "Unexpected child_role result in $1 (status $status, expected $2)" >&2
        od -An -tu1 "$work/out" "$work/error" >&2
        exit 1
    fi
}

echo 'Checking the frozen overflow and the development result'
probe compiler/b.apace 70 /dev/null
printf '\134\017\122\017' > "$work/expected"  # 92, 15, 82, 15
probe "$work/linux.apace" 0 "$work/expected"

echo 'Checking child_role over all 80 input bits'
status=0
"$a" scalar compiler/b.apace child_role --json > "$work/result" || status=$?
test "$status" -eq 1
grep -Fq '"reason":"body_fault"' "$work/result"
grep -Fq '"input":[14, 0, 4294967295, 0]' "$work/result"

compiler/macos/build.sh assemble > "$work/mac.apace"
"$a" scalar "$work/linux.apace" child_role "$work/mac.apace" --json > "$work/result"
all=1208925819614629174706176
grep -Fq '"status":"established"' "$work/result"
grep -Fq "\"checked\":$all,\"admitted\":$all,\"admitted_after\":$all," "$work/result"
grep -Fq '"returned":0,' "$work/result"
echo 'Linux development compiler checks passed'

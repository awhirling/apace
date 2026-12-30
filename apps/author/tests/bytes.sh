#!/bin/sh
# Quoted text is a reversible spelling of ordinary byte arrays for the
# author. The compiler still receives the same fill and put expressions.
set -eu
umask 077
export LC_ALL=C
cd "$(dirname "$0")/../../.."
a=apps/author/apace-author
work=$(mktemp -d "${TMPDIR:-/tmp}/apace-bytes.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
reject() {
    reason=$1
    shift
    if "$a" "$@" > "$work/out" 2> "$work/err"; then
        echo "Unexpected success for $*" >&2
        exit 1
    fi
    test ! -s "$work/out"
    grep -Fq "$reason" "$work/err" || { cat "$work/err" >&2; exit 1; }
}
cat > "$work/message" <<'SOURCE'
(apace 0)
(fn show (export run)
  (contract (in (input (array u8 0)) (used u32))
    (out (pair u8 (pair (array u8 12) u32)))
    (require true) (ensure true))
  (body (pair 0 (pair (bytes 12 "A\n\x00\t\"\\\r\xFf()") (u32 12)))))
SOURCE
"$a" init "$work/message" > "$work/base"
"$a" compact "$work/base" > "$work/short"
grep -Fq '(bytes 12 "A\n\x00\t\"\\\r\xff()")' "$work/short"
"$a" canon "$work/short" > "$work/round"
cmp "$work/base" "$work/round"
"$a" format "$work/short" > "$work/pretty"
cmp "$work/short" "$work/pretty"
"$a" check "$work/short"
"$a" build "$work/short" "$work/program"
"$work/program" </dev/null > "$work/actual"
printf 'A\n\000\t"\\\r\377()\000\000' > "$work/expected"
cmp "$work/expected" "$work/actual"

# A snapshot always names the bytes the editor actually reviewed.
"$a" focus "$work/short" show > "$work/view"
grep -Fq '(bytes 12 "A\n' "$work/view"
base=$(awk 'NR==1 {print $2}' "$work/view")
printf '(change %s (set show (body (pair 0 (pair (bytes 12 "hi") (u32 2))))))\n' "$base" > "$work/change"
reject 'Stale snapshot' change "$work/base" < "$work/change"
"$a" change "$work/short" < "$work/change" > "$work/draft"
"$a" check "$work/draft"
grep -Fq '(put (put (fill u8 12 0) 0 104) 1 105)' "$work/draft"
# Spelling changes are invisible to a comparison of canonical definitions.
"$a" impact "$work/base" "$work/short" --json > "$work/report"
grep -Fq '"definitions":[]' "$work/report"

# Do not reinterpret a binding named bytes or a dynamic update.
"$a" canon compiler/fixtures/borrow.apace > "$work/ordinary"
"$a" compact "$work/ordinary" > "$work/compact"
"$a" canon "$work/compact" > "$work/round"
cmp "$work/ordinary" "$work/round"
case_body() {
    printf '(change %s (set show (body (pair 0 (pair %s (u32 0))))))\n' "$base" "$1"
}
case_body '(let bytes (bytes 12 "ready") (put bytes used 0))' |
    "$a" change "$work/short" > "$work/binding"
"$a" check "$work/binding"
"$a" compact "$work/binding" | "$a" canon - > "$work/round"
cmp "$work/binding" "$work/round"
case_body '(bytes 12 "\q")' | reject 'Invalid byte escape' change "$work/short"
case_body '(bytes 12 "\x1")' | reject 'Invalid byte escape' change "$work/short"
case_body '(bytes 1 "ab")' | reject 'exceeds the array length' change "$work/short"
case_body '(bytes 01 "a")' | reject 'decimal array length' change "$work/short"
case_body '(bytes 4294967296 "a")' | reject 'decimal array length' change "$work/short"
case_body '(bytes 12 "a" "b")' | reject 'Expected (bytes' change "$work/short"
case_body '(bytes 12 "a\n")' | "$a" change "$work/short" > "$work/valid"
case_body '(bytes 12 "")' | "$a" change "$work/short" > "$work/empty"
grep -Fq '(pair (fill u8 12 0) (u32 0))' "$work/empty"

# Check every byte against the raw bytes command. Avoid a single 252-deep
# initializer here because the surrounding function also consumes depth.
for start in 0 128; do
    awk -v start="$start" 'BEGIN {
        printf "(bytes 128 \""
        for(i=start;i<start+128;i++) printf "\\x%02x",i
        print "\")"
    }' > "$work/text"
    awk -v start="$start" 'BEGIN {
        for(i=start;i<start+128;i++) printf "%c",i
    }' > "$work/raw"
    "$a" bytes 128 < "$work/raw" > "$work/expression"
    case_body "$(cat "$work/text")" | "$a" change "$work/short" > "$work/actual"
    case_body "$(cat "$work/expression")" | "$a" change "$work/short" > "$work/expected"
    cmp "$work/actual" "$work/expected"
    "$a" compact "$work/actual" | "$a" canon - > "$work/canonical"
    cmp "$work/canonical" "$work/actual"
done
# A distant nonzero byte should stay easier to read as a single update.
case_body '(put (fill u8 8192 0) 251 9)' | "$a" change "$work/short" > "$work/sparse"
"$a" compact "$work/sparse" | grep -Fq '(put (fill u8 8192 0) 251 9)'
# Check the real expansion limit independently of the reader token budget.
awk 'BEGIN {for (i=0;i<180000;i++) print "(bytes 1 \"a\")"}' > "$work/many"
reject 'Expanded source exceeds 4 MiB' canon "$work/many"
oversized=$(awk 'BEGIN { for(i=0;i<253;i++) printf "a" }')
case_body "(bytes 300 \"$oversized\")" | reject '252 bytes' change "$work/short"

# Report an error after an expansion at the column in the original line.
sed 's/(u32 12)/(u32 012)/' "$work/short" > "$work/error"
where=$(awk 'index($0,"012") {print NR ":" index($0,"012") ":"}' "$work/error")
test -n "$where"
reject "$where" check "$work/error"
grep -Fq 'Remove leading zeros' "$work/err"
echo 'Quoted byte arrays, snapshots, original positions and all 256 byte values passed.'

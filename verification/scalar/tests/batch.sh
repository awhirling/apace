#!/bin/sh
# Check selection and compare each nested verdict with an individual run.
set -eu
umask 077
export LC_ALL=C
cd "$(dirname "$0")/../../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/apace-batch.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
a=apps/author/apace-author
cases=verification/scalar/tests
check() {
    rc=0
    "$a" scalar "$1" --all --json > "$work/report" || rc=$?
    test "$rc" = "$2"
    grep -Fq "\"excluded\":$3,\"established\":$4,\"refuted\":$5,\"unknown\":$6," "$work/report"
    test "$(wc -l < "$work/report")" -eq 1
}
match() {
    rc=0
    "$a" scalar "$1" "$2" --json > "$work/single" || rc=$?
    test "$rc" = "$3"
    grep -Fq "\"result\":$(cat "$work/single")}" "$work/report"
}

src=$cases/calls.apace
check "$src" 0 1 6 0 0
grep -Fq '"established_literal_true":0' "$work/report"
grep -Fq '"guarantee":"expression"' "$work/report"
for label in choose keep predecessor successor zero restore; do match "$src" "$label" 0; done
"$a" scalar - --all --json < "$src" > "$work/stdin"
cmp "$work/report" "$work/stdin"
# Keep failures inside the report. A broken helper gets its own witness
# and also blocks its otherwise checkable callers.
"$a" focus "$src" predecessor > "$work/focus"
base=$(awk 'NR==1 {print $2}' "$work/focus")
printf '(change %s (set predecessor (body n)))\n' "$base" |
    "$a" change "$src" > "$work/broken"
check "$work/broken" 1 1 4 1 1
match "$work/broken" choose 1
match "$work/broken" predecessor 1
match "$work/broken" zero 0
grep -Fq '"reason":"helper"' "$work/report"
grep -Fq '"reason":"ensure"' "$work/report"

# A refutation alone must give a failing exit status. The repeated
# label is deliberate. Targets in a batch are selected by stable ID.
src=$cases/impact.apace
check "$src" 0 1 5 0 0
grep -Fq '"established_literal_true":5' "$work/report"
grep -Fq '"guarantee":"literal_true"' "$work/report"
"$a" scalar "$src" low_bits > "$work/single"
grep -Fq 'No faults for 256 admitted inputs. The guarantee permits every result.' "$work/single"
"$a" focus "$src" unused > "$work/focus"
base=$(awk 'NR==1 {print $2}' "$work/focus")
printf '(change %s (set unused (label odd)) (set unused (body (add n 1))))\n' "$base" |
    "$a" change "$src" > "$work/duplicate"
check "$work/duplicate" 1 1 4 1 0
grep -Fq '"example":{"input":[255]}' "$work/report"
if "$a" scalar "$work/duplicate" --all > "$work/out"; then exit 1; fi
grep -Fq 'odd  refuted  @1c174f9ef7fee62adbc0163bd092883f' "$work/out"
grep -Fq 'odd  established  @de082833b8877af5e3f2eabd2bd688b1' "$work/out"
grep -Fq 'The body fails to evaluate at (255).' "$work/out"

# All three callers share one failed helper. Checking it directly still
# reports a refutation, and each blocked caller keeps its own verdict.
printf '(change %s (set low_bits (body (add n 1))))\n' "$base" |
    "$a" change "$src" > "$work/shared"
check "$work/shared" 1 1 1 1 3
for label in low_bits selected enabled odd; do match "$work/shared" "$label" 1; done

check "$cases/loops.apace" 1 1 1 0 1
match "$cases/loops.apace" reference 1
# A case just beyond three words must agree with a single check.
"$a" change "$src" > "$work/wide" <<EOF
(change $base
  (add (fn beyond (export)
    (contract (in (x u32) (y u32) (z u32) (flag bool)) (out bool)
      (require true) (ensure true))
    (body flag))))
EOF
check "$work/wide" 0 1 6 0 0
match "$work/wide" beyond 0
check docs/fixtures/reverse.apace 1 2 0 0 0
grep -Fq '"definitions":[]' "$work/report"
rc=0
"$a" scalar "$src" --all "$src" > "$work/out" 2> "$work/err" || rc=$?
test "$rc" = 2
test ! -s "$work/out"
# Span two full worker requests and a short final request. Faults on
# either side of the first boundary must retain the right ID and input.
cp docs/fixtures/reverse.apace "$work/leaves"
awk 'BEGIN {
    for (i = 131; i > 0; i--) {
        body = (i == 64 || i == 65) ? "(add n 1)" : (i == 129 ? "(first (pair n n))" : "n")
        printf "(fn @%032x (label leaf%d) (export) (contract (in (n u8)) (out u8) (require true) (ensure true)) (body %s))\n", i, i, body
    }
}' >> "$work/leaves"
check "$work/leaves" 1 2 128 2 1
for i in 1 63 128 130 131; do match "$work/leaves" "leaf$i" 0; done
for i in 64 65 129; do match "$work/leaves" "leaf$i" 1; done
sed 's/(label leaf/(label renamed/g' "$work/leaves" > "$work/renamed"
rc=0
"$a" impact "$work/leaves" "$work/renamed" --json > "$work/report" || rc=$?
test "$rc" = 1
grep -Fq '"established":128,"refuted":2,"unknown":1,' "$work/report"
for i in 64 65 129 131; do
    rc=0
    "$a" scalar "$work/leaves" "leaf$i" "$work/renamed" --json > "$work/single" || rc=$?
    if [ "$i" = 131 ]; then test "$rc" = 0; else test "$rc" = 1; fi
    grep -Fq "\"result\":$(cat "$work/single")}" "$work/report"
done
# A short worker reply must not shift subsequent reports. Force failure
# on the second group, then compare the individual retries byte for byte.
bin=${APACE_AUTHOR_BUILD:-apps/author/.build}
mkdir "$work/probe"
cp "$bin/compiler" "$bin/author" "$work/probe/"
cp "$bin/scalar" "$work/native"
cat > "$work/probe/scalar" <<'PROBE'
#!/bin/sh
set -eu
cat > "$probe/input"
n=$(tr -cd '\036' < "$probe/input" | wc -c)
echo "$((n + 1))" >> "$probe/sizes"
if [ -f "$probe/short" ] && [ "$(wc -l < "$probe/sizes")" -eq 2 ]; then
    printf short
    exit 0
fi
exec "$probe/native" < "$probe/input"
PROBE
chmod 700 "$work/probe/scalar"
(
    export APACE_AUTHOR_BUILD="$work/probe" probe="$work"
    check "$work/leaves" 1 2 128 2 1
    printf '64\n64\n3\n' > "$work/expected"
    cmp "$work/expected" "$work/sizes"
    cp "$work/report" "$work/proper"
    : > "$work/sizes"
    : > "$work/short"
    check "$work/leaves" 1 2 128 2 1
    cmp "$work/proper" "$work/report"
    test "$(wc -l < "$work/sizes")" -eq 133

    # A direct helper and then its caller must pass separately before
    # the group containing their callers can appear in the final batch.
    rm "$work/short"
    : > "$work/sizes"
    check "$src" 0 1 5 0 0
    printf '1\n1\n5\n' > "$work/expected"
    cmp "$work/expected" "$work/sizes"
    cp "$work/report" "$work/proper"
    : > "$work/sizes"
    : > "$work/short"
    check "$src" 0 1 5 0 0
    cmp "$work/proper" "$work/report"
    rm "$work/short"

    # Crossing a chunk boundary must not repeat the shared proof.
    "$cases/callers.sh" 128 > "$work/many"
    "$cases/callers.sh" 128 fault > "$work/many-broken"
    : > "$work/sizes"
    check "$work/many" 0 2 128 0 0
    printf '1\n64\n64\n' > "$work/expected"
    cmp "$work/expected" "$work/sizes"
    : > "$work/sizes"
    check "$work/many-broken" 1 2 0 1 127
    printf '1\n1\n' > "$work/expected"
    cmp "$work/expected" "$work/sizes"
    match "$work/many-broken" id128 1

    # The same definition ID on two sides needs two independent proofs.
    sed 's/(band n 15)/(band 15 n)/' "$src" > "$work/equivalent"
    : > "$work/sizes"
    "$a" impact "$src" "$work/equivalent" --json > "$work/report"
    printf '2\n2\n4\n' > "$work/expected"
    cmp "$work/expected" "$work/sizes"
    grep -Fq '"established":4,"refuted":0,"unknown":0,' "$work/report"
    # Once the first helper fails, skip every remaining dependent proof.
    : > "$work/sizes"
    check "$work/shared" 1 1 1 1 3
    printf '1\n2\n' > "$work/expected"
    cmp "$work/expected" "$work/sizes"
    for side in base draft; do
        : > "$work/sizes"
        if [ "$side" = base ]; then
            set -- "$work/shared" "$src"
        else
            set -- "$src" "$work/shared"
        fi
        rc=0
        "$a" impact "$1" "$2" --json > "$work/report" || rc=$?
        test "$rc" = 1
        grep -Fq '"established":0,"refuted":1,"unknown":3,' "$work/report"
        printf '2\n1\n1\n' > "$work/expected"
        cmp "$work/expected" "$work/sizes"
        for caller in selected enabled odd; do
            rc=0
            "$a" scalar "$1" "$caller" "$2" --json > "$work/single" || rc=$?
            test "$rc" = 1
            grep -Fq "\"reason\":\"helper\",\"side\":\"$side\"" "$work/single"
            grep -Fq "\"result\":$(cat "$work/single")}" "$work/report"
        done
    done
)
echo 'Scalar batches matched individual checks, including helper failures, duplicate labels and empty selections.'

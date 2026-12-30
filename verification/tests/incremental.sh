#!/bin/sh
set -eu
umask 077
export LC_ALL=C
bin=${1:?supply the directory containing check}
tests=verification/tests
plans=verification/fixtures
base=$plans/base.apace
tmp=$(mktemp -d "${TMPDIR:-/tmp}/apace-edits.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

# Rebuild the reference history solely from one-shot decisions. Compare
# everything, including diagnostics, request-relative offsets and counts.
history() {
    cat > "$tmp/expected-trace"
    sh verification/session.sh "$bin" "$@" > "$tmp/warm" 2> "$tmp/trace"
    diff -u "$tmp/expected-trace" "$tmp/trace"
    prior=/dev/null
    for edit do
        cat "$prior" "$edit" > "$tmp/pair"
        reply=$("$bin/check" < "$tmp/pair")
        printf '%s\n' "$reply"
        case "$reply" in 'established '*) prior=$edit ;; esac
    done > "$tmp/cold"
    diff -u "$tmp/cold" "$tmp/warm"
}

# The failed combination must leave the prior edit in place, in both orders.
history "$base" "$plans/a.apace" "$plans/ab.apace" "$plans/b.apace" \
    "$plans/ab.apace" "$tests/b-swapped.apace" "$plans/b.apace" <<'EOF'
request=1 head=0 cold
request=2 head=1 public=check-body helper=reuse
request=3 head=2 public=check-helper-dependency helper=check-contract
request=4 head=2 public=check-body helper=check-contract
request=5 head=4 public=check-body helper=reuse
request=6 head=4 public=reuse-helper-contract helper=check-body
request=7 head=6 public=reuse-helper-contract helper=derive-from-contract
EOF
grep -Fx 'refuted call_require 0 0 1 1120 954 5592320' "$tmp/warm" > /dev/null
grep -Fx 'refuted call_require 0 0 1 1116 950 5592320' "$tmp/warm" > /dev/null

# Move and rename the helper. Its old name cannot rescue a dangling use.
{
    head -n 1 "$base"
    sed -n '3s/(label advance)/(label next_offset)/p' "$base"
    sed -n '2s/(body /(body    /p' "$base"
} > "$tmp/renamed"
sed '3s/@5437/@6437/' "$base" > "$tmp/dangling"
sed 's/@5437/@6437/g' "$base" > "$tmp/rebound"
sed 's/(export plan_write)/(export changed)/' "$base" > "$tmp/interface"
history "$base" "$tmp/renamed" "$tmp/dangling" "$tmp/interface" \
    "$tests/invalid.apace" "$tests/partial.apace" "$tests/weaker.apace" \
    "$tests/changed.apace" "$tests/hidden.apace" "$tests/late.apace" \
    "$tests/private.apace" "$tmp/rebound" <<'EOF'
request=1 head=0 cold
request=2 head=1 public=reuse helper=reuse
request=3 head=2 validation
request=4 head=2 validation
request=5 head=2 validation
request=6 head=2 validation
request=7 head=2 public=compare-contract helper=reuse
request=8 head=2 public=compare-contract helper=reuse
request=9 head=2 public=check-failed-helper helper=check-body
request=10 head=2 public=check-body helper=reuse
request=11 head=2 public=reuse-helper-contract helper=check-body
request=12 head=11 public=check-body helper=check-new
EOF
grep -E '^refuted ensure 6 3 4 [0-9]+ 0 1$' "$tmp/warm" > /dev/null

# A helper with an unrestricted guarantee may change an actual answer.
history "$tests/open.apace" "$tests/open-none.apace" "$tests/open.apace" <<'EOF'
request=1 head=0 cold
request=2 head=1 public=compare-answers helper=check-body
request=3 head=1 public=reuse helper=reuse
EOF
grep -Fx 'refuted result 0 0 0 729 0 2829056' "$tmp/warm" > /dev/null

# Refresh an empty caller set, including an unreferenced helper's own check.
head -n 2 "$tests/inline.apace" > "$tmp/alone"
history "$tmp/alone" "$tests/inline.apace" "$tmp/alone" "$plans/b.apace" \
    "$plans/ab.apace" <<'EOF'
request=1 head=0 cold
request=2 head=1 public=reuse helper=check-new
request=3 head=2 public=reuse helper=absent
request=4 head=3 public=check-body helper=check-new
request=5 head=4 public=check-body helper=reuse
EOF

# Exhaust the visit budget in a helper the export never calls. No prefix
# of its domain is enough, even with a reusable public proof.
awk 'NR == 3 {
    e = "(le sent size)"
    for (i = 0; i < 200; i++) e = "(not " e ")"
    sub(/\(le sent size\)/, e)
} {print}' "$tests/inline.apace" > "$tmp/costly"
history "$tests/inline.apace" "$tmp/costly" "$tests/inline.apace" <<'EOF'
request=1 head=0 cold
request=2 head=1 public=reuse helper=check-contract
request=3 head=1 public=reuse helper=reuse
EOF
grep -Fx 'unknown check_limit 13650688' "$tmp/warm" > /dev/null

# Each input must be one complete snapshot. In particular a leading private
# definition must never be parsed as an addition to the trusted head.
cat "$base" "$base" > "$tmp/two"
tail -n 1 "$tests/open-none.apace" > "$tmp/splice"
cat "$tmp/alone" >> "$tmp/splice"
printf '\000' > "$tmp/forged"
cat "$tmp/alone" >> "$tmp/forged"
printf '\000' >> "$tmp/forged"
cat "$tmp/alone" >> "$tmp/forged"
printf '%32767s' ' ' > "$tmp/large"
printf '%s\n' "$tmp/forged" "$tmp/two" "$tmp/alone" "$tmp/splice" \
    "$tmp/large" "$tmp/forged" "$tmp/alone" |
    sh verification/session.sh "$bin" > "$tmp/warm" 2> "$tmp/trace"
{
    echo 'invalid input 0'
    echo 'invalid declaration 681'
    echo 'established 8421376 0'
    size=$(wc -c < "$tmp/alone")
    printf 'invalid declaration %d\n' "$size"
    echo 'unknown input_limit 32766'
    printf 'invalid input %d\n' "$size"
    echo 'established exact 8421376 0'
} > "$tmp/cold"
diff -u "$tmp/cold" "$tmp/warm"
grep -Fx 'request=7 head=3 public=reuse helper=absent' "$tmp/trace" > /dev/null
printf 'Incremental checks passed.\n'

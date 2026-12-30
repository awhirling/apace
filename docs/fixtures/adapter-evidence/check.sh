#!/bin/sh
# Check the fixed controller and private edits. No native callback is executed.
set -eu
umask 077
export LC_ALL=C
dir=docs/fixtures/adapter-evidence
interpreter=docs/fixtures/provider-evidence/source.awk
author=apps/author/apace-author
work=$(mktemp -d "${TMPDIR:-/tmp}/adapter-evidence.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

# The issued subject is chosen before reading evidence.
entry=@389a13d6d8d05b251d1a89fbf857c86e
base=hfefd470370af764a7d9389c55159c7ebf94812f82a87f94e4878c700786dd24f
range=h0a83832591344ade55a9d65a5e6af20ff733b412aff5d0a9bca40ac434a01813
ticket=hd588541a2c4f44b38130486635ec9eca149e98a328cdc128408a450750f0b846
release=he3558c85bb44f7efd6d4524120a8646da198f39cedeab1597089e658157f911b
limit=h34b7d4257271d7d173fb9faf99e3ed870103b7873fc11f950bbf513f087bc87c
wake=h17eec5caae0cb03b8504f5fd0a441a81be791aea712f76951b018fcdb28962ba

pin() {
    test "h$(openssl dgst -sha256 -r "$1" | awk '{print $1}')" = "$2"
    "$author" check "$1" >/dev/null
}
"$author" canon "$dir/adapter.apace" > "$work/$base"
pin "$work/$base" "$base"
draft() {
    "$author" change "$dir/adapter.apace" < "$dir/$1.change" > "$work/$2"
    pin "$work/$2" "$2"
}
draft range "$range"
draft ticket "$ticket"
draft release "$release"
draft limit "$limit"
draft wake "$wake"

replay() {
    subject=$1
    shift
    test "$#" -le 16 || return 1
    for file do
        shift
        if test "$(wc -c < "$file")" -le 4096 &&
           test "$(tail -c 1 "$file" | wc -l)" -eq 1 &&
           test "$(tr -d '\012\040-\176' < "$file" | wc -c)" -eq 0; then
            set -- "$@" "$file"
        fi
    done
    awk -v entry="$entry" -v digest="$subject" -f "$interpreter" \
        -f "$dir/model.awk" -f "$dir/evidence.awk" "$work/$subject" "$@"
}
expect() {
    expected=$1
    shift
    actual=$(replay "$@")
    if test "$expected" != "$actual"; then
        printf 'Expected %s, got %s for %s\n' "$expected" "$actual" "$*" >&2
        exit 1
    fi
}

all=$dir/adapter.apv
ok='established 1800/1800'
empty='unknown 0/1800'
expect "$ok" "$base" "$all"
expect "$empty" "$base"
expect "$empty" "$range" "$all"

# Both terminal phases stutter. Swapping just those codes preserves their
# local steps but breaks the relation with their predecessors.
sed 's/ failed isolated//g' "$all" > "$work/live"
sed 's/(check open .* parked /(check /' "$all" > "$work/end"
sed 's/9 10 11/9 11 10/' "$work/end" > "$work/mixed"
expect 'unknown 1532/1800' "$base" "$work/live"
expect 'unknown 268/1800' "$base" "$work/mixed"
expect 'unknown 1532/1800' "$base" "$work/live" "$work/mixed"
expect "$ok" "$base" "$work/end" "$work/live"

# Bad bindings and malformed files supply no evidence.
sed 's/(entry @3/(entry @4/' "$all" > "$work/bad"
expect "$empty" "$base" "$work/bad"
sed 's/9 10 11/9 10 10/' "$all" > "$work/bad"
expect "$empty" "$base" "$work/bad"
sed 's/open entering/entering open/' "$all" > "$work/bad"
expect "$empty" "$base" "$work/bad"
{ cat "$all"; tail -1 "$all"; } > "$work/bad"
expect "$empty" "$base" "$work/bad"
expect "$ok" "$base" "$work/bad" "$all"

# A failed simulation leaves a question open. An observed mismatch refutes it.
sed "s/$base/$limit/" "$all" > "$work/attempt"
expect 'unknown 1340/1800' "$limit" "$work/attempt"
expect 'refuted 1 submit' "$range" "$dir/range.apv"
expect 'refuted 2 report' "$ticket" "$dir/ticket.apv"
expect 'refuted 2 report' "$release" "$dir/release.apv"
expect 'refuted 3 report' "$limit" "$work/attempt" "$dir/limit.apv"
expect 'refuted 7 wake' "$wake" "$dir/wake.apv"
sed 's/observed 3 1 4/observed 3 1 5/' "$dir/limit.apv" > "$work/false"
expect "$empty" "$limit" "$work/false"
sed 's/submit 3/submit 0/' "$dir/limit.apv" > "$work/false"
expect "$empty" "$limit" "$work/false"
sed 's/ (commit)//' "$dir/wake.apv" > "$work/false"
expect "$empty" "$wake" "$work/false"
printf 'APV 3 passed 1,800 symbolic cases, partial simulations and five counterexamples.\n'

"$author" canon docs/fixtures/provider/queue.apace > "$work/queue"
pin "$work/queue" hf290011c6fc5c5295ed504599b32d2ddd71fdc4aa717da39dc2bfa85275d9bf7
awk -v entry="$entry" -v queue=@9eb25f149e912865f11bd4d2933160a4 \
    -f "$interpreter" -f "$dir/model.awk" -f "$dir/examples.awk" \
    "$work/$base" "$work/queue"

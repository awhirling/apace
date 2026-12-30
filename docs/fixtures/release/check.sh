#!/bin/sh
# Check the links in the simulated release. No installation or code execution.
set -eu
export LC_ALL=C
files=docs/fixtures
lab=$files/release
work=$(mktemp -d)
trap 'rm -f "$work"/body "$work"/signatures "$work"/message "$work"/key "$work"/sig "$work"/keys "$work"/image "$work"/recipe && rmdir "$work"' EXIT

digest() {
    openssl dgst -sha256 -r "$1" | awk '{ print "h" $1 }'
}

object() {
    printf '%s %s' "$(wc -c < "$1" | tr -d ' ')" "$(digest "$1")"
}

# Use just the two known layouts. The test pins the authority bodies below.
verify_file() {
    sed '/^(ed25519 /,$d' "$1" > "$work/body"
    grep -Ex '\(ed25519 k[0-9a-f]{64} s[0-9a-f]{128}\)' "$1" > "$work/signatures"
    cat "$work/body" "$work/signatures" | cmp - "$1"
    type="application/vnd.apace.$2.v0"
    bytes=$(wc -c < "$work/body" | tr -d ' ')
    printf 'DSSEv1 %s %s %s ' "${#type}" "$type" "$bytes" > "$work/message"
    cat "$work/body" >> "$work/message"
    : > "$work/keys"
    while read -r tag key sig; do
        printf '302a300506032b6570032100%s' "${key#k}" | xxd -r -p > "$work/key"
        printf '%s' "${sig#s}" | cut -c 1-128 | xxd -r -p > "$work/sig"
        openssl pkeyutl -verify -rawin -pubin -keyform DER -inkey "$work/key" \
            -in "$work/message" -sigfile "$work/sig" > /dev/null
        printf '%s\n' "$key" >> "$work/keys"
    done < "$work/signatures"
}

project=@1252657d60bc5981aae6f4d1828782ac
first=hf82168848d8246de446758457b902a5b60f97f7a6897cd285c14f3eac6e03436
second=h1cbf3636cb4934a388dc33709f0701c809074e0678137bf862373bbb4b7b21d9
verify_file "$lab/1.trust" trust
test "$(digest "$work/body")" = "$first"
roots="(roots 2 $(paste -sd ' ' "$work/keys"))"
grep -Fxq "$roots" "$work/body"
verify_file "$lab/2.trust" trust
test "$(digest "$work/body")" = "$second"
grep -Fq "(revision 2) (previous $first)" "$work/body"
grep -Fxq "$roots" "$work/body"
test "(roots 2 $(paste -sd ' ' "$work/keys"))" = "$roots"

# Pin the requested run and recipe independently of the release statement.
build=$(object "$lab/build.apa")
test "$build" = '449 h145ba4635ad09438d6e68584e5f1fcc9fc8df01923bfc183bf731258af4ed5ba'
record=$(object "$files/reverse.apb")
head -n 1 "$files/reverse.apb" > "$work/recipe"
recipe=$(digest "$work/recipe")
test "$recipe" = hafe0f83d7f2f4f9cb437ad33af58fcf4b04f4de954696f468e78a1aa8dcd694c

check_claim() {
    verify_file "$lab/$1.apa" apa
    printf '(apa 0 (project %s) (issuer %s) (event %s) (time none) %s)\n' \
        "$project" "$2" "$3" "$4" | cmp - "$work/body"
    test "$(wc -l < "$work/keys")" -eq 1
    grant="(issuer $2 $(cat "$work/keys") $5)"
    grep -Fxq "$grant" "$lab/1.trust"
    if test "$1" = build; then
        if grep -Fq "(issuer $2 " "$lab/2.trust"; then exit 1; fi
    else
        grep -Fxq "$grant" "$lab/2.trust"
    fi
}

check_claim release @02bff14f9a09dda1b7ee1d08b2c03dc1 @81e56dc1e2deaea9b48e6dab35f65156 \
    "(released (0 1 0) (build $build))" "(released (0 1 0) (recipe $recipe))"
check_claim build @2b04dde70065ef8d9679588a915224d0 @1c820b1a61ff0de930f821967e657e7a \
    "(built (record $record) (via))" "(built (recipe $recipe))"
check_claim rebuild @18e97d8b26501bbb018386d7e3338c46 @0c52c337c5af0af6c69a5e54e8a93e6b \
    "(reproduced (record $record) (via))" "(reproduced (record $record))"
printf 'Revision 1 covers the publisher, builder and rebuilder.\n'
printf 'Revision 2 removes the builder. The selection loses support.\n'

# Compare APV's subject with the complete binary image and the selected source.
xxd -r -p "$files/reverse.apx.hex" > "$work/image"
src=$(object "$files/reverse.apace")
image=$(object "$work/image")
entry=@be55317a27744f08a522b08f10bb2f76
grep -Fq "(source $src) (entry $entry)" "$work/recipe"
grep -Fxq "(products (plan $(object "$files/reverse.plan")) (image $image))" "$files/reverse.apb"
header="(apv 0 (source ${src#* }) (image ${image#* }) (entry $entry) (model exchange_x86_64 0))"
test "$(head -n 1 "$files/reverse.apv")" = "$header"
printf 'APB, source, plan, APX and APV subjects agree. Evidence replay is separate.\n'

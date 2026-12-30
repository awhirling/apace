#!/bin/sh
# Offline checks for these fixtures only. No enrollment or changes to local trust.
set -eu
export LC_ALL=C
dir=docs/fixtures/trust
tmp=$(mktemp -d)
trap 'rm -f "$tmp"/body "$tmp"/message "$tmp"/key "$tmp"/sig "$tmp"/signers "$tmp"/lines && rmdir "$tmp"' EXIT

digest() {
    openssl dgst -sha256 -r "$1" | awk '{ print "h" $1 }'
}

# All root signatures on one revision cover the same body.
verify_lines() {
    cat "$tmp/body" "$tmp/lines" | cmp - "$2"
    grep -Ex '\(ed25519 k[0-9a-f]{64} s[0-9a-f]{128}\)' "$tmp/lines" | cmp - "$tmp/lines"
    type="application/vnd.apace.$1.v0"
    size=$(wc -c < "$tmp/body" | tr -d ' ')
    printf 'DSSEv1 %s %s %s ' "${#type}" "$type" "$size" > "$tmp/message"
    cat "$tmp/body" >> "$tmp/message"
    : > "$tmp/signers"
    while read -r tag key sig; do
        test "$tag" = '(ed25519'
        printf '302a300506032b6570032100%s' "${key#k}" | xxd -r -p > "$tmp/key"
        printf '%s' "${sig#s}" | cut -c 1-128 | xxd -r -p > "$tmp/sig"
        openssl pkeyutl -verify -rawin -pubin -keyform DER -inkey "$tmp/key" \
            -in "$tmp/message" -sigfile "$tmp/sig" > /dev/null
        printf '%s\n' "$key" >> "$tmp/signers"
    done < "$tmp/lines"
    test -s "$tmp/signers"
    awk 'NR > 1 && $1 <= last { exit 1 } { last = $1 }' "$tmp/signers"
}

require_threshold() {
    awk '
        NR == FNR { signed_by[$1] = 1; next }
        $1 == "(roots" {
            sub(/\)$/, "")
            for (i = 3; i <= NF; i++) count += signed_by[$i]
            if (count >= $2 && $2 >= 2) ok = 1
        }
        END { exit !ok }
    ' "$tmp/signers" "$1"
}

previous=none
for n in 1 2 3 4; do
    file="$dir/$n.trust"
    sed '/^(ed25519 /,$d' "$file" > "$tmp/body"
    grep '^(ed25519 ' "$file" > "$tmp/lines"
    grep -Fq "(revision $n) (previous $previous)" "$tmp/body"
    previous=$(digest "$tmp/body")
    if test "$n" = 1; then
        test "$previous" = hb9e5b6d02e88c8617e3cbfe734450c096d1ffc1487de19877012c267d9afc520
    fi
    verify_lines trust "$file"
    if test "$n" -gt 1; then
        require_threshold "$dir/$((n - 1)).trust"
    fi
    require_threshold "$tmp/body"
    printf 'Revision %s  %s\n' "$n" "$previous"
done
test "$previous" = h082a0e4569111d85c5954580f9bd66ed526a809368f5085668dac695a63d7fff

# The same publisher ID and selected build span both keys.
for file in docs/fixtures/apa/release.apa "$dir/renewed.apa"; do
    head -n 1 "$file" > "$tmp/body"
    tail -n 1 "$file" > "$tmp/lines"
    verify_lines apa "$file"
    issuer=$(awk '{ print substr($6, 1, 33) }' "$tmp/body")
    key=$(cat "$tmp/signers")
    grep -Fq "(released (0 1 0) (build 610 $(digest docs/fixtures/apa/build.apa)))" "$tmp/body"
    if test "$file" = docs/fixtures/apa/release.apa; then
        original=$issuer
        grep -Fq "(issuer $issuer $key (released " "$dir/1.trust"
        grep -Fqx "(keep $key 452 $(digest "$file"))" "$dir/2.trust"
        grep -Fqx "(revoke $key)" "$dir/3.trust"
        grep -Fqx "(revoke $key)" "$dir/4.trust"
    else
        test "$issuer" = "$original"
        for n in 2 3 4; do
            grep -Fq "(issuer $issuer $key (released " "$dir/$n.trust"
        done
    fi
done
printf 'Verified root transitions and both publisher signatures.\n'

#!/bin/sh
# Test policy for the six-byte writer. Only local, disposable identities.
set -eu
umask 077
export LC_ALL=C
dir=docs/fixtures/service-release
build=docs/fixtures/service-build
proof=docs/fixtures/service-evidence/writer.apv
work=$(mktemp -d "${TMPDIR:-/tmp}/service-release.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

# Independent inputs to this simulation. A submitted APA cannot add a key.
project=@e9a35746569dc68e51b8b17c8720aa79
a_id=@2aa4805dd7f9d5f7e28a533d69a42d22
a_key=kd991ba259581462a2a0412da44479e2b5c4bd2f442c8034c5209145b1117adc5
b_id=@66ee9e438ad79bbae35dd5f289abeb6b
b_key=kca8d560bc60fc7383f25295c08cf544707b511fd5c8a4058d6bbef95b9abbd5f
publisher_id=@62c801b7331dff96519c1bba68bb4086
publisher_key=k892ae0a969133aba84c6067cb803b01e983c1cf1bbe16c7eeced0d941b0c052d
built_a_event=@f8484e2f1563d001f3b126ad88becd31
built_b_event=@ee2609a77bfbe0cc82f54cea9086fb34
old_event=@c1a804df5cdda54a50b40c16d8ebadb8
new_event=@2c113ef31e38cdb3b010bca9207d8c53
fork_event=@f22fb22ede974f2dff2ca023832971eb
recipe=hc4cedd6539b73ed3ec89db032858af30a88f8a3f85407baa46cbc1ac7054d613
run_a='448 h5f2c2e2f95c459ef41c93ada3b0fab6ac2669f4352db49139451a4778c737521'
run_b='448 h9478478d782805cfbba4b1acba435a735ed4f54fb8c24a2275aa7c0b4a8051a3'
turn=@be1846a3ca87418fb34ed07cef5ed514
commit=@8a8c2c5849bd4b688d9cd2aa03a8c697

digest() {
    openssl dgst -sha256 -r "$1" | awk '{ print "h" $1 }'
}
object() {
    printf '%s %s' "$(wc -c < "$1" | tr -d ' ')" "$(digest "$1")"
}

# Reconstruct the one allowed statement for this role and check every byte.
verify() {
    test "$(wc -c < "$1")" -le 1024 || return 1
    printf '(apa 1 (project %s) (issuer %s) (event %s) (time none) %s)\n' \
        "$project" "$2" "$4" "$5" > "$work/body"
    sig=$(sed -n '2s/^(ed25519 k[0-9a-f]* s\([0-9a-f]*\))$/\1/p' "$1")
    test "${#sig}" -eq 128 || return 1
    { cat "$work/body"; printf '(ed25519 %s s%s)\n' "$3" "$sig"; } | cmp -s - "$1" || return 1
    type=application/vnd.apace.apa.v1
    printf 'DSSEv1 %d %s %d ' "${#type}" "$type" "$(wc -c < "$work/body")" > "$work/message"
    cat "$work/body" >> "$work/message"
    printf '302a300506032b6570032100%s' "${3#k}" | xxd -r -p > "$work/key"
    printf '%s' "$sig" | xxd -r -p > "$work/signature"
    openssl pkeyutl -verify -rawin -pubin -keyform DER -inkey "$work/key" \
        -in "$work/message" -sigfile "$work/signature" > /dev/null
}

# Both builders have the same exact recipe grant. The publisher can select
# that recipe for 0.1.0 and 0.1.1. All events belong to the test project.
record=$(object "$build/writer.apb")
head -n 1 "$build/writer.apb" > "$work/recipe"
test "$(digest "$work/recipe")" = "$recipe"
test "$(object "$dir/built_a.apa")" = "$run_a"
test "$(object "$dir/built_b.apa")" = "$run_b"
verify "$dir/built_a.apa" "$a_id" "$a_key" "$built_a_event" "(built (record $record) (via))"
verify "$dir/built_b.apa" "$b_id" "$b_key" "$built_b_event" "(built (record $record) (via))"
verify "$dir/old.apa" "$publisher_id" "$publisher_key" "$old_event" "(released (0 1 0) (build $run_a))"
verify "$dir/new.apa" "$publisher_id" "$publisher_key" "$new_event" "(released (0 1 1) (build $run_b))"

# A competing publication is part of a separate test inventory only.
verify "$dir/fork.apa" "$publisher_id" "$publisher_key" "$fork_event" "(released (0 1 0) (build $run_b))"
test "$run_a" != "$run_b"
# Even a body naming a permitted selection needs a matching signature.
sed 's/(released (0 1 0)/(released (0 1 1)/' "$dir/fork.apa" > "$work/altered"
if verify "$work/altered" "$publisher_id" "$publisher_key" "$fork_event" "(released (0 1 1) (build $run_b))" 2>"$work/negative"; then
    echo 'Accepted a changed version under the original signature' >&2
    exit 1
fi

# Resolve the whole selected graph before relying on the shared checks.
xxd -r -p docs/fixtures/service/writer.apx.hex > "$work/image"
source=$(object "$build/writer.apace")
image=$(object "$work/image")
plan=$(object "$build/writer.plan")
printf '(apb 1 (source %s) (turn %s) (commit %s) (lower suffix 0 reference) (emit service_x86_64 0 reference) (checks prefix 0))\n' \
    "$source" "$turn" "$commit" | cmp - "$work/recipe"
test "$(sed -n '2p' "$build/writer.apb")" = "(products (plan $plan) (image $image))"
test "$(head -n 1 "$proof")" = "(apv 1 (source ${source#* }) (image ${image#* }) (turn $turn) (commit $commit) (model prefix_x86_64 0))"

# Pin the machine operations used by the guard argument in the worked case.
# Offsets below are file bytes. Recompute every failure edge to trap 67.
guards() {
    xxd -p -c 1 "$1" > "$work/bytes"
    awk '
    function match_bytes(at,bytes) {
        if (substr(hex,2*at+1,length(bytes))!=bytes) exit 1
    }
    function branch(phase,at,op,    displacement) {
        match_bytes(at,"0f" op)
        displacement=b[at+2]+256*b[at+3]+65536*b[at+4]+16777216*b[at+5]
        if (displacement>=2147483648) displacement-=4294967296
        if (at+6+displacement!=140) exit 1
        edges[phase]=edges[phase] " " at
    }
    function source_accepts(s,r,t) {
        if (s>6) return 0
        if (s==6) return (r==s && t==0)
        if (t==1) return (r>s && r<=6)
        return (r==s && t!=0)
    }
    function commit_accepts(s,r,t) {
        if (r>6) return 0
        if (s==6) return (r==s && t==0)
        if (t<1) return 0
        if (t==1) return (r>s)
        return (t<=4 && r==s)
    }
    BEGIN { digits="0123456789abcdef" }
    NR==FNR {
        hex=hex $1
        b[NR-1]=16*(index(digits,substr($1,1,1))-1)+index(digits,substr($1,2,1))-1
        next
    }
    $1=="(retain" { reported[++n]=$0 }
    END {
        match_bytes(140,"0f0b")
        match_bytes(150,"8b450883f806"); branch(0,156,"87")
        match_bytes(192,"8b4d008b45048b550883f806"); branch(1,204,"87")
        match_bytes(210,"83f906742c83fa01"); branch(1,218,"82")
        match_bytes(224,"743283fa04"); branch(1,229,"87")
        match_bytes(235,"39c8"); branch(1,237,"85")
        match_bytes(243,"83fa02742989450cc7451002000000c3")
        match_bytes(259,"39c8"); branch(1,261,"85")
        match_bytes(267,"85d2"); branch(1,269,"85")
        match_bytes(275,"c339c8"); branch(1,278,"86")
        match_bytes(284,"83f806740a89450cc7451001000000c3")
        match_bytes(300,"8b4500034508"); branch(2,306,"82")
        match_bytes(312,"83f806"); branch(2,315,"87")
        if (n!=3 || reported[1]!="(retain 0 1421 67" edges[0] ")" ||
                    reported[2]!="(retain 1 549 67" edges[1] ")" ||
                    reported[3]!="(retain 2 158 67" edges[2] ")") exit 1
        # Values above six need only preserve equality and relative order.
        for (s=0;s<=8;s++) for (r=0;r<=8;r++) for (t=0;t<=4;t++)
            if (source_accepts(s,r,t)!=commit_accepts(s,r,t)) exit 1
    }' "$work/bytes" "$build/writer.apb"
}

# Exercise the same changed image that still passes all 40 APV interactions.
guards "$work/image"
cp "$work/image" "$work/carry"
dd if=/dev/zero of="$work/carry" bs=1 seek=308 count=4 conv=notrunc 2>/dev/null
if guards "$work/carry"; then
    echo 'Missed a disabled carry guard' >&2
    exit 1
fi

# These are trusted local fixture checks. No command comes from a release.
sh "$build/check.sh"
sh docs/fixtures/service-evidence/check.sh

# Local decision cases, after the common program checks. The model has one
# exclusive slot, two places and one worker. It assumes the host contract.
word() {
    od -An -tu1 -j "$1" -N 4 "$work/image" | awk 'NF==4 { print $1+256*$2+65536*$3+16777216*$4 }'
}
width=$(word 20)
limit=$(word 44)
test "$(word 24)" = 1
test "$(word 40)" = 1
test "$width" = 6
test "$limit" = 6
workspace=0
stack=0
for entry in 56 84 112; do
    w=$(word $((entry+20)))
    k=$(word $((entry+24)))
    if [ "$w" -gt "$workspace" ]; then workspace=$w; fi
    if [ "$k" -gt "$stack" ]; then stack=$k; fi
done
storage=$(( 2*((width+3)/4*4) + 4 + 16 + 8 + 8 + workspace + stack ))
test "$storage" = 92

# The competing release only participates in the explicit fork case.
# Policy revision 2 withdraws A. The published bindings survive that change.
decide() {
    case $1 in
        old) selected=$run_a; recorded=$run_a ;;
        new) selected=$run_b; recorded=$run_b ;;
        fork) selected=$run_b; recorded=$run_a ;;
        *) return 1 ;;
    esac
    if [ "$selected" != "$recorded" ]; then echo conflict
    elif [ "$2" = 2 ] && [ "$selected" = "$run_a" ]; then echo rejected
    elif [ "$3" -lt "$limit" ] || [ "$4" -lt "$storage" ]; then echo rejected
    elif [ "$5" = missing ]; then echo incomplete
    else echo qualified
    fi
}
expect() {
    expected=$1
    shift
    actual=$(decide "$@")
    if [ "$actual" != "$expected" ]; then
        printf 'Expected %s, got %s for %s\n' "$expected" "$actual" "$*" >&2
        exit 1
    fi
}

# Outcome, publication, local policy, allowed slot, value bytes, provider model.
expect qualified  old   1 6 92 known
expect qualified  new   1 6 92 known
expect incomplete new   1 6 92 missing
expect rejected   new   1 5 92 known
expect rejected   new   1 6 91 known
expect rejected   old   2 6 92 known
expect qualified  new   2 6 92 known
expect conflict   fork  1 6 92 known
expect conflict   fork  2 6 92 missing
printf 'Service release cases passed for both selections, withdrawal and the competing history.\n'

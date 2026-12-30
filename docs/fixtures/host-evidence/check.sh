#!/bin/sh
# Replay a fixed selection in a model host. These are local test programs.
# Neither the APX image nor the submitted evidence is executed.
set -eu
umask 077
export LC_ALL=C
dir=docs/fixtures/host-evidence
author=apps/author/apace-author
work=$(mktemp -d "${TMPDIR:-/tmp}/host-evidence.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

# Issue all four subjects independently of the proof files.
service=h6161224840a3b047b9a457c3a5ccef5864573c1c717e9a0a3fc8b8a2411633ed
image=ha0bb00ff3ce6a8feb8f1f382d8c2d172c08ac587c4d7e27d0131e7dc21636c34
turn=@be1846a3ca87418fb34ed07cef5ed514
commit=@8a8c2c5849bd4b688d9cd2aa03a8c697
provider=hf290011c6fc5c5295ed504599b32d2ddd71fdc4aa717da39dc2bfa85275d9bf7
queue=@9eb25f149e912865f11bd4d2933160a4
controller=hfefd470370af764a7d9389c55159c7ebf94812f82a87f94e4878c700786dd24f
adapter=@389a13d6d8d05b251d1a89fbf857c86e
host=@7993dabc878d862ac6173ead173879ca
base=hec2d2cb969c9187fd6ced1a9565734adc6dacc63fbafcd6600f76c6e4bc0c7e9
charge=h0d5135fb10aa5406945ec021e6a8ea96df4847fc8916d873d7b1ae038d8f2b8a
early=hfa59f114eb638e8aa8688e81099c31f331e9e9deb40d8319758f7925eb8371da
repeat=h213d618cb2d4220324e18c15b24c002767f1145d7a0a54cedf87837e90fbf83c
revoke=he78d754988dd273b629ca8dbe8936004c307cd3ae08bb0f44928c1ebb882a4a4
wake=ha61b58a5a46ce50f3d82a4d56d887905ba5ead303f88e940131dfc55eb01a979

pin() {
    test "h$(openssl dgst -sha256 -r "$1" | awk '{print $1}')" = "$2"
}
source_file() {
    "$author" canon "$1" > "$work/$2"
    pin "$work/$2" "$2"
    "$author" check "$work/$2" >/dev/null
}
draft() {
    "$author" change "$dir/host.apace" < "$dir/$1.change" > "$work/$2"
    pin "$work/$2" "$2"
    "$author" check "$work/$2" >/dev/null
}
pin docs/fixtures/service-build/writer.apace "$service"
xxd -r -p docs/fixtures/service/writer.apx.hex > "$work/image"
pin "$work/image" "$image"
source_file docs/fixtures/provider/queue.apace "$provider"
source_file docs/fixtures/adapter-evidence/adapter.apace "$controller"
source_file "$dir/host.apace" "$base"
draft charge "$charge"
draft early "$early"
draft repeat "$repeat"
draft revoke "$revoke"
draft wake "$wake"

# The bridge uses the verified service equations, queue protocol and adapter
# phase map. Require their independent proofs before deriving the product.
test "$(head -1 docs/fixtures/service-evidence/writer.apv)" = \
    "(apv 1 (source $service) (image $image) (turn $turn) (commit $commit) (model prefix_x86_64 0))"
test "$(head -1 docs/fixtures/provider-evidence/queue.apv)" = \
    "(apv 2 (source $provider) (entry $queue) (model queue_write 0))"
test "$(head -1 docs/fixtures/adapter-evidence/adapter.apv)" = \
    "(apv 3 (source $controller) (entry $adapter) (model callback_write 0))"
sh docs/fixtures/service-evidence/check.sh
sh docs/fixtures/provider-evidence/check.sh
sh docs/fixtures/adapter-evidence/check.sh

model() {
    program=$1
    subject=$2
    shift 2
    header="(apv 4 (host $subject $host) (service $service $image $turn $commit) (provider $provider $queue) (adapter $controller $adapter) (model writer_handover 0))"
    awk -v host="$host" -v adapter="$adapter" -v queue="$queue" \
        -v header="$header" -v domain="$work/domain" -v workers="$work/workers" \
        -f docs/fixtures/provider-evidence/source.awk -f docs/fixtures/adapter-evidence/model.awk \
        -f "$dir/model.awk" -f "$dir/$program.awk" \
        "$work/$subject" "$work/$controller" "$work/$provider" "$@"
}
model closure "$base" > "$work/domain"
test "$(head -1 "$work/domain")" = '16660 371924 314808 31904'
model examples "$base"

# Compile the pinned programs as private functions beside one local driver.
# No subject comes from an evidence file. The same rows, with an independent
# prediction of each fault, must reproduce every published byte.
# Keep the same frame order across awk implementations.
sort "$work/workers" > "$work/ordered"
awk -v work="$work" -f "$dir/native.awk" "$work/domain" "$work/ordered" > "$work/frames.hex"
xxd -r -p "$work/frames.hex" > "$work/frames"
test "$(wc -c < "$work/frames")" -eq $((32701 * 16))
native() {
    {
        printf '(apace 0)\n'
        sed '/^(apace 0)/d; s/(export run)/(export)/' "$work/$2" "$work/$controller" "$work/$provider"
        cat "$dir/batch.apace"
    } > "$work/batch"
    "$author" build "$work/batch" "$work/$1.runner"
    "$work/$1.runner" < "$work/frames" > "$work/result"
    xxd -r -p "$work/$1.hex" > "$work/$1.expected"
    test "$(wc -c < "$work/$1.expected")" -eq $((32701 * 14))
    cmp "$work/$1.expected" "$work/result"
    if [ "$1" != base ] && cmp -s "$work/base.expected" "$work/result"; then
        echo "The $1 edit escaped the native comparison." >&2
        exit 1
    fi
}
native base "$base"
native charge "$charge"
native early "$early"
native repeat "$repeat"
native revoke "$revoke"
native wake "$wake"
echo 'Native replay passed 31,904 host, 136 adapter and 661 queue calls for each of six builds.'

expect() {
    expected=$1
    subject=$2
    shift 2
    test "$#" -le 16
    for file do
        shift
        if test "$(wc -c < "$file")" -le 4096 &&
           test "$(tail -c 1 "$file" | wc -l)" -eq 1 &&
           test "$(tr -d '\012\040-\176' < "$file" | wc -c)" -eq 0; then
            set -- "$@" "$file"
        fi
    done
    actual=$(model evidence "$subject" "$@")
    if test "$actual" != "$expected"; then
        printf 'Expected %s, got %s for %s\n' "$expected" "$actual" "$*" >&2
        exit 1
    fi
}
all=$dir/host.apv
ok='established 31904/31904'
empty='unknown 0/31904 start'
expect "$ok" "$base" "$all"
expect "$empty" "$base"
expect "$empty" "$early" "$all"

# Groups are indivisible. A proposed count never sets the search bound.
sed 's/ (wake 2008)//' "$all" > "$work/rest"
sed 's/(cases .* (wake /(cases (wake /' "$all" > "$work/end"
sed 's/(wake 2008)/(wake 2007)/' "$work/end" > "$work/bad"
expect 'unknown 2008/31904 start' "$base" "$work/end" "$work/end"
expect 'unknown 29896/31904 wake' "$base" "$work/rest" "$work/bad"
expect "$ok" "$base" "$work/rest" "$work/end"
sed 's/states 16660/states 16659/' "$all" > "$work/bad"
expect "$empty" "$base" "$work/bad"

# Malformed evidence or a different component cannot supply a derivation.
for pattern in 's/(service h6/(service h7/' 's/ ha0bb/ hb0bb/' 's/(provider hf/(provider he/' \
               's/(adapter hf/(adapter he/' 's/(wake 2008)/(wake 02008)/' \
               's/(wake 2008)/(wake 2008) (wake 2008)/' 's/(wake 2008)/(wake 2008) (start 3440)/'; do
    sed "$pattern" "$work/end" > "$work/bad"
    expect "$empty" "$base" "$work/bad"
done
{ cat "$work/end"; tail -1 "$work/end"; } > "$work/bad"
expect "$empty" "$base" "$work/bad"
head -c "$(($(wc -c < "$work/end")-1))" "$work/end" > "$work/bad"
expect "$empty" "$base" "$work/bad"
{ cat "$work/end"; printf '\000\n'; } > "$work/bad"
expect "$empty" "$base" "$work/bad"

# A failed attempt leaves a gap. A checked first disagreement refutes it.
sed "s/$base/$wake/" "$work/end" > "$work/attempt"
expect "$empty" "$wake" "$work/attempt"
expect 'refuted 3 report' "$charge" "$dir/charge.apv"
expect 'refuted 6 move' "$early" "$dir/early.apv"
expect 'refuted 8 start' "$revoke" "$dir/revoke.apv"
expect 'refuted 15 commit' "$repeat" "$dir/repeat.apv"
expect 'refuted 16 wake' "$wake" "$work/attempt" "$dir/wake.apv"
sed 's/observed 2/observed 1/' "$dir/early.apv" > "$work/invented"
expect "$empty" "$early" "$work/invented"
sed 's/pause move/pause move move/' "$dir/early.apv" > "$work/invented"
expect "$empty" "$early" "$work/invented"
sed 's/ drain / /' "$dir/wake.apv" > "$work/invented"
expect "$empty" "$wake" "$work/invented"
sed 's/events start/events publish start/' "$dir/charge.apv" > "$work/invented"
expect "$empty" "$charge" "$work/invented"
sed 's/observed 1/observed 01/' "$dir/charge.apv" > "$work/invented"
expect "$empty" "$charge" "$work/invented"
printf 'APV 4 passed 16,660 states, 371,924 transitions and five counterexamples.\n'

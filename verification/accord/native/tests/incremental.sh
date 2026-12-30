#!/bin/sh
# Exercise two independently configured native installations against a private store.
set -eu
umask 077
export LC_ALL=C
if [ "$#" -ne 3 ] || [ ! -x "$1/accord" ] || [ ! -x "$2/accord" ] || [ ! -f "$3" ]; then
    echo "Usage: $0 FIRST_INSTALL_DIR SECOND_INSTALL_DIR FLIP_FIXTURE_PATH" >&2
    exit 2
fi
cache_root() {
    set -- "$1"/verified.????????
    [ "$#" -eq 1 ] && [ -d "$1" ] && [ ! -L "$1" ] || exit 1
    CDPATH='' cd -P "$1" && pwd
}
left=$1/accord
right=$2/accord
first=$(cache_root "$1")
second=$(cache_root "$2")
[ "$first" != "$second" ] || { echo 'Use two separate native builds.' >&2; exit 2; }

# Only touch the cache slots created for this new project. Never clear either index.
project=$("$left" id)
printf '%s\n' "$project" | grep -Eq '^@[0-9a-f]{32}$'
[ "${#project}" -eq 33 ]
for index in "$first" "$second"; do
    for path in "$index/$project"-*; do [ ! -e "$path" ] && [ ! -L "$path" ] || exit 1; done
done
scratch=$(mktemp -d "${TMPDIR:-/tmp}/native-history.XXXXXXXX")
first_slot=
second_slot=
cleanup() {
    rm -rf "$scratch"
    if [ -n "$first_slot" ]; then rm -rf "$first_slot"; fi
    if [ -n "$second_slot" ]; then rm -rf "$second_slot"; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
new_slot() {
    set -- "$1/$project"-*
    [ "$#" -eq 1 ] && [ -d "$1" ] && [ ! -L "$1" ] || exit 1
    printf '%s\n' "$1"
}
db=$scratch/store
tree=$scratch/tree
mkdir "$db" "$tree"
cp "$3" "$tree/module"
printf 'asset\000\377' > "$tree/asset"
printf 'first checkpoint\n' > "$scratch/note"
author=$("$left" id)
source=$("$left" snapshot "$db" "$tree" --file asset --source module)
empty=$("$left" snapshot "$db" "$tree")
catalog=$db/objects/.checkpoints-$project/catalog

# Check the complete report, including the difference between events and revisions.
report() {
    expected=$(printf '{"head":"%s","events":%d,"revisions":%d,"reused":%d,"replayed":%d}' \
        "$2" "$3" "$4" "$5" "$(($3 - $5))")
    actual=$("$1" verify-history "$db" "$project" ${6:+"$6"})
    if [ "$actual" != "$expected" ]; then
        printf 'Expected %s\nReceived %s\n' "$expected" "$actual" >&2
        exit 1
    fi
}
reject() {
    if "$left" "$@" > "$scratch/out" 2> "$scratch/error"; then
        echo "Unexpected success for $*" >&2
        exit 1
    fi
    [ ! -s "$scratch/out" ] && [ -s "$scratch/error" ] || exit 1
}
publish() {
    "$right" checkpoint "$db" "$project" "$1" --parent "$base" --event "$2" \
        --author "$author" > "$scratch/reply"
}
# Change the ordered catalog deliberately while keeping its checksum correct.
replace_rows() {
    {
        printf '(checkpoints 0 %s)\n' "$project"
        printf '%s\n' "$@"
    } > "$scratch/rows"
    "$left" key "$scratch/rows" > "$scratch/next"
    cat "$scratch/rows" >> "$scratch/next"
    mv -f "$scratch/next" "$catalog"
}

report "$left" none 0 0 0
reject verify-history "$db" "$project" --invalid
"$left" checkpoint "$db" "$project" "$source" --parent none --event "$("$left" id)" \
    --note "$scratch/note" --author "$author" > "$scratch/initial"
first_slot=$(new_slot "$first")
base=$("$left" head "$db" "$project")
report "$left" "$base" 1 1 1
report "$right" "$base" 1 1 0
second_slot=$(new_slot "$second")
receipt_a=$("$right" id)
receipt_b=$("$right" id)
publish "$source" "$receipt_a"
publish "$source" "$receipt_b"
publish "$empty" "$("$right" id)"
head=$("$right" head "$db" "$project")
report "$right" "$head" 4 2 4
report "$left" "$head" 4 2 1
report "$left" "$head" 4 2 4
"$left" log "$db" "$project" > "$scratch/warm"
"$left" receipt "$db" "$project" "$receipt_b" > "$scratch/saved"
grep -Fq '"status":"unchanged"' "$scratch/saved"
report "$left" "$head" 4 2 0 --full
"$left" log "$db" "$project" > "$scratch/replayed"
"$left" receipt "$db" "$project" "$receipt_b" > "$scratch/replayed-receipt"
cmp "$scratch/warm" "$scratch/replayed"
cmp "$scratch/saved" "$scratch/replayed-receipt"
report "$left" "$head" 4 2 4
reject checkpoint "$db" "$project" "$source" --parent "$head" --event "$("$left" id)" --author "$author"
grep -q 'retired' "$scratch/error"

# Keep the same head while reordering two receipts and then replacing one.
a=$(sed -n '4p' "$catalog")
b=$(sed -n '5p' "$catalog")
replace_rows "$base" "$b" "$a" "$head"
report "$left" "$head" 4 2 0
report "$left" "$head" 4 2 4
replacement=$("$left" id)
"$left" get "$db" "$a" > "$scratch/old"
sed "s/$receipt_a/$replacement/" "$scratch/old" > "$scratch/new"
updated=$("$left" put "$db" "$scratch/new")
replace_rows "$base" "$b" "$updated" "$head"
report "$left" "$head" 4 2 0
reject receipt "$db" "$project" "$receipt_a"
"$left" receipt "$db" "$project" "$replacement" > "$scratch/current"
grep -Fq "$replacement" "$scratch/current"
report "$left" "$head" 4 2 4

# A duplicate after a valid prefix must not replace the marker or emit part of a log.
cp "$catalog" "$scratch/good"
replace_rows "$base" "$b" "$updated" "$head" "$updated"
reject log "$db" "$project"
reject verify-history "$db" "$project" --full
mv -f "$scratch/good" "$catalog"
report "$left" "$head" 4 2 4

# Each marker is an empty regular file named by the key of the checked prefix.
set -- "$first_slot"/*
[ "$#" -eq 1 ] && [ -f "$1" ] && [ ! -L "$1" ] && [ ! -s "$1" ] || exit 1
marker=$1
rm "$marker"
(set +x; ulimit -f 0; report "$left" "$head" 4 2 0)
report "$left" "$head" 4 2 4
printf 'damage' > "$marker"
report "$left" "$head" 4 2 0
[ ! -s "$marker" ]
report "$left" "$head" 4 2 4
chmod 640 "$marker"
report "$left" "$head" 4 2 0
chmod 600 "$marker"
chmod 750 "$first_slot"
report "$left" "$head" 4 2 0
chmod 700 "$first_slot"
mv "$marker" "$scratch/original"
ln -s "$scratch/original" "$marker"
report "$left" "$head" 4 2 0
[ -L "$marker" ]
rm "$marker"
junk=$first_slot/invalid-$project
: > "$junk"
report "$left" "$head" 4 2 0
[ -f "$junk" ] && [ ! -e "$marker" ] || exit 1
mv "$scratch/original" "$marker"
report "$left" "$head" 4 2 0
rm "$junk"
report "$left" "$head" 4 2 4
# A valid key spelling with an impossible prefix length must also miss.
mv "$marker" "$first_slot/9999 ${marker##* }"
report "$left" "$head" 4 2 0
report "$left" "$head" 4 2 4

# Verify every dependency of the old source even when the latest tree is empty.
note=$("$left" key "$scratch/note")
asset=$("$left" key "$tree/asset")
part=$(printf '(label cell)\n' | "$left" key)
cp "$catalog" "$scratch/baseline"
for key in "$note" "$base" "$updated" "$part" "$asset"; do
    object=$db/objects/$key
    cp -p "$object" "$scratch/backup"
    chmod 600 "$object"
    printf '\377' | dd of="$object" bs=1 conv=notrunc 2>/dev/null
    touch -r "$scratch/backup" "$object"
    chmod 400 "$object"
    reject verify-history "$db" "$project"
    grep -Fq "$key" "$scratch/error"
    reject verify-history "$db" "$project" --full
    reject checkpoint "$db" "$project" "$empty" --parent "$head" --event "$("$left" id)" --author "$author"
    cmp "$scratch/baseline" "$catalog"
    mv -f "$scratch/backup" "$object"
done
report "$left" "$head" 4 2 4
"$left" restore "$db" "$project" "$base" --parent "$head" --event "$("$left" id)" \
    --author "$author" > "$scratch/restored"
tip=$("$left" head "$db" "$project")
report "$left" "$tip" 5 3 5
report "$right" "$tip" 5 3 0
report "$right" "$tip" 5 3 5
echo 'Native history replay, exact prefixes, cache isolation and dependency checks passed.'

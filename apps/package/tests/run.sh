#!/bin/sh
set -eu
umask 077
export LC_ALL=C
cd "$(dirname "$0")/../../.."
w=$(mktemp -d "${TMPDIR:-/tmp}/apace-package-tests.XXXXXXXX")
trap 'rm -rf "$w"' EXIT
a=apps/author/apace-author
root=apps/package/example
pack() { "$a" package "$@" +std_binary +std_bounds +std_sequence; }
reject() {
    message=$1; shift
    if "$a" package "$@" > "$w/out" 2> "$w/error"; then echo "Unexpected package: $*" >&2; exit 1; fi
    test ! -s "$w/out"
    grep -Fq "$message" "$w/error" || { cat "$w/error" >&2; exit 1; }
}
pack --lock "$root" > "$w/lock"
cmp "$w/lock" "$root/apace.lock"
pack "$root" > "$w/program"
"$a" package "$root" +std_sequence +std_bounds +std_binary > "$w/reordered"
cmp "$w/program" "$w/reordered"
"$a" build "$w/program" "$w/demo"
check() {
    printf '%b' "$1" | "$w/demo" > "$w/actual"
    printf '%b\000\000\000' "$2" | cmp - "$w/actual"
}
check '\000abc' '\000'
check 'a\000b\000' '\001'
check 'ab\000c' '\002'
check '123\000' '\003'
check '1234' '\004'
if printf ab | "$w/demo" > "$w/out"; then exit 1; fi
test ! -s "$w/out"
"$a" prove "$w/program" range_fits
"$a" prove "$w/program" read_u32_le
"$a" prove "$w/program" encode_u32_le
"$a" prove "$w/program" locate_zero

# Read e_machine from the four bytes starting at the ELF e_type field.
"$a" package apps/package/elf +std_binary +std_bounds > "$w/elf"
"$a" prove "$w/elf" read_u16_le
"$a" prove "$w/elf" read_machine
# Checking capacity instead of the received byte count must break the contract.
sed 's/(call fits used pos (u32 2))/(call fits (len src) pos (u32 2))/' "$w/elf" > "$w/padded"
if "$a" prove "$w/padded" read_u16_le --json > "$w/verdict"; then exit 1; fi
grep -Fq '"status":"refuted"' "$w/verdict"
"$a" build "$w/elf" "$w/machine"
dd if=bootstrap/seed/0/expander.elf bs=1 skip=16 count=4 2>/dev/null > "$w/fields"
"$w/machine" < "$w/fields" > "$w/actual"
printf '\076\000\000\000' | cmp - "$w/actual"
printf '\002\000\064\376' | "$w/machine" > "$w/actual"
printf '\064\376\000\000' | cmp - "$w/actual"
printf '\002\000\000\000' | "$w/machine" > "$w/actual"
printf '\000\000\000\000' | cmp - "$w/actual"
for short in '' a ab abc; do
    status=0
    printf '%s' "$short" | "$w/machine" > "$w/actual" || status=$?
    test "$status" = 1
    test ! -s "$w/actual"
done

# The second specialization is checked even with no u32 call in the root.
test "$(grep -c '(label find_first)' "$w/program")" = 2
for id in $(awk '/\(label find_first\)/ {print $2}' "$w/program"); do
    "$a" prove "$w/program" "$id"
done
cp -R "$root" "$w/client"
sed 's/dbc76 u8/dbc76 u32/;s/(call locate (call encode word) 0)/(call locate (put (fill u32 4 word) 3 (u32 0)) (u32 0))/' \
    "$root/main.apace" > "$w/client/main.apace"
pack "$w/client" > "$w/other"
"$a" build "$w/other" "$w/word"
printf 'abc\000' | "$w/word" > "$w/actual"
printf '\003\000\000\000' | cmp - "$w/actual"
printf '\000\000\000\000' | "$w/word" > "$w/actual"
printf '\000\000\000\000' | cmp - "$w/actual"
reject 'Missing dependency' "$root" +std_binary +std_sequence
reject 'Duplicate package' "$root" +std_bounds +std_binary +std_sequence +std_sequence
cp -R stdlib/std_bounds "$w/bounds"
printf '\n' >> "$w/bounds/bounds.apace"
"$a" package "$root" "$w/bounds" +std_binary +std_sequence > "$w/spaced"
cmp "$w/spaced" "$w/program"
sed 's/label range_fits/label other/' stdlib/std_bounds/bounds.apace > "$w/bounds/bounds.apace"
reject 'differ from apace.lock' "$root" +std_binary "$w/bounds" +std_sequence
echo '(2 0 0)' > "$w/bounds/apace.version"
reject 'Version outside' --lock "$root" +std_sequence +std_binary "$w/bounds"
echo '(1 0 0)' > "$w/bounds/apace.version"
sed 's/(export range_fits)/(export)/' stdlib/std_bounds/bounds.apace > "$w/bounds/bounds.apace"
reject 'Private dependency' --lock "$root" +std_binary "$w/bounds" +std_sequence
sed 's/ @a5afc2a160ce49e7bb1e92208ee3b6c7//' "$root/apace.pkg" > "$w/client/apace.pkg"
reject 'Missing direct import' --lock "$w/client" +std_binary +std_bounds +std_sequence
cp "$root/apace.pkg" "$w/client/"
sed 's/dbc76 u8/dbc76 u8 u32/' "$root/main.apace" > "$w/client/main.apace"
reject 'Wrong type arguments' --lock "$w/client" +std_binary +std_bounds +std_sequence
sed 's/(of \(@[0-9a-f]*\) u8)/\1/' "$root/main.apace" > "$w/client/main.apace"
reject 'Missing type arguments' --lock "$w/client" +std_binary +std_bounds +std_sequence
# A generic function can forward both parameters to a nominal record,
# including the cases where the two types differ.
cp "$root/main.apace" "$w/client/"
record=@34b5540c625c42f8b7ce3857936b8d7f
reader=@397d8bd4e7a04867aa81f84aa48b1987
sed "s/(members /(members $record $reader /" "$root/apace.pkg" > "$w/client/apace.pkg"
cat > "$w/client/records.apace" <<END
(apace 0)
(type $record (label row) (shape (params t u) (record (key (param t)) (data (param u)))))
(fn $reader (label row_key) (export)
  (contract (params t u)
    (in (row (of $record (param t) (param u)))) (out (param t))
    (require true) (ensure (eq result (field row key))))
  (body (field row key)))
END
pack "$w/client" > "$w/rows"
test "$(grep -c '(label row)' "$w/rows")" = 4
test "$(grep -c '(label row_key)' "$w/rows")" = 4
for id in $(awk '/\(label row_key\)/ {print $2}' "$w/rows"); do
    "$a" prove "$w/rows" "$id"
done
sed 's/(body (field row key))/(body (let r row (field r key)))/' "$w/client/records.apace" > "$w/new"
mv "$w/new" "$w/client/records.apace"
pack "$w/client" > "$w/refactor"
"$a" impact "$w/rows" "$w/refactor" > "$w/report"
grep -Fq '4 established, 0 refuted, 0 unknown' "$w/report"
sed 's/(param u)/(param missing)/' "$w/client/records.apace" > "$w/new"
mv "$w/new" "$w/client/records.apace"
reject 'Free type parameter' --lock "$w/client" +std_binary +std_bounds +std_sequence
sed 's/(requires)/(requires (need @8c8ee6a5b01942f69dda58b1f6462a21 (1 0 0) (2 0 0) (imports @a146009d1144448185d3a3f06c93bd7c)))/' \
    stdlib/std_bounds/apace.pkg > "$w/bounds/apace.pkg"
reject 'Cyclic package requirements' --lock "$root" +std_binary "$w/bounds" +std_sequence
echo 'Local pins, exact imports, ELF field reads and both word specializations passed.'

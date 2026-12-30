# Apace B for Apple silicon

The [layout passes](layout.apace), [optimizer](optimize.apace), [arm64 backend](arm64.apace) and [Mach-O writer](macho.apace) are Apace definitions for compiler B. The compiler reads one canonical Apace stream on stdin and emits a relocatable object on stdout. See the [target notes](../../docs/macos.md) for the calling convention and object layout.

## Compile a program on the Mac

With the native compiler from the rebuild below, run these commands from the repository root. The compiler, the application and all tests are written in Apace. Apple's driver links the object with libSystem and signs the executable locally. No Linux environment is needed after the first build.

```sh
set -eu
umask 077
out=$(mktemp -d /tmp/apace-run.XXXXXXXX)
"$work/mac0" < apps/inspect/inspect.apace > "$out/apace-inspect.o"
xcrun clang -arch arm64 -mmacosx-version-min=11.0 -Wl,-adhoc_codesign "$out/apace-inspect.o" -o "$out/apace-inspect"
codesign --verify --strict "$out/apace-inspect"
"$out/apace-inspect" < bootstrap/seed/0/expander.elf
```

The [inspector](../../apps/inspect/readme.md) runs on macOS and reads Linux x86-64 ELF files. Keep outputs in private directories, discard files on failure and only execute trusted programs.

## Optimizations

The compiler applies [these passes](../../docs/macos.md#optimizations) automatically. Rebuilding the same [inspector source](../../apps/inspect/inspect.apace) gives the following sizes in bytes.

| Build | Object | `__text` | Writable frames |
|---|---:|---:|---:|
| With constant bytes, array destinations and local registers | 13,192 | 12,628 | 16,909,288 |
| With frame ordering and loop reuse added | 9,680 | 9,116 | 16,860,820 |

Use `wc -c "$work/inspect.o"` and `otool -l "$work/inspect.o"` after the rebuild. Both text sections contain 45 inline data words. Subtract them from the word counts to obtain 3,112 and 2,234 instructions. These are static counts. The 16 MiB input limit is unchanged.

The inspector skips non-loadable headers without copying its accumulator. Each loadable header stages 103 writes in 824 bytes and commits them in order. Full-output copies remain outside the header loop. The 35-byte error message fits in nine inline words including padding. The error path copies them once and clears the unused suffix.

## Rebuild from Linux B2

Start in an isolated Linux x86-64 environment after the [verified B2 build](../readme.md#rebuild-from-source). Use the same shell with `b` and `work` still set. B has a single canonical source stream with no imports. The following assembly of that stream keeps the pinned Linux source intact. The Mac build extends staging, assigns loop storage, reorders frames and lowers literals in `compile`, then selects ARM64 row sizing and Mach-O emission. Append the target definitions in ID order. The input and assembled source checks guard against changes to the splice points.

```sh
set -eu
umask 077
sha256sum -c compiler/macos/sha256sums
LC_ALL=C sed '
/(label compile) / {
 s/(use native_width @[^)]*)/(use batchable @da640000000000000000000000000037) (use trip_count @da640000000000000000000000000036) (use commit_array @da640000000000000000000000000039) (use unchanged @da640000000000000000000000000033) (use loop_storage @da640000000000000000000000000035) (use relocate @da640000000000000000000000000032) (use place_update @da640000000000000000000000000020) (use lower_byte @da640000000000000000000000000022) (use arm_width @da64000000000000000000000000001a) (use emit_macho @da64000000000000000000000000001f)/
 s/(if (eq op 32) 2 3)/(if (eq op 32) 2 (if (and (eq op 41) (call batchable i (at lhs ty) (at widths ty) ends kinds val link)) 7 3))/
 s/(if (eq tag 3) (if (loop (match_path (pair i i))/(if (or (eq tag 3) (eq tag 7)) (if (loop (match_path (pair i (if (eq tag 7) (add i (u32 4)) i)))/
 s/(let held (add saved /(let held (add (if (eq tag 7) (add saved (mul (call trip_count i ends kinds val) (u32 2))) saved) /
 s/(let append (and (eq phase 9) (or (eq tag 2) (eq tag 4)))/(let append (and (eq phase 9) (or (eq tag 7) (or (eq tag 2) (eq tag 4))))/
 s/(let index_node (at ends (add task (u32 2))) .* (pair task (u32 0)))))/(pair (pair (call commit_array task loop_id parts update_of staged places ends kinds val types lhs widths) 1) (pair task (u32 0)))/
 s/(let base (at tails loop_id) (let words /(let words /
 s/(let after_state (add base words)/(let storage (call loop_storage role loop_id words roles kinds link ends places tails) (let after_state (second storage)/
 s/(let copy_state (and (eq op 44) (not (eq (at staged i) 1)))/(let copy_state (and (eq op 44) (not (or (eq (at staged i) 1) (call unchanged (add i (u32 2)) loop_id kinds link))))/
 s/(eq op 44)) base (at places loop_id)/(eq op 44)) (first storage) (at places loop_id)/
 s/(let places (first (second (first (second slotspass))))/(let places (call relocate (first (second (first (second slotspass)))) (first (second (second (second slotspass)))) nodes roles defns defined)/
 s/(let write_here (or (gt tag 0)/(let write_here (or (or (gt tag 0) (call place_update owner operator col tag (at kinds (add i (u32 1)))))/
 s/(if (eq op 2) (pair (pair (pair (pair 5 d) (pair (at val i) (pair (u32 0) (u32 0)))) 9) (pair (u32 0) (u32 0)))/(if (eq op 2) (call lower_byte i d up roles kinds ends val places)/
 s/) event) (pair more (first (second cmd)))/) (if (eq code 49) (at rank rd) event)) (pair more (first (second cmd)))/
 s/(u32 470) (fill u32 1048576/(u32 884) (fill u32 1048576/
 s/(call native_width code rb rc)/(call arm_width code ra rb rc rd (or (eq row_count (u32 0)) (eq (at codes (sub row_count (u32 1))) 1)))/
 s/(sub file_bytes (u32 149))/(sub file_bytes (u32 172))/
 s/(let adapter (sub file_bytes .* (let message (call diagnostic (first lowerpass))/(call emit_macho kinds ends val file_bytes (mul high (u32 4)) (mul (at places entry) (u32 4)) (at rhs input_type) (at rhs bytes_type) (at targets (add entry (u32 1))) row_count offsets targets codes aa bb cc dd used)))))))))) (let message (call diagnostic (first lowerpass))/
}
' compiler/b.apace > "$work/mac.apace"
cat compiler/macos/arm64.apace compiler/macos/macho.apace compiler/macos/optimize.apace compiler/macos/layout.apace >> "$work/mac.apace"
printf '%s  %s\n' c82b0a9179dd43810fd1e43bc4e8b955754d0b57966430c4b4bdadb152ed778d "$work/mac.apace" | sha256sum -c -
"$b/b2" < "$work/mac.apace" > "$work/cross"
printf '%s  %s\n' f5fd7ca26f0b2e6732a8038334402e8c5a8412b0a16fb80fee279e842da9ba19 "$work/cross" | sha256sum -c -
chmod 700 "$work/cross"
"$work/cross" < "$work/mac.apace" > "$work/mac0.o"
"$work/cross" < docs/fixtures/reverse.apace > "$work/reverse.cross.o"
"$work/cross" < apps/inspect/inspect.apace > "$work/inspect.cross.o"
```

On the Mac, set `work` to a fresh private directory and transfer `mac.apace`, `mac0.o`, `reverse.cross.o` and `inspect.cross.o` there. Start at the repository root. Keep the same paths for a shared private build directory.

```sh
set -eu
umask 077
printf '%s  %s\n' c82b0a9179dd43810fd1e43bc4e8b955754d0b57966430c4b4bdadb152ed778d "$work/mac.apace" | shasum -a 256 -c -
printf '%s  %s\n' c256eeaf9cd026e650ae23286dad65e7b0bfecdbee6880769d8020e0fa60f9d7 "$work/mac0.o" | shasum -a 256 -c -
link_apace_mac() {
    xcrun clang -arch arm64 -mmacosx-version-min=11.0 -Wl,-adhoc_codesign "$1.o" -o "$1"
    codesign --verify --strict "$1"
    test "$(lipo -archs "$1")" = arm64
}
link_apace_mac "$work/mac0"
"$work/mac0" < "$work/mac.apace" > "$work/mac1.o"
cmp "$work/mac0.o" "$work/mac1.o"
link_apace_mac "$work/mac1"
"$work/mac1" < "$work/mac.apace" > "$work/mac2.o"
cmp "$work/mac1.o" "$work/mac2.o"
link_apace_mac "$work/mac2"
"$work/mac2" < docs/fixtures/reverse.apace > "$work/reverse.o"
cmp "$work/reverse.cross.o" "$work/reverse.o"
"$work/mac2" < apps/inspect/inspect.apace > "$work/inspect.o"
cmp "$work/inspect.cross.o" "$work/inspect.o"
```

The three compiler objects match in all 253,856 bytes. This is a development fixed point under the [seed trust assumptions](../../bootstrap/seed/0/readme.md). The checks compare objects before host linking. The local run used Apple silicon, macOS 27.2.1, SDK 27.2 and linker 27037.1. The deployment target is 11.0. Older OS releases have not been tested.

## Target checks

Continue in the same Mac shell. [Branches](tests/branches.apace) checks a slot at offset 65,536 and both directions of a 2 MiB transfer, including the conditional skip and branch PC. The test uses zero-length input and output. [Exits](tests/exits.apace) selects normalized status, length, contract, multiplication and bounds failures by input byte.

```sh
cat compiler/macos/tests/branches.apace compiler/macos/arm64.apace > "$work/branches.apace"
"$work/mac0" < "$work/branches.apace" > "$work/branches.o"
"$work/mac0" < compiler/macos/tests/exits.apace > "$work/exits.o"
for name in reverse inspect branches exits
do
    link_apace_mac "$work/$name"
done
"$work/branches" < /dev/null
printf ba > "$work/expected"
printf ab | "$work/reverse" > "$work/output"
cmp "$work/expected" "$work/output"
"$work/inspect" < bootstrap/seed/0/expander.elf > "$work/output"
cmp apps/inspect/tests/expander.txt "$work/output"
for code in 0 1 64 66 67 68 69 70 71
do
    printf '%02x' "$code" | xxd -r -p > "$work/input"
    if test "$code" = 64; then printf x >> "$work/input"; fi
    rc=0
    "$work/exits" < "$work/input" > "$work/output" 2> "$work/error" || rc=$?
    test "$rc" = "$code"
    case "$code" in
        0) cmp "$work/input" "$work/output"
           test ! -s "$work/error" ;;
        1) cmp "$work/input" "$work/error"
           test ! -s "$work/output" ;;
        *) test ! -s "$work/output"
           test ! -s "$work/error" ;;
    esac
done
rc=0
"$work/exits" <&- > "$work/output" 2> "$work/error" || rc=$?
test "$rc" = 65
test ! -s "$work/output"
test ! -s "$work/error"
```

[Registers](tests/registers.apace) checks promotion, adjacent reuse, the branch barrier and the resulting byte offsets. [Updates](tests/updates.apace) builds a 16 MiB array with repeated literal writes and a dynamic final update. Allocating a separate buffer per update would exceed B’s storage cap. [Aliases](tests/aliases.apace) exercises borrowed input, a conditional initializer, a private call and both dynamic and constant bounds failures.

```sh
cat compiler/macos/tests/registers.apace compiler/macos/arm64.apace compiler/macos/optimize.apace > "$work/registers.apace"
"$work/mac0" < "$work/registers.apace" > "$work/registers.o"
"$work/mac0" < compiler/macos/tests/updates.apace > "$work/updates.o"
"$work/mac0" < compiler/macos/tests/aliases.apace > "$work/aliases.o"
for name in registers updates aliases
do
    link_apace_mac "$work/$name"
done
"$work/registers" < /dev/null
printf '\017' | "$work/updates" > "$work/output"
printf 'compiler checks!\000\000\000\000' > "$work/expected"
cmp "$work/expected" "$work/output"
printf '\000' | "$work/aliases" > "$work/output"
printf '\002' | "$work/aliases" >> "$work/output"
printf 'BACEEaABEe' > "$work/expected"
cmp "$work/expected" "$work/output"
for code in 5 6
do
    rc=0
    printf "\\00$code" | "$work/aliases" > "$work/output" 2> "$work/error" || rc=$?
    test "$rc" = 71
    test ! -s "$work/output"
    test ! -s "$work/error"
done
```

[Layout](tests/layout.apace) checks frame order, equal sizes, an empty frame, an intervening type declaration and an offset inside a 16 MiB frame. [Accumulation](tests/accumulate.apace) checks unchanged iterations, repeated byte indices, word writes, reads of the original state, a loop that needs earlier writes and a `stop` that swaps two values. Input 1 fails the last byte index before a later division by zero. Input 2 reaches that division.

```sh
cat compiler/macos/tests/layout.apace compiler/macos/layout.apace > "$work/layout.apace"
"$work/mac0" < "$work/layout.apace" > "$work/layout.o"
link_apace_mac "$work/layout"
"$work/layout" < /dev/null
"$work/mac0" < compiler/macos/tests/accumulate.apace > "$work/accumulate.o"
link_apace_mac "$work/accumulate"
printf '\000' | "$work/accumulate" > "$work/output"
printf ABCDEFGH > "$work/expected"
cmp "$work/expected" "$work/output"
for key in 1 2
do
    rc=0
    printf "\\00$key" | "$work/accumulate" > "$work/output" 2> "$work/error" || rc=$?
    if test "$key" = 1; then test "$rc" = 71; else test "$rc" = 70; fi
    test ! -s "$work/output"
    test ! -s "$work/error"
done
```

Run the [inspector tests](../../apps/inspect/tests/readme.md) for full-size streams. For broader parity, compile the [B fixtures](../readme.md#rebuild-from-source) with both `cross` and `mac2`, compare each pair of objects and run the linked native versions with the same inputs. Keep the seven compiler diagnostic comparisons unchanged apart from compiler paths.

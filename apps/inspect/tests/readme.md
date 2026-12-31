# Verifying apace-inspect

With [apace-author](../../author/readme.md#build) built, run `apps/inspect/tests/run.sh` from the repository root on Apple silicon or Linux x86-64. It builds the combined command, tests format selection, runs the Mach-O and APX checks and verifies the ELF cases below. It requires `xxd` and `truncate`.

The [Mach-O cases](macho/run.sh) use [synthetic data](macho/fixtures.awk) including a relocatable object, an executable with a high virtual address and a table at both count limits. Run `apps/inspect/tests/macho/run.sh PATH_TO_INSPECTOR --all-prefixes` to check each shorter input with an identifiable header. On the Mac, the [native comparison](macho/native.sh) checks each reported row against `otool` on real compiler outputs.

After the [file build](../readme.md#open-a-file-by-name), run `apps/inspect/tests/process.sh "$tmp/tools"` with the ordinary authoring tool still available. The [suite](process.sh) compares status, stdout and stderr across file and stream input. It also checks multi-block reports, closed descriptors, missing files, directories, symlinks, named pipes and the 16 MiB boundary.

The [JSON checks](json.sh) run as part of the file suite. They compare complete records from files and stdin, including full tables, escaped Mach-O names, a 64-bit ELF entry and rejected images. To test an installed copy directly, run the following from the repository root.

```sh
apps/inspect/tests/json.sh "$(command -v apace-inspect)"
```

## APX checks

The [APX suite](apx/run.sh) compares both summaries byte for byte, widens a slot, tests malformed tables and checks input and output limits. To check every proper prefix of each fixture too, use the standalone reader so even an empty input reaches it.

```sh
set -eu
tmp=$(mktemp -d)
apps/author/apace-author build apps/inspect/apx.apace "$tmp/apx"
apps/inspect/tests/apx/run.sh "$tmp/apx" --all-prefixes
```

## Check the ELF command

Run from the repository root on an Apple silicon Mac. For a [private build](../readme.md#build-on-apple-silicon), keep `tmp` and `app` from the build and start with `inspect="$tmp/apace-inspect"` in place of the setup below.

```sh
set -eu
umask 077
app=apps/inspect
tmp=$(mktemp -d /tmp/apace-inspect.XXXXXXXX)
inspect=$(command -v apace-inspect)
```

Check the Mac executable's architecture and signature.

```sh
file "$inspect"
test "$(lipo -archs "$inspect")" = arm64
codesign --verify --strict "$inspect"
```

On Linux, continue from the [Linux build](../readme.md#build-on-linux-x86-64) with `inspect="$tmp/apace-inspect"` instead of the setup above.

The reversal fixture and seed expander must both exit 0, match their expected summaries byte for byte and leave stderr empty.

```sh
xxd -r -p < docs/fixtures/reverse.hex > "$tmp/reverse"
"$inspect" < "$tmp/reverse" > "$tmp/out" 2> "$tmp/err"
cmp "$app/tests/reverse.txt" "$tmp/out"
test ! -s "$tmp/err"
"$inspect" < bootstrap/seed/0/expander.elf > "$tmp/out" 2> "$tmp/err"
cmp "$app/tests/expander.txt" "$tmp/out"
test ! -s "$tmp/err"
```

Remove the final byte of the first load segment. The inspector must reject the file without printing a partial summary.

```sh
head -c 1740 "$tmp/reverse" > "$tmp/short"
rc=0
"$inspect" < "$tmp/short" > "$tmp/out" 2> "$tmp/err" || rc=$?
test "$rc" -eq 1
test ! -s "$tmp/out"
printf 'Invalid or unsupported ELF64 input\n' | cmp - "$tmp/err"
```

Padding the fixture to exactly 16 MiB leaves its summary unchanged. One more byte triggers the stream adapter's input limit.

```sh
cp "$tmp/reverse" "$tmp/full"
truncate -s 16777216 "$tmp/full"
"$inspect" < "$tmp/full" > "$tmp/out" 2> "$tmp/err"
cmp "$app/tests/reverse.txt" "$tmp/out"
test ! -s "$tmp/err"
printf x >> "$tmp/full"
rc=0
"$inspect" < "$tmp/full" > "$tmp/out" 2> "$tmp/err" || rc=$?
test "$rc" -eq 64
test ! -s "$tmp/out"
test ! -s "$tmp/err"
```

## Run the Apace tests

[reverse.apace](reverse.apace) calls the inspector on all 1,741 shorter prefixes, malformed headers and segments, and values with nonzero high words. It also places 128 copies of the first load header at the end of a 16 MiB buffer, checks each output row and rejects the same table one byte short.

The compiler takes one ordered stream with one export. Keep the original inspector intact and combine its definitions with the test entry in the private directory.

```sh
{
    echo '(apace 0)'
    {
        sed '1d;s/(export run)/(export)/' "$app/inspect.apace"
        cat "$app/tests/reverse.apace"
    } | LC_ALL=C sort
} > "$tmp/test.apace"
```

For macOS, use the [native Apace compiler](../../../compiler/macos/readme.md) with `work` pointing to the directory containing `mac0`.

```sh
"$work/mac0" < "$tmp/test.apace" > "$tmp/test.o"
xcrun clang -arch arm64 -mmacosx-version-min=11.0 -Wl,-adhoc_codesign "$tmp/test.o" -o "$tmp/test"
codesign --verify --strict "$tmp/test"
```

For Linux, use B2 directly.

```sh
"$b/b2" < "$tmp/test.apace" > "$tmp/test"
chmod 700 "$tmp/test"
```

On either host, expect exit 0 with both streams empty.

```sh
"$tmp/test" < "$tmp/reverse" > "$tmp/out" 2> "$tmp/err"
test ! -s "$tmp/out"
test ! -s "$tmp/err"
```

# Verifying apace-inspect

Build [apace-author](../../author/readme.md#build) with [Compiler C](../../../compiler/c/readme.md) on Apple silicon or Linux x86-64. Run the [stream suite](run.draft) from the repository root.

```sh
.build/test-inspect
```

The suite builds the combined command and compares status, stdout and stderr for ELF, APX and Mach-O inputs. It writes [synthetic fixtures](fixtures.draft) and expected reports to a private directory. The inspector treats all images as data.

## File and JSON checks

After the [file build](../readme.md#open-a-file-by-name), run the [file suite](process.draft) with the ordinary authoring tool still available.

```sh
.build/test-inspect-process "$tmp/tools"
```

This compares file and stream input. It also checks multi-block reports, closed descriptors, missing files, directories, symlinks, named pipes and the 16 MiB boundary.

The JSON checks run as part of the file suite. They compare complete records from files and stdin, including full tables, escaped Mach-O names, a 64-bit ELF entry and rejected images. To test an installed copy directly, run the following from the repository root.

```sh
.build/test-inspect-process --json "$(command -v apace-inspect)"
```

## APX checks

The APX suite compares both summaries byte for byte, widens a slot, tests malformed tables and checks input and output limits. To check every proper prefix of each fixture too, use the standalone reader so even an empty input reaches it.

```sh
tmp=$(mktemp -d)
apps/author/apace-author build apps/inspect/apx.apace "$tmp/apx"
.build/test-inspect --apx "$tmp/apx" --all-prefixes
```

## Mach-O checks

The Mach-O cases use a relocatable object, an executable with a high virtual address and a table at both count limits. Run the following to check each shorter input with an identifiable header. On the Mac, the native comparison also checks each reported row against `otool` on real compiler outputs during the stream suite.

```sh
tmp=$(mktemp -d)
.build/build-inspect "$tmp/inspect"
.build/test-inspect --macho "$tmp/inspect" --all-prefixes
```

To compare a Mac object or executable directly, run `.build/test-inspect --native "$tmp/inspect" FILE...` on Apple silicon. The suite checks every reported section and the executable entry offset. The comparison streams long `otool -l` listings and expected reports.

## ELF checks

The reversal fixture and seed expander must both exit 0, match their expected summaries byte for byte and leave stderr empty. Removing the final byte of the first load segment must fail without a partial summary. Padding the fixture to exactly 16 MiB leaves its summary unchanged. One more byte triggers the stream adapter's input limit.

The stream suite builds [reverse.apace](reverse.apace) as a separate entry point with the ELF reader. It checks all 1,741 shorter prefixes, malformed headers and segments, and values with nonzero high words. It also places 128 copies of the first load header at the end of a 16 MiB buffer, checks each output row and rejects the same table one byte short.

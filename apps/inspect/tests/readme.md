# Verifying apace-inspect

Build [apace-author](../../author/readme.md#build) with [Compiler C](../../../compiler/c/readme.md) on Apple silicon or Linux x86-64. Run the [stream suite](run.py) from the repository root with Python 3.

```sh
apps/inspect/tests/run.py
```

The suite builds the combined command and compares status, stdout and stderr for ELF, APX and Mach-O inputs. It generates [synthetic fixtures](fixtures.py) in memory. The inspector treats all images as data.

## File and JSON checks

After the [file build](../readme.md#open-a-file-by-name), run the [file suite](process.py) with the ordinary authoring tool still available.

```sh
apps/inspect/tests/process.py "$tmp/tools"
```

This compares file and stream input. It also checks multi-block reports, closed descriptors, missing files, directories, symlinks, named pipes and the 16 MiB boundary.

The [JSON checks](json_report.py) run as part of the file suite. They compare complete records from files and stdin, including full tables, escaped Mach-O names, a 64-bit ELF entry and rejected images. To test an installed copy directly, run the following from the repository root.

```sh
apps/inspect/tests/json_report.py "$(command -v apace-inspect)"
```

## APX checks

The [APX suite](apx/run.py) compares both summaries byte for byte, widens a slot, tests malformed tables and checks input and output limits. To check every proper prefix of each fixture too, use the standalone reader so even an empty input reaches it.

```sh
tmp=$(mktemp -d)
apps/author/apace-author build apps/inspect/apx.apace "$tmp/apx"
apps/inspect/tests/apx/run.py "$tmp/apx" --all-prefixes
```

## Mach-O checks

The [Mach-O cases](macho/run.py) use a relocatable object, an executable with a high virtual address and a table at both count limits. Run the following to check each shorter input with an identifiable header. On the Mac, the [native comparison](macho/native.py) also checks each reported row against `otool` on real compiler outputs during the stream suite.

```sh
tmp=$(mktemp -d)
apps/inspect/build.py "$tmp/inspect"
apps/inspect/tests/macho/run.py "$tmp/inspect" --all-prefixes
```

## ELF checks

The reversal fixture and seed expander must both exit 0, match their expected summaries byte for byte and leave stderr empty. Removing the final byte of the first load segment must fail without a partial summary. Padding the fixture to exactly 16 MiB leaves its summary unchanged. One more byte triggers the stream adapter's input limit.

The stream suite builds [reverse.apace](reverse.apace) as a separate entry point with the ELF reader. It checks all 1,741 shorter prefixes, malformed headers and segments, and values with nonzero high words. It also places 128 copies of the first load header at the end of a 16 MiB buffer, checks each output row and rejects the same table one byte short.

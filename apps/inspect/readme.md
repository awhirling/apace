# apace-inspect

Read a binary from stdin or, with the [file build](#open-a-file-by-name), from a path. The inspector lists sections in Apple silicon Mach-O objects and executables, and loadable segments in Linux x86-64 ELF files. For [APX](../../docs/apx.md) images it shows the storage and interfaces the program asks a host to provide. It never runs the input.

## Build with apace-author

Build [apace-author](../author/readme.md#build) with Compiler C on Apple silicon or Linux x86-64. From the repository root, run the following with `xxd` on your path.

```sh
set -eu
tmp=$(mktemp -d)
.build/build-inspect "$tmp/apace-inspect"
xxd -r -p docs/fixtures/service/writer.apx.hex > "$tmp/writer"
"$tmp/apace-inspect" < "$tmp/writer"
```

```text
APX 1   x86-64   service/0   prefix/0
message 6 bytes   text 191 bytes
slot 0   write/0   up to 6 bytes per request
site 0   slot 0   up to 6 bytes   resume row 2

turn     @be1846a3ca87418fb34ed07cef5ed514   text[10,52)   workspace 32   stack 8
commit   @8a8c2c5849bd4b688d9cd2aa03a8c697   text[52,160)   workspace 20   stack 8
resume   @70a3d476cf704d909f3546336d13a7cb   text[160,191)   workspace 20   stack 8
```

### What changes if the writer asks for more?

```sh
printf '\010' | dd of="$tmp/writer" bs=1 seek=44 conv=notrunc 2>/dev/null
"$tmp/apace-inspect" < "$tmp/writer"
```

Only the slot limit rises to eight bytes. The message and the site's limit are still six bytes. A host that allows six bytes per request can now see the [wider declaration](../../docs/service-image-examples.md) before it decides whether to accept the image.

Try the [APX 0 reversal](../../docs/apx-examples.md) and the Linux seed as well.

```sh
xxd -r -p docs/fixtures/reverse.apx.hex | "$tmp/apace-inspect"
"$tmp/apace-inspect" < bootstrap/seed/0/expander.elf
```

```text
APX 0   x86-64   exchange/0
run @be55317a27744f08a522b08f10bb2f76   text+485
input up to 2 bytes   output up to 2 bytes
workspace 60 bytes   return stack 16 bytes
declared effects none
ELF64 x86-64 entry=0x00000000004169cb
LOAD r-x off=0x0000000000000000 addr=0x0000000000400000 file=0x0000000000016a60 mem=0x0000000000016a60
LOAD rw- off=0x0000000000000000 addr=0x0000000010000000 file=0x0000000000000000 mem=0x0000000005ccd390
```

### Inspect a Mac build

On Apple silicon, inspect the object before linking, then read the inspector's own executable.

```sh
"${APACE_AUTHOR_BUILD:-apps/author/.build}/compiler" < compiler/fixtures/words.apace > "$tmp/words.o"
"$tmp/apace-inspect" < "$tmp/words.o"
"$tmp/apace-inspect" < "$tmp/apace-inspect"
```

The current Mac compiler produces this object summary.

```text
Mach-O 64   arm64   object
__TEXT,__text   file+392   676 bytes   5 relocations
__DATA,__bss   zero-fill   84 bytes   0 relocations
```

The text starts at file offset 392. The 84 bytes of working memory are zero-filled and occupy no file bytes. A linked executable also reports the entry offset. The machine name describes the input. The same reader works on both hosts.

The [Mach-O reader](macho.apace) accepts thin, little-endian arm64 objects and executables with up to 1,024 load commands and 1,024 sections. Executables need an `LC_MAIN` entry in the executable mapping at file offset zero. Section sizes fit in 32 bits. Names must be nonempty printable ASCII without spaces or commas. The reader checks command boundaries and the ranges it reports, including file contents, zero-fill extents, relocation tables and optional symbol and string tables. It skips other commands by size. It does not interpret relocations, check signatures or validate instructions.

Before reading section fields, the validator checks that the file contains the full 72-byte segment header and 80-byte section record. The [boundary tests](../../verification/scalar/tests/sections.apace) cover exact fits, truncated records and offsets beyond the input buffer.

### Reading the output

APX sizes and offsets are decimal. Service entries give half-open byte ranges relative to the start of text. Slot and site indices start at zero. The first two entry rows are turn and commit. The inspector checks the header, frame layout or service tables, ranges and designated trap bytes before printing a summary. It does not verify instructions, grant permissions or decide whether an image is safe to run.

ELF numbers are hexadecimal. Each row gives read, write and execute permissions, file offset, virtual address, bytes in the file and bytes in memory. The second segment starts zero-filled.

For ELF, the inspector checks that the complete program header table fits in the input before printing any rows. It accepts up to 128 entries of 56 bytes each. A table may end exactly at the last input byte.

The stream adapter accepts up to 16 MiB. Success exits 0. Invalid, truncated or unsupported input exits 1 with a diagnostic on stderr and no summary. The [adapter](../../docs/bootstrap-target.md#exit-routines) exits 64 for oversized input and 65 on I/O failure.

## Open a file by name

For an executable that accepts a path, build with the [native process target](../../compiler/process/readme.md). Set `c` to your [native C2 executable](../../compiler/c/readme.md#build-and-use-c2). Run from the repository root.

```sh
set -eu
tmp=$(mktemp -d)
.build/build-process "$c" "$tmp/tools"
.build/build-inspect --process "$tmp/tools" "$tmp/apace-inspect"
"$tmp/apace-inspect" bootstrap/seed/0/expander.elf
"$tmp/apace-inspect" "$tmp/apace-inspect"
```

Omit the argument or pass `-` to read stdin. Use `./-` or `./--json` for a file named like an option. A path must name a regular file of at most 16 MiB. The command rejects a final symlink. Too many arguments or oversized input exit 64. File access and transfer errors exit 65. Discard partial output after a failed write.

The [process entry](process.apace) reads the complete input, closes any file it opened and shares the `inspect_report` reader with the stream build. Use `.build/build-inspect --process "$tmp/tools" --source` to print the assembled program for editing.

### Read the report as JSON

Pass `--json` to the file build or the installed `apace-inspect`. These commands use the build above.

```sh
"$tmp/apace-inspect" --json bootstrap/seed/0/expander.elf
xxd -r -p docs/fixtures/service/writer.apx.hex | "$tmp/apace-inspect" --json -
```

A successful read prints one JSON object followed by a newline. The `format` and `arch` fields identify the image. Sizes and offsets count bytes. The same input checks, diagnostics and exit codes apply in both modes. Read stdout only after a successful exit.

| Format | Fields |
|---|---|
| APX version 0 | `run` identifies the entry definition. `entry` is its offset within the text. `input` and `output` give the maximum lengths. |
| APX version 1 | `slots`, `sites` and `entries` keep their original order. A site's `slot` and `resume` index the slot and entry arrays from zero. Each entry includes `start` and excludes `end`. |
| Mach-O | `sections` lists each segment and section name separately. A null `offset` marks zero-fill. An executable includes `entry_offset`. |
| ELF | `segments` contains only loadable segments. The entry, offsets, addresses and sizes are hexadecimal strings with 16 digits after `0x`, preserving all 64 bits. |

## Individual readers

[inspect.apace](inspect.apace) is the standalone ELF reader used in compiler benchmarks. [apx.apace](apx.apace) handles APX 0 and APX 1. Each builds independently with `apace-author build`. The Mach-O reader shares the APX word and text helpers. For the combined program, `.build/build-inspect --source` prints one canonical stream with [entry.apace](entry.apace) as its only export. The entry selects APX by its three-byte prefix and Mach-O by its four-byte magic, then falls back to ELF.

Each APX template is a zero-terminated byte array. Bytes 1–5 insert decimal arguments, 6 prints the ID, 10 starts a new line and 11–15 pluralize the corresponding arguments. The [checks](tests/readme.md) exercise both formats, including all 1,024 slots and 1,024 sites.

The following direct compiler recipes build the ELF reader alone. Start with [Compiler C](../../compiler/c/readme.md#build-and-use-c2) and set `c` to the path of C2. Run from the repository root.

### Build on Apple silicon

The Apace compiler produces the object file. Apple's linker creates the signed executable.

```sh
set -eu
umask 077
tmp=$(mktemp -d /tmp/apace-inspect.XXXXXXXX)
app=apps/inspect
"$c" < "$app/inspect.apace" > "$tmp/apace-inspect.o"
xcrun clang -arch arm64 -mmacosx-version-min=11.0 -Wl,-adhoc_codesign "$tmp/apace-inspect.o" -o "$tmp/apace-inspect"
codesign --verify --strict "$tmp/apace-inspect"
"$tmp/apace-inspect" < bootstrap/seed/0/expander.elf
```

The [verification steps](tests/readme.md) cover both the installed command and a private build.

### Build on Linux x86-64

C2 emits an executable image directly.

```sh
set -eu
umask 077
tmp=$(mktemp -d /tmp/apace-inspect.XXXXXXXX)
app=apps/inspect
"$c" < "$app/inspect.apace" > "$tmp/apace-inspect"
chmod 700 "$tmp/apace-inspect"
"$c" < compiler/fixtures/words.apace > "$tmp/words"
"$tmp/apace-inspect" < "$tmp/words"
```

The [same checks](tests/readme.md) work with this Linux build.

## ELF limits

- Accepts little-endian ELF64 version 1, System V or Linux ABI, x86-64, fixed executables (`ET_EXEC`). PIE, shared libraries, extended numbering and alignments above 32 bits are unsupported.
- Reads up to 16 MiB through EOF. Requires 1–128 program headers and at least one `PT_LOAD`. Output fits in 16 KiB.
- Checks the ELF and program header sizes, table bounds, and file ranges for every non-null segment. Even an empty range must start at or before EOF. For loads, checks file size against memory size, address overflow, and alignment and offset congruence.
- Checks the section table extent and string table index if present. Individual sections, entry mapping, segment overlap, loader behavior and code safety are outside scope. Success does not establish that a file can run safely.

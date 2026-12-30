# apace-inspect

Read a Linux x86-64 ELF executable from stdin and list its loadable segments in program header order. The inspector never loads or executes the input.

## On an Apple silicon Mac

Run the installed command from the repository root. If `~/.local/bin` is outside your path, use `~/.local/bin/apace-inspect` directly.

```sh
apace-inspect < bootstrap/seed/0/expander.elf
```

```text
ELF64 x86-64 entry=0x00000000004169cb
LOAD r-x off=0x0000000000000000 addr=0x0000000000400000 file=0x0000000000016a60 mem=0x0000000000016a60
LOAD rw- off=0x0000000000000000 addr=0x0000000010000000 file=0x0000000000000000 mem=0x0000000005ccd390
```

The first line describes the **input file**. The inspector runs on arm64 and reads x86-64 ELF files. macOS Mach-O files are unsupported.

All numbers are hexadecimal. Each row gives read, write and execute permissions, file offset, virtual address, bytes in the file and bytes in memory. The second segment starts zero-filled.

## Build with apace-author

With [apace-author](../author/readme.md#build) built on either host, run the following from the repository root.

```sh
set -eu
tmp=$(mktemp -d)
apps/author/apace-author build apps/inspect/inspect.apace "$tmp/apace-inspect"
"$tmp/apace-inspect" < bootstrap/seed/0/expander.elf
```

## Build on Apple silicon

Follow the [native compiler build](../../compiler/macos/readme.md). From the repository root, keep `work` pointing to the directory containing `mac0`. The Apace compiler produces the object file. Apple's linker creates the signed executable.

```sh
set -eu
umask 077
tmp=$(mktemp -d /tmp/apace-inspect.XXXXXXXX)
app=apps/inspect
"$work/mac0" < "$app/inspect.apace" > "$tmp/apace-inspect.o"
xcrun clang -arch arm64 -mmacosx-version-min=11.0 -Wl,-adhoc_codesign "$tmp/apace-inspect.o" -o "$tmp/apace-inspect"
codesign --verify --strict "$tmp/apace-inspect"
"$tmp/apace-inspect" < bootstrap/seed/0/expander.elf
```

The [verification steps](tests/readme.md) cover both the installed command and a private build.

## Build on Linux x86-64

Follow the [compiler B rebuild](../../compiler/readme.md#rebuild-from-source). From the repository root, with `b` still pointing to the private compiler directory, run the following in the same shell.

```sh
set -eu
umask 077
tmp=$(mktemp -d /tmp/apace-inspect.XXXXXXXX)
app=apps/inspect
"$b/b2" < "$app/inspect.apace" > "$tmp/apace-inspect"
chmod 700 "$tmp/apace-inspect"
"$b/b2" < compiler/fixtures/words.apace > "$tmp/words"
"$tmp/apace-inspect" < "$tmp/words"
```

The [same checks](tests/readme.md) work with this Linux build.

## Scope

- Accepts little-endian ELF64 version 1, System V or Linux ABI, x86-64, fixed executables (`ET_EXEC`). PIE, shared libraries, extended numbering and alignments above 32 bits are unsupported.
- Reads up to 16 MiB through EOF. Requires 1–128 program headers and at least one `PT_LOAD`. Output fits in 16 KiB.
- Checks the ELF and program header sizes, table bounds, and file ranges for every non-null segment. Even an empty range must start at or before EOF. For loads, checks file size against memory size, address overflow, and alignment and offset congruence.
- Checks the section table extent and string table index if present. Individual sections, entry mapping, segment overlap, loader behavior and code safety are outside scope. Success does not establish that a file can run safely.
- Success exits 0. Invalid, truncated or unsupported input exits 1 with a diagnostic on stderr and no summary. The [stream adapter](../../docs/bootstrap-target.md#exit-routines) exits 64 for oversized input and 65 on I/O failure.

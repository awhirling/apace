# Build a local package

[Build the author](../author/readme.md#build) and run the following from the repository root. The [example](example/main.apace) reads exactly four bytes and returns the first zero's index as a little-endian word. If no byte is zero it returns four.

```sh
set -eu
a=apps/author/apace-author
out=$(mktemp -d)
"$a" package apps/package/example +std_binary +std_bounds +std_sequence > "$out/reader.apace"
"$a" prove "$out/reader.apace" locate_zero
"$a" build "$out/reader.apace" "$out/reader"
printf 'xy\000z' | "$out/reader" | od -An -tu1
```

Expect `2 0 0 0`. The [portable toolkit](../../readme.md#use-apace-in-another-project) includes the same three source packages. You can also pass their directories explicitly.

## Choose dependencies

Use `apace-author package ROOT [DEPENDENCY ...]` to assemble one program for Compiler C. Supply the root first and one local directory for each dependency, including indirect ones, in any order. The tool reads only the supplied packages and runs no project scripts. It does not download dependencies or choose among versions.

Each directory has an [apace.pkg](example/apace.pkg) and one or more unquoted `*.apace` sources. Start each source with `(apace 0)` and use full IDs. Each member belongs to exactly one module. Private members stay in that module. Use `share` for access from other modules in the same package, `expose` for public records and `(export name)` for public functions. The root must export a concrete `run`. Only this entry retains its export in the assembled stream.

List every direct dependency in `requires`. A `need` gives its package ID, inclusive lower version, exclusive upper version and the exact IDs imported from that package. Each dependency declares its version in [apace.version](../../stdlib/std_binary/apace.version). A reference through a type, an expression or a `use` binding needs a direct import. Cycles, duplicate selections, private or unused imports, missing members and unneeded directories are errors.

Generate a proposed lock separately. Review it before saving it as the root's `apace.lock`.

```sh
"$a" package --lock apps/package/example +std_binary +std_bounds +std_sequence > "$out/proposed.lock"
diff -u apps/package/example/apace.lock "$out/proposed.lock"
```

The lock records the root ID, its direct ranges and every selected dependency's ID, version and source digest. The digest covers the manifest in written order and definitions sorted by ID, with spacing normalized. File names, source layout and dependency argument order do not affect the result. A dependency edit requires a reviewed lock update even when the version stays the same. Root implementation edits can reuse the lock. Keep the root source with the lock to reproduce a build.

## Generic definitions

The [search function](../../stdlib/std_sequence/sequence.apace) declares `(params t)` first in its contract. It accepts an array of four `(param t)` elements and a key of the same type. The client binds its byte version with

```lisp
(use locate (of @80abff2db1d84549a91fc0a3d78dbc76 u8))
```

A function contract or record shape may declare one or two parameters. Each ranges over `u8` and `u32`. Pass a type or forward a declared parameter in each argument position. Every combination is emitted once and type-checked by compiler C, including unused combinations. Contract verification is a separate step. Use `list` to select a concrete ID when several instances have the same label.

Concrete IDs use the first 32 hexadecimal digits of SHA-256 over the definition ID including `@`, an underscore and each type name in order, and one final LF. For two parameters the input looks like `@…_u8_u32` followed by LF. Collisions with another instance or source ID stop assembly. Body edits retain instance IDs so `impact` can compare two assembled programs.

The [package command](driver.draft) reads the manifests, versions and source files together using the [shared reader](../author/forms.draft). Allow up to 4 MiB in total, including one extra newline per file. The reader accepts 524,288 nodes. The assembled program can have up to 1,024 concrete definitions and must fit [Compiler C's limits](../../compiler/c/readme.md). The wider [package](../../docs/packages.md) and [generics](../../docs/generics.md) designs remain drafts.

## Bundled packages

| Package | Operations |
|---|---|
| [`+std_bounds`](../../stdlib/std_bounds/bounds.apace) | `range_fits` accepts a file length, offset and count. An empty range at the end fits. |
| [`+std_binary`](../../stdlib/std_binary/binary.apace) | `read_u16_le` reads two bytes from the used part of a four-byte array. `read_u32_le` reads a full word at offset zero and returns `none` for other offsets. `encode_u32_le` writes four bytes. |
| [`+std_sequence`](../../stdlib/std_sequence/sequence.apace) | `find_first` returns the first matching index in four elements or `none`. |

### Read a little-endian ELF field

The [ELF example](elf/main.apace) takes bytes 16 through 19 of a little-endian ELF header. It skips the two-byte file type and returns the machine number as a four-byte word. The caller supplies the header window and identifies the format.

```sh
set -eu
a=apps/author/apace-author
out=$(mktemp -d)
"$a" package apps/package/elf +std_binary +std_bounds > "$out/elf.apace"
"$a" prove "$out/elf.apace" read_u16_le
"$a" prove "$out/elf.apace" read_machine
"$a" build "$out/elf.apace" "$out/machine"
dd if=bootstrap/seed/0/expander.elf bs=1 skip=16 count=4 2>/dev/null | "$out/machine" | od -An -tu1
```

Expect `62 0 0 0` for the x86-64 seed. With only three input bytes the program exits with status 1 and writes nothing.

In `std_binary` 1.1.0, `read_u16_le(src, used, pos)` returns `some` of the unsigned value in a `u32` when both bytes fit in the first `used` bytes of `src`. It returns `none` if `used` exceeds four or the field is incomplete. For example, with three bytes available, a read at offset one can succeed and a read at offset two always fails.

Run [the package tests](tests/run.draft) with `.build/test-package` after building the tools. They check both client contracts, execute both search specializations and the ELF reader, and compare an edit across four generic record instances.

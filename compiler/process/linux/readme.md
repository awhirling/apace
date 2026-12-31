# Linux x86-64 process objects

This opt-in target extends [Compiler C](../../c/readme.md) with one process import. It emits a relocatable ELF object directly from Apace. The ordinary compiler, development seed and stream ABI stay unchanged.

## Build and test

Start at the repository root with a verified [Linux B2](../../readme.md#rebuild-from-source) in `$b/b2`. When given B2, the build first reproduces the [same capacity increase](../../c/bridge.sh) as the stream bootstrap. You can also supply a verified C2 executable directly. The tests use GNU `readelf` and a native `cc` with glibc for assembly and linking.

```sh
set -eu
umask 077
out=$(mktemp -d /tmp/apace-process.XXXXXXXX)
compiler/process/linux/build.sh "$b/b2" "$out/compiler"
compiler/process/linux/tests/run.sh "$out/compiler"
```

To inspect the [two-call fixture](tests/calls.apace), assemble one canonical stream with the [import](../import.apace) first, then link the result with the [platform entry](../linux.S).

```sh
printf '(apace 0)\n' > "$out/source"
cat compiler/process/import.apace compiler/process/linux/tests/calls.apace >> "$out/source"
"$out/compiler" < "$out/source" > "$out/body.o"
readelf -SWrs "$out/body.o"
cc -no-pie compiler/process/linux.S "$out/body.o" -o "$out/example"
status=0
"$out/example" a b c d <&- || status=$?
test "$status" -eq 217
```

The example checks the argument count twice, directly and through a helper, then returns 217. Closing stdin exercises startup without a stream read. Run only trusted programs. The process has the authority of its host.

The [shared layout](../readme.md) allows up to 512 MiB along any chain of `use` bindings. The limit for an individual value is 256 MiB. The compiler reserves only the space required by the program. The [boundary test](tests/run.sh) places the entry and helper at the top of a 512 MiB frame area and checks both limits independently.

## Object layout

[Assembly of the compiler source](assemble.sed) adds a check for the entire 216-byte header and import, including both line endings. It also requires zero input and output capacities on `run`. Changing the imported ID, label or dummy body makes compilation fail. The build checks both the assembled source and the native compiler against pinned digests.

The [Apace object writer](object.apace) keeps C's private calls and fault branches at their original relative positions. Positions below are byte offsets in the object. Let `A` be the old stream adapter's start and `H` the next multiple of eight at or after `A + 43`.

| Range | Contents |
|---|---|
| 0–231 | ELF64 header, two relocations, four symbols and their names |
| 232–320 | Stream exit and fault routines |
| 321–379 | System V bridge in the first private function's 59-byte slot |
| 380 to `A` (exclusive) | Remaining functions, including `run` |
| `A` through `A + 42` | Public `body` entry, followed by alignment padding |
| `H` onward | Eight section headers and 65 bytes of section names |

The platform's `main` saves the arguments and enters `body`. This entry saves the frame register, initializes the input count to zero, calls `run`, rejects a nonzero output count with exit 66 and returns the full byte status. It never opens or reads a stream.

The bridge loads five unsigned words from frame bytes 0–19 and the borrowed array address from bytes 20–23. It aligns the stack at either call depth, calls `host`, restores the private stack and stores the returned word at byte 24. A `R_X86_64_PLT32` relocation resolves the call. A `R_X86_64_32` relocation sets the frame register to the start of the zero-filled `.bss` section. Use the ordinary non-PIE link layout so the entire frame area fits below 4 GiB. Each function has a fixed frame. Functions that cannot be active together can overlap. A process cannot reenter the program.

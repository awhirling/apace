# Process objects for Apple silicon

Set `c` to a trusted [C2](../../c/readme.md) executable. From the repository root, build the process compiler and try the [bridge fixture](tests/bridge.apace).

```sh
set -eu
umask 077
out=$(mktemp -d /tmp/apace-process.XXXXXXXX)
compiler/process/build.py "$c" "$out/tools"
LC_ALL=C sort compiler/process/import.apace compiler/process/macos/tests/bridge.apace > "$out/test.apace"
"$out/tools/lib/compiler" < "$out/test.apace" > "$out/test.o"
xcrun clang -arch arm64 -mmacosx-version-min=11.0 -Wl,-adhoc_codesign \
    "$out/test.o" compiler/process/darwin.S compiler/process/host.c -o "$out/test"
codesign --verify --strict "$out/test"
status=0
"$out/test" one two <&- || status=$?
test "$status" = 3
```

The fixture writes `OK` and returns the argument count including the program name. Run `compiler/process/macos/tests/run.py "$out/tools/lib/compiler" "$c"` to check reproducibility, symbols, the adapter and rejection of ordinary programs that violate this ABI.

The [shared layout](../readme.md) allows up to 512 MiB along any chain of `use` bindings. The limit for a single value remains 256 MiB. The [boundary test](tests/run.py) places the live buffer above 320 MiB, links and runs at the exact limit, and checks both limits independently.

## What changes

The [build](../build.py) starts with the pinned Apple silicon source for Compiler C. It [connects](../assemble.py) four [Apace helpers](process.apace) and the [shared layout pass](../frames.apace), checks the assembled source and the resulting compiler object, then links a new executable. The standard build stays independent.

The shared layout replaces the ordinary compiler’s size-based frame order. It preserves tagged register slots. A sibling call may overwrite a helper’s frame as soon as it returns, so the process compiler copies large results into the caller’s frame and emits zero fills in helpers. Only `run` can rely on fresh zeroed storage at entry.

- `process_entry` requires zero input and output capacity on `run`. The source must start with the canonical header followed by the exact [system import](../import.apace). The build inserts these 216 bytes into the prefix comparison.
- `process_adapter` replaces the stdin loop in template words 6–24. It sets the input length to zero and branches over the seven instructions of the host bridge. The compactor removes unused words. Slots 42–43 preserve the application's full byte status.
- `process_word` replaces just the first instruction of row zero with a branch from the end of the compacted adapter to template word 11. This is the reserved import. The bridge saves the frame and return address, leaves the five scalar arguments in `w0`–`w4`, and adds the zero-extended offset in `w5` to `x19` for the borrowed 8 KiB buffer. It calls `_host` at template word 14 and transfers the result from `w0` to `w9` before returning.
- `process_tail` substitutes the equal-length names `_body` and `_host` for `_main` and `_read`. The [Darwin link template](../darwin.S) supplies the new entry and host call. Relocation counts and symbol indices stay the same.

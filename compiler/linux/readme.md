# Linux x86-64 development compiler

The [source overlay](assemble.sed) applies to [compiler B](../b.apace). It keeps the original definition IDs and adds the Apple silicon guard to `child_role`. For owner 14, the helper checks that the index is below the child count before adding one. A maximum index now returns role 15 without overflowing. Actual child positions keep their existing answers.

The [B2 rebuild](../readme.md#rebuild-from-source) stays independent. Existing builds still use B2 unless you pass the development compiler explicitly.

## Build and use D2

Read the [development seed trust assumptions](../../bootstrap/seed/0/readme.md). Run from a trusted checkout in an isolated Linux x86-64 environment with a private executable temporary directory. If you already have a verified B2, pass its path to `native` directly.

```sh
set -eu
base=$(compiler/build.sh)
dev=$(compiler/linux/build.sh native "$base/compiler/b2")
"$dev/d2" < compiler/fixtures/words.apace > "$dev/example"
```

[build.sh](build.sh) checks the [inputs](sha256sums), assembled source, B2 and first development executable D0 against their saved digests. It requires two more generations D1 and D2 to match D0 byte for byte. It compares images for 15 programs built by B2 and D2, including B itself, and runs the shared [runtime](../tests/fixtures.sh) and [diagnostic](../tests/diagnostics.sh) checks. Only then does it print the private build directory.

## Test the helper

```sh
compiler/linux/tests/run.sh "$base/compiler/b2"
```

The [test](tests/run.sh) makes a fresh build and uses a temporary copy of [apace-author](../../apps/author/readme.md) to replace the entry point in each source. The two probes call the actual helper with the first, middle and last valid positions and then `(14, 0, 4294967295, 0)`. The frozen probe must exit 70 with empty streams. The development probe must return the four role bytes 92, 15, 82 and 15. The [scalar checker](../../verification/scalar/readme.md) also reproduces the original fault and compares the development helper with [Apple silicon](../macos/frontend.apace) over all 2⁸⁰ inputs.

## Review a source change

On Linux x86-64 or Apple silicon, inspect the checked source with a local authoring tool.

```sh
work=$(mktemp -d)
compiler/linux/build.sh assemble > "$work/linux.apace"
apps/author/apace-author focus "$work/linux.apace" child_role
```

Use `assemble --draft` to inspect an edited overlay before updating the development digests. Only this source-only mode skips the checks. Keep the frozen compiler, seed and B2 digests unchanged.

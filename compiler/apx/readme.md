# Compile an APX 0 image

This experimental target produces an [APX 0](../../docs/apx.md) file for the x86-64 `exchange/0` interface. The compiler runs on Apple silicon or Linux x86-64. The output is data for a host. These commands never run the image.

## Reproduce the reversal

Build [apace-author](../../apps/author/readme.md#build) with [Compiler C](../c/readme.md) first. Run these commands from the repository root. Only the last command needs `xxd`.

```sh
set -eu
tmp=$(mktemp -d)
bin=$tmp/tools
.build/build-apx "$bin"
.build/build-inspect "$bin/apace-inspect"
"$bin/apace-apx" docs/fixtures/reverse.apace "$tmp/reverse.apx"
"$bin/apace-inspect" < "$tmp/reverse.apx"
"$bin/apace-apx" --check docs/fixtures/reverse.apace "$tmp/reverse.apx"
xxd -r -p docs/fixtures/reverse.apx.hex | cmp - "$tmp/reverse.apx"
```

The [published image](../../docs/apx-examples.md) and this build should match in all 1,345 bytes. The output file must be new. A failed build leaves no partial image at that path. For `--check`, pass a regular file. The reader rejects a final symlink.

`apace-apx` takes a complete program with IDs. It accepts both readable and canonical source. Use the [revision 0 profile](../../docs/bootstrap-profile.md), including the rule that callees precede callers in ID order. Revision 0 rejects records, options and forward calls, even when Compiler C accepts them. Planner diagnostics count bytes in the canonical stream, which you can print with `apps/author/apace-author canon FILE`.

## Catch a change the inspector accepts

Change the declared input capacity from two bytes to three. The extra byte fits in the existing padding, so the file layout still passes inspection.

```sh
cp "$tmp/reverse.apx" "$tmp/edited.apx"
printf '\003' | dd of="$tmp/edited.apx" bs=1 seek=36 conv=notrunc 2>/dev/null
"$bin/apace-inspect" < "$tmp/edited.apx"
if "$bin/apace-apx" --check docs/fixtures/reverse.apace "$tmp/edited.apx"; then
    echo 'Unexpected match' >&2
    exit 1
fi
```

The comparison reports `Image differs at byte 36 (input).` Offsets start at zero. A length mismatch reports the expected file size.

The [native driver](driver.draft) checks the image with the original [Linux expander](../../bootstrap/expander.apace) in place of the APX emitter. It walks the plan in parallel with the ELF bytes, verifies each fault displacement before redirecting it, checks the adapter call target and reconstructs the header. It compares the resulting bytes with the candidate. Both builds use the same source reader, planner and instruction templates. This check can catch a change in the APX layout or a stale image. It cannot rule out a shared compiler error or prove which source produced an image.

## Where the declarations come from

1. The driver canonicalizes the source once. The unchanged [planner](../../bootstrap/planner.apace) checks it and emits the [rows](../../docs/bootstrap-plan.md) for every function. The driver passes the 16 raw bytes of the exported function's ID and that plan to the expander.
2. The [APX expander](build.draft) retains the bootstrap decoder, operand checks, function boundaries and instruction templates. It lays out the first row at file byte 74. This leaves 64 bytes for the header and ten for the five traps. The original row budget still applies, so the maximum file size is 16,776,820 bytes.
3. [`stack_bytes`](image.apace) computes the stack bound in plan order. A leaf uses eight bytes for its own return. Every call adds eight to the recorded cost of the callee, and the maximum wins. A function's cost is recorded only at its return row. Uncalled functions still occupy storage and text. They cannot increase the entry's stack requirement. Both branches of a conditional count, even when only one executes.
4. `image_prefix` writes the frame sizes and capacities from the plan, the text-relative offset of its entry row, the stack bound and the ID. The row emitter directs faults 67 through 71 to text offsets 0, 2, 4, 6 and 8. It returns the image only after checking all rows and both final cursors.

For the comparison, `apx_replay` reads the numbered rows in order. Scratch tables 0, 1 and 2 hold the plan, Linux image and candidate bytes. Table 3 stores the stack cost of each finished function at its first row. `apx_compare_row` treats text offset 10 as file offset 321 in the Linux image and 74 in the candidate. It checks the original displacement of each fault branch and compares the replacement bytes directly. `apx_header` checks the declarations and trap bytes before reporting the earliest difference.

To inspect the complete expander, redirect `.build/build-apx --source` to a temporary file and use `apace-author focus` on `expand`, `resolve`, `stack_bytes` or `image_prefix`. A normal build checks the assembled source against its recorded digest and installs the tools together in a new directory. Neither the Linux seed nor the ELF compiler changes.

## Tests and limits

```sh
.build/test-apx "$bin"
```

The [tests](tests/run.draft) compare six complete images. The additional expected bytes were derived independently from the original ELF output by retaining the function bodies, redirecting the fault branches and replacing the process interface. They cover checked operations, loops, staged writes, competing call depths, an entry before the last definition and a chain of 1,024 definitions.

For the larger [layout tests](tests/limits.draft), run `.build/test-apx-limits "$bin"`. The expander must accept a 16,776,820-byte image and a separate plan with 3,355,348 rows. One additional byte or row must fail with no image. These synthetic plans exercise the layout limits only.

A match establishes reproduction for these fixtures. The inspector checks file structure. Neither result establishes that arbitrary machine code obeys its declaration or can safely run. APX 1 service images still use separate fixtures.

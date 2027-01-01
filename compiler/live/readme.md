# Native images for live programs

[`apace-author run`](../../apps/author/live/readme.md) uses a private Compiler C target on Apple silicon and Linux x86-64. It calls the program directly for each phase. The host owns the session, the code mappings and the stream. Each call sees a fresh workspace.

Use trusted local sources and tools. The loader checks sizes, offsets and the calling convention. It cannot establish that arbitrary machine code follows that convention. A compiler defect or a damaged instruction can still terminate the host. The file is an intermediate build product. [APX](../../docs/apx.md) has its own format and calling conventions.

## Build and test

Build [the tools](../../readme.md#build-the-tools) from the repository root. After editing this target, rebuild the author and run its tests.

```sh
.build/setup build-tools
.build/build-author "$PWD/.build/c2"
.build/test .build/c2 author tools
```

[The application builder](../../apps/build.draft) assembles Compiler C for the host, applies the [macOS](macos.txt) or [Linux](linux.txt) profile with the existing [profile assembler](../process/assemble.apace), and includes the [image writer](image.apace). The assembler expects the process import before the profile in its input. The resulting compiler accepts ordinary, canonical stream programs. Its private output is only useful to a matching host.

To inspect an example without entering the code, use the installed workers.

```sh
work=$(mktemp -d)
cp apps/author/live/counter.apace "$work/source.apace"
"${APACE_AUTHOR_BUILD:-apps/author/.build}/apace-live-build" "$work"
od -An -tu4 -N64 "$work/image"
```

[The live tests](../../apps/author/tests/live.draft) check the image, state and line boundaries, a failed private call, a deadline, subsequent replacements and a state conversion. [The writer tests](../../apps/author/tests/effects.draft) hold a write open during preparation and transfer a parked writer before the stream becomes ready.

## Image layout

The first 64 bytes are little-endian unsigned words. All byte offsets are relative to the start of the image or workspace as indicated.

| Byte | Field |
|---|---|
| 0 | Magic `APL1` |
| 4 | Host machine, 1 for Linux x86-64 or 2 for Apple silicon |
| 8 | Exact file length, up to 16 MiB |
| 12 | Workspace size in bytes, up to 448 MiB |
| 16 | Byte offset of the entry frame within the workspace |
| 20, 24 | Input and output capacities, 6,145 and 6,144 |
| 28 | Byte offset of the private `run` entry within the image |
| 32–59 | Seven 16 KiB workspace page numbers for the Apple silicon register allocator, zero on Linux |
| 60 | Reserved, zero |

The [loader](native.c) copies the complete regular file into private writable memory, checks the header and changes the mapping to read and execute before publishing it. A subsequent edit or unlink cannot change those bytes. A call uses a separate zero-filled, non-executable mapping. The frame contains 6,148 bytes of padded input, input length, status, 6,144 bytes of output and output length. Each scalar occupies four bytes. Only a normal return with status zero and a bounded count can publish bytes. The host checks the exact lengths allowed by the [current phase](../../apps/author/live/readme.md#host-and-image-protocol).

## Entering and leaving generated code

Only `apace-live` links [the entry bridge](entry.S). It adds private request 51 to the process adapter. Action 0 loads a file descriptor into an empty slot, 1 calls that slot with a bounded byte prefix, and 2 releases the slot. The two slot numbers stay inside the host. The live program has no process import.

- **Apple silicon.** Keep the 392-byte header area and the final 72 bytes of the original adapter, moving the first function from logical offset 812 to 464. Private calls and fault branches retain their relative positions. The bridge loads the workspace into `x19` and the page bases into `x20` through `x26`. The common fault destination at 456 branches to `x28`. The bridge restores the saved stack from `x27`.
- **Linux x86-64.** Keep the original function offsets starting at 321 and end the image before the stream adapter. Fault entries still select a code in `edi` and jump to 232, which now transfers to `r14`. The bridge restores the stack from `r15`. The workspace must fit entirely below 4 GiB because the backend forms some addresses with 32-bit operations. The loader checks the actual mapping before entry.

The bridge saves the host's callee-saved registers. Generated calls use the host stack with Compiler C's acyclic call bound. A designated fault unwinds directly to the bridge. The single-threaded host reserves `SIGALRM` for a five-second deadline around generated instructions. A timeout abandons that call and discards its workspace.

## Image lifetime

The [host](../../apps/author/live/host.draft) stages into the inactive slot. A newer save can discard that candidate. A failed trial releases it and leaves the active image alone. A successful handover releases the previous image once its last phase has returned. The [writer](../../apps/author/live/effects.draft) pins the issuing slot through settlement, resume and commit. No native stack frame survives a wait. A separate, long-lived [provider](../../apps/author/live/write.draft) owns the blocking write for the duration of each request.

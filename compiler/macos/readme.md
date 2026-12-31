# Apace B for Apple silicon

Use the resulting `mac2` to [build compiler C](../c/readme.md) for ongoing compiler work.

The [front end](frontend.apace), [little-endian word operations](words.apace), [memory passes](memory.apace), [layout passes](layout.apace), [optimizer](optimize.apace), [arm64 backend](arm64.apace) and [Mach-O writer](macho.apace) are Apace definitions for compiler B. The compiler reads one canonical Apace stream on stdin and emits a relocatable object on stdout. See the [target notes](../../docs/macos.md) for the calling convention and object layout.

For the first build, use [a local Linux container](#first-build-with-docker) or [a separate Linux host](#rebuild-from-linux-b2). If you already have a trusted [native compiler](#rebuild-on-the-mac), you can rebuild entirely on Apple silicon. Run the commands from the repository root. The Mac steps use Apple's command line tools.

## First build with Docker

Read the [development seed trust assumptions](../../bootstrap/seed/0/readme.md) first. Use a trusted checkout and a trusted local Linux x86-64 image with a POSIX shell and the usual Debian command line tools, including `sha256sum`, `awk`, `sed` and `cmp`. The example uses an existing Debian-based image. No Python code is required.

```sh
set -eu
work=$(compiler/macos/bootstrap.sh python:3.13-slim)
apps/author/build.sh "$work/mac2"
apps/author/apace-author scalar "$work/mac.apace" log_base
```

[bootstrap.sh](bootstrap.sh) uses the local Docker engine with Linux amd64 support. It never pulls the image. It copies the required inputs into a private read-only mount, disables container networking and rebuilds the seed, B2 and the cross compiler. A separate temporary mount carries the assembled source and object files back to the Mac. The script then runs the same native rebuild and target checks described below. If you have a different local image, pass its name instead.

## Rebuild from Linux B2

Read the [development seed trust assumptions](../../bootstrap/seed/0/readme.md) first. Use a trusted checkout and an isolated Linux x86-64 environment with no network, secrets or writable source tree. Keep a private executable temporary directory available on each host. Stop on the first failure.

On Linux, run the [B2 rebuild](../readme.md#rebuild-from-source) and build the cross compiler. If you already have the verified B2 directory in `b`, start at the `cross` assignment.

```sh
set -eu
linux_work=$(compiler/build.sh)
b="$linux_work/compiler"
cross=$(compiler/macos/build.sh cross "$b/b2")
printf '%s\n' "$cross"
```

[build.sh](build.sh) checks the inputs, assembled source, B2 and cross compiler against their saved digests. It runs the [compiler diagnostic checks](../tests/diagnostics.sh) and emits the first Mac compiler object and 16 reference objects. Transfer the **entire printed directory** to a private location on the Mac. It contains `mac.apace`, `mac0.o` and the `*.cross.o` files. The Linux executables stay on Linux.

On the Mac, use the same source revision. Set `cross` to the transferred directory and run the following.

```sh
set -eu
work=$(compiler/macos/build.sh bootstrap "$cross")
compiler/macos/tests/run.sh "$work/mac2"
printf '%s\n' "$work/mac0"
```

The Mac assembles the source again and compares it with the transferred copy. It checks the digest of `mac0.o` before linking. Two self-builds must reproduce that object byte for byte. The final compiler must reproduce all the cross-compiled fixture objects, including the inspector, both bootstrap tools and Linux B. Only locally generated fixture objects are linked for the tests.

## Rebuild on the Mac

Set `prior` to the path of a trusted native Apace B compiler. For example, after the bootstrap above, use `prior="$work/mac0"`.

```sh
set -eu
work=$(compiler/macos/build.sh native "$prior")
compiler/macos/tests/run.sh "$work/mac2"
printf '%s\n' "$work/mac0"
```

An older compiler can generate different instructions. This route trusts it to build a temporary compiler and runs that compiler to generate `mac0.o`. The same digest and self-build checks apply from there. The first and last local builds must produce identical fixture objects. Use the Linux route to compare outputs across hosts.

Both routes leave the assembled source, fixture objects and three signed compilers in a fresh private directory under `TMPDIR` (default `/tmp`). The build prints the directory on success and removes its own partial output on failure. The tests use a separate temporary directory.

The three compiler objects match in all 168,508 bytes. This is a development fixed point under the [seed trust assumptions](../../bootstrap/seed/0/readme.md). The checks compare objects before host linking. The local run used Apple silicon, macOS 27.2.1, SDK 27.0 and linker 27037.1. The deployment target is 11.0. Older OS releases have not been tested.

## Compile a program on the Mac

Keep `work` from either rebuild above. The compiler and application are written in Apace. Apple's driver links the object with libSystem and signs the executable locally. No Linux environment is needed after the first build.

```sh
set -eu
umask 077
out=$(mktemp -d /tmp/apace-run.XXXXXXXX)
"$work/mac0" < apps/inspect/inspect.apace > "$out/apace-inspect.o"
xcrun clang -arch arm64 -mmacosx-version-min=11.0 -Wl,-adhoc_codesign "$out/apace-inspect.o" -o "$out/apace-inspect"
codesign --verify --strict "$out/apace-inspect"
"$out/apace-inspect" < bootstrap/seed/0/expander.elf
```

The [inspector](../../apps/inspect/readme.md) runs on macOS and reads Linux x86-64 ELF files. Keep outputs in private directories, discard files on failure and only execute trusted programs.

## Assemble the source

To inspect the compiler with [apace-author](../../apps/author/readme.md), use `"$work/mac.apace"` from either build or assemble the source on its own.

```sh
set -eu
out=$(mktemp -d /tmp/apace-source.XXXXXXXX)
compiler/macos/build.sh assemble > "$out/mac.apace"
apps/author/apace-author list "$out/mac.apace"
apps/author/apace-author focus "$out/mac.apace" resolve_names
```

B reads one canonical stream. The [assembly rules](assemble.sed) preserve [Linux B](../b.apace) on disk. They replace scanner and grammar helpers, remove unused Linux encoding helpers and adapt `compile` to the Mac front end, optimizer and emitter. The script sorts the combined definitions by ID with the stream header first. The [input manifest](sha256sums) and the digest of the assembled source guard against accidental changes to the splice points.

Edit these passes directly in [frontend.apace](frontend.apace). The Mac process compiler uses the same definitions.

- `check_grammar` assigns roles, checks the shape of each node and collects definitions and the entry point.
- `resolve_names` checks scopes and links references to bindings. It uses the name table slots at function nodes to record whether a function has one caller.
- `type_schedule` packs signatures and body expressions at opposite ends of one array. `scheduled_node` visits definitions first, then reads each group in postorder.

For the pinned build, `apace-author focus` prints 5,028 bytes for `check_grammar`, 11,166 for `resolve_names` and 1,379 for `type_schedule`. The remaining `compile` focus is 241,255 bytes. To repeat the measurement after a change, run `apps/author/apace-author focus "$out/mac.apace" resolve_names | wc -c` for each label.

For local edits, `compiler/macos/build.sh assemble --draft` prints the current stream without checking digests. This mode only emits source. Keep the original file boundaries when applying edits.

## Target checks

Run [tests/run.sh](tests/run.sh) with a native compiler path. It checks 15 exact diagnostics and runs the [shared B fixtures](../tests/fixtures.sh). It compiles the bootstrap tools for the Mac and uses them to reproduce both original plans and Linux executables. A Mac build of [Linux B](../b.apace) must regenerate the pinned B2 executable. Finally the script checks the 16 target fixtures below. For full-size streams, run the separate [inspector tests](../../apps/inspect/tests/readme.md).

[Branches](tests/branches.apace) checks a slot at offset 65,536 and both directions of a 2 MiB transfer, including the conditional skip and branch PC. It also checks the first out-of-range word on each side of the signed 19-bit displacement and the encoding of a short conditional branch. The test uses zero-length input and output. [Exits](tests/exits.apace) selects normalized status, length, contract, multiplication and bounds failures by input byte.

[Registers](tests/registers.apace) checks promotion, adjacent reuse, the branch barrier and the resulting byte offsets. It checks that a scalar return can reuse the result of a call on fallthrough and reloads the result if another branch reaches the return. It distinguishes comparisons consumed only by a branch from live booleans and conditions at a join. [Updates](tests/updates.apace) builds a 16 MiB array with repeated literal writes and a dynamic final update. Allocating a separate buffer per update would exceed B’s storage cap. [Aliases](tests/aliases.apace) exercises borrowed input, a conditional initializer, a private call and both dynamic and constant bounds failures.

[Layout](tests/layout.apace) checks frame order, equal sizes, an empty frame, an intervening type declaration and an offset inside a 16 MiB frame. It also checks the smallest and largest pending-write logs and the largest aligned byte offset. Inputs 1 through 4 must fail the `log_base` precondition (68) before arithmetic can fail (70).

The same fixture checks the last partial word of a byte fill. Five bytes at offset 4,294,967,291 place that word at the largest representable offset. Moving the start one byte higher must fail the precondition in both `fill_words` and `fill_row` (inputs 5 and 6, exit 68). Aligned byte counts and word fills need no padding address. Run `apps/author/apace-author scalar "$work/mac.apace" fill_padding` to verify the shared address calculation for all admitted inputs.

[Accumulation](tests/accumulate.apace) checks unchanged iterations, repeated byte indices, word writes, reads of the original state, a loop that needs earlier writes and a `stop` that swaps two values. Input 1 fails the last byte index before a later division by zero. Input 2 reaches that division.

[Memory](tests/memory.apace) checks a borrowed pair and its projection, separate results from three calls through two aliases, fresh zeros on repeated loop entry, an exit using an alias of the state and a guarantee that reads beyond the reported prefix. Adding an unused alias must leave the object unchanged. [Partial clearing](tests/partial.apace) reuses dirty scratch space from a condition as the beginning of a larger zeroed array. [Output](tests/output.apace) exercises short, empty, oversized and full results with an unaligned capacity.

[Widths and registers](tests/speed.apace) compares the size calculation against all 63 row encodings. It also checks the exact encodings of a leaf return, a register addition and a branch on equality. It covers both branch widths, prologues, short copies, literal pools through 64 words, the 64-row lookahead limit and loops with and without calls or nesting. It checks frame selection, the first and last base registers, large immediates and the fallback for unselected regions. [Appends](tests/append.apace) checks nested writes, preserved input and tail words, a full buffer, a different precondition and a failing guarantee.

[Transfers](tests/transfers.apace) changes two different bytes through a borrowed parameter and keeps both results live. The test compares every output byte for 31–48 words and 1,048,577 words, including all 16 possible tail lengths. The [width checks](tests/speed.apace) also exercise nearby addresses and both sides of the loop counter’s 16-bit boundary. The [scalar reference tests](../../verification/scalar/tests/references.sh) compare the width formula and the overlap test against independent definitions on every input.

[Fills](tests/fills.apace) checks a byte and a word initializer supplied at runtime. It compares every byte and word across the 32-byte boundary and all tail lengths, plus an 8 KiB buffer and a loop with more than 65,535 iterations. The [width checks](tests/speed.apace) also cover byte and word fills, zero clears and the suffix after a literal pool.

[Scalar calls and literals](tests/scalars.apace) exercises a nine-parameter call with nested calls, a borrowed array and a pair. The success path also checks a computed record index and arithmetic on both sides of the 4,095 immediate limit. The remaining inputs check private contracts, overflow, underflow and which fault occurs first when both an index and an addition fail.

[Control flow](tests/flow.apace) tries all 16 combinations of four boolean inputs, compares a stored boolean with a branch result and passes eight arguments to a leaf. The other inputs exercise contracts, skipped and taken faults, a changing loop state, a zero-length array and cases where a disjunction or a narrowing conversion still needs a check.

The [front-end test](tests/frontend.apace) checks all 88 keyword codes and the remaining [token cases](tests/tokens.txt) with a newline and again at end of input. It covers similar spellings, 128- and 129-byte names, identifiers containing invalid bytes, definition IDs, integer overflow and leading zeroes. Its loop matches an optional record and calls a later definition. It checks `child_role` at the two largest `u32` indices. It also checks operand roles and arity errors for pair, array and binary operations, the byte literal boundary, all 1,024 entries of a sorted ID table and a missing ID on either side. A mixed set of roles checks that scheduling skips metadata and preserves the order within each group.

[Little-endian reads and writes](tests/words.apace) compares ordinary and staged stores at every valid byte offset in an eight-byte array. The next component of the staged pair must still see the old byte. A different shift must keep its original result. The test also uses colliding names, reuses the loop names after their scope ends, and exercises a reader without a proven bound. Input 5 fails a staged store, 6 fails an unproven read, 7 fails the reader contract and 8 fails an ordinary store.

### Verify the log offset

For a [staged loop](../../docs/macos.md#optimizations), the compiler reserves two words per write and one word for the bound just before the cursor. When `commit_array` records or replays a write, it uses that cursor to find the start of the log.

The [`log_base` contract](layout.apace) checks that `2 × count + 1` fits in a word, that the cursor has at least that many words before it, and that the remaining offset fits in 30 bits. The result must be a word-aligned 32-bit byte address pointing to the first reserved word.

Run the [scalar checker](../../verification/scalar/readme.md) on the assembled compiler to check the helper independently of its callers.

```sh
apps/author/apace-author scalar "$work/mac.apace" log_base
```

Of all 2⁶⁴ input pairs, the precondition admits 2,017,612,633,061,982,208. The checker verifies both the calculation and the result on every admitted pair. With the old unrestricted precondition, the first counterexample was `(0, 0)`, which has no room for the bound.

## Optimizations

The compiler applies [these passes](../../docs/macos.md#optimizations) automatically. On this Apple silicon Mac, the median peak resident size over five compilations fell as follows. Each row uses identical input bytes for the two builds.

| Compiler input | Prior build | With memory passes |
|---|---:|---:|
| [Reverse](../../docs/fixtures/reverse.apace), 851 bytes | 185.47 MiB | 2.80 MiB |
| [Inspector](../../apps/inspect/inspect.apace), 8,522 bytes | 185.48 MiB | 3.11 MiB |
| Previous compiler source, 131,258 bytes | 185.59 MiB | 7.64 MiB |
| Compiler source after memory passes, 140,860 bytes | 185.61 MiB | 7.94 MiB |

The current compiler reserves 133.22 MiB for static frames. The shared type schedule takes 2 MiB. Computing scope ends on demand freed another 2 MiB, and the name index adds just over 16 KiB. Only pages it touches need to become resident. Larger inputs can touch more pages. To repeat a measurement after rebuilding, run `/usr/bin/time -l "$work/mac0" < "$work/mac.apace" > /dev/null` and divide the maximum resident set size by 1,048,576. Use the same source and output destination for both compilers.

The generated inspector has the following sizes in bytes.

| Build | Object | `__text` | Writable frames |
|---|---:|---:|---:|
| With constant bytes, array destinations and local registers | 13,192 | 12,628 | 16,909,288 |
| With frame ordering and loop reuse added | 9,680 | 9,116 | 16,860,820 |
| With memory passes added | 9,672 | 9,108 | 16,860,816 |
| With block caching, short copies and loop registers | 9,584 | 9,020 | 16,860,816 |
| With frame bases, short branches and comparison fusion | 7,932 | 7,368 | 16,860,816 |
| With scalar folding, forwarding and register calls | 6,100 | 5,536 | 16,860,816 |
| With short-circuit branches, range analysis and leaf functions | 5,080 | 4,516 | 16,860,816 |
| With native little-endian reads | 4,932 | 4,368 | 16,860,816 |
| With 64-byte copy loops | 4,956 | 4,392 | 16,860,816 |
| With 32-byte fill loops | 4,980 | 4,416 | 16,860,816 |

Use `wc -c "$work/inspect.o"` and `otool -l "$work/inspect.o"` after the rebuild. Each text section contains 45 inline data words. Subtract them from the word counts to obtain 3,112, 2,234, 2,232, 2,210, 1,797, 1,339, 1,084, 1,047 and 1,053 instructions. These are static counts. The 16 MiB input limit is unchanged.

All seven leaf functions in the inspector omit their stack frames. The `word` reader checks `p <= len(d) - 4` at entry. After that check, `word` reads four bytes with one `ldr`. The `half` reader uses `ldrh` after its two-byte check. To inspect the emitted code, run `otool -tvV "$work/inspect.o"`.

The inspector skips non-loadable headers without copying its accumulator. Each loadable header stages 103 writes in 824 bytes and commits them in order. Full-output copies remain outside the header loop. The 35-byte error message fits in nine inline words including padding. The error path copies them once and clears the unused suffix.

### Large transfers in generated programs

[Large array copies](../../docs/macos.md#generated-code) now move sixteen words per iteration, then copy the exact tail. On this Mac the change mattered most for replaying long histories in [Accord](https://github.com/awhirling/accord/tree/3856d268ccbc27f433cf4e446b0c657f9663318c9d938fae99f4d7aee8db92ac). Each revision updates a bounded event table.

The test compiled the same 362,702-byte `./build.sh --source` program with the [previous process target](https://github.com/awhirling/apace/tree/12eaac1/compiler/process/macos) and the new target. Both runs of `verify-history --full` returned the same result on a catalog of 2,048 revisions with distinct random event IDs. The revisions alternated between two snapshots of a record definition differing only by a trailing space. Both builds reused repeated snapshots within a single command.

After two warm-ups per build, 11 measurements per build in alternating order gave median wall times of 940 ms and 436 ms. Retired instructions fell from 14.47 billion to 4.11 billion. The measurement includes process startup and local file reads. It describes this history and filesystem. Compiling the compiler itself took about 16.5 ms on either build.

## Measuring compilation speed

Run the same inputs through each compiler. These measurements used a warm-up, then the median of 21 wall times per compiler, alternating the order of the two builds. They include process startup. Peak resident memory and retired instructions are medians from five separate runs with `/usr/bin/time -l`.

### Indexed call sites

The compiler used to scan the whole program each time it had to decide whether a helper had exactly one call site. That decision lets the compiler [borrow a large result or skip a redundant clear](../../docs/macos.md#generated-code). Name resolution now records the first call expression at the callee’s function node. A second call marks it as shared, even if the calls use different aliases. A `use` declaration alone never counts. Function nodes have no local binding, so the [index](assemble.sed) reuses their entries in the name table. The slot pass also avoids setting up helper arguments for unrelated expressions.

This comparison used the compiler source before indexing (197,414 bytes) and after indexing (197,245 bytes). Each row used identical input on both builds. All object bytes matched for each input.

| Input | Prior time | Indexed time | Prior instructions | Indexed instructions | Indexed peak |
|---|---:|---:|---:|---:|---:|
| Reverse | 2.21 ms | 2.25 ms | 12.2 M | 12.2 M | 2.83 MiB |
| Inspector | 2.74 ms | 2.79 ms | 19.6 M | 19.6 M | 3.20 MiB |
| Author, 71,593 canonical bytes | 6.55 ms | 6.39 ms | 86.0 M | 81.9 M | 5.31 MiB |
| Planner checker, 134,750 bytes | 9.77 ms | 9.42 ms | 146.7 M | 139.4 M | 7.17 MiB |
| Prior compiler | 14.84 ms | 14.27 ms | 239.0 M | 222.6 M | 9.81 MiB |
| Indexed compiler | 14.83 ms | 14.09 ms | 238.7 M | 222.3 M | 9.75 MiB |
| Generated chain, 512 helpers | 12.92 ms | 6.32 ms | 265.7 M | 93.1 M | 5.61 MiB |
| Generated chain, 1,023 helpers | 41.87 ms | 11.89 ms | 886.6 M | 197.7 M | 8.20 MiB |

Compiling the indexed compiler took 5.0% less time and retired 6.9% fewer instructions. The compiler object shrank by 24 bytes. The two smallest inputs took up to 0.05 ms longer and peaked about 32 KiB higher on this run. The generated chain deliberately stresses call-site lookup at the 1,024-definition limit. Its speedup depends on the number of large results.

To generate that input, build [apace-author](../../apps/author/readme.md#build) and run the following once. Change `n` to 512 for the shorter chain. Keep the same generated file for both compilers in the [timing loop](#repeat-the-measurements).

```sh
set -eu
awk -v n=1023 'BEGIN {
    print "(apace 0)"
    for (i=0; i<n; i++) {
        printf "(fn stage%d (export) (contract (in) (out (array u8 4096)) (require true) (ensure true)) (body ",i
        if (i==0) print "(fill u8 4096 0)))"
        else printf "(let data (call stage%d) (put data %d %d))))\n",i-1,i%256,i%256
    }
    printf "(fn run_chain (export run) (contract (in (data (array u8 0)) (used u32)) (out (pair u8 (pair (array u8 4096) u32))) (require true) (ensure true)) (body (let final (call stage%d) (pair 0 (pair final (u32 256))))))\n",n-1
}' > "$work/chain.draft"
apps/author/apace-author init "$work/chain.draft" > "$work/chain.apace"
```

### Earlier name resolution, grammar checks and native word operations

The prior build used the 190,005-byte source. Each row compares the same input on this Mac.

| Input | Prior time | Current time | Prior instructions | Current instructions | Current peak |
|---|---:|---:|---:|---:|---:|
| Reverse | 1.95 ms | 1.94 ms | 12.2 M | 12.1 M | 2.80 MiB |
| Inspector | 2.59 ms | 2.58 ms | 20.9 M | 19.6 M | 3.17 MiB |
| Prior compiler, 190,005 bytes | 14.68 ms | 13.29 ms | 270.7 M | 230.6 M | 9.36 MiB |
| Current compiler, 197,414 bytes | 15.15 ms | 13.73 ms | 280.5 M | 238.8 M | 9.81 MiB |

The new source took 9.4% less time to compile and used 14.9% fewer instructions. The previous compiler peaked at 9.94 MiB on this input. Small-input timings were nearly unchanged. The compiler object grew from 161,244 to 165,916 bytes. Its Mach-O writer now uses four native word stores for the matched byte sequences. To see those stores, run `otool -tvV "$work/mac0.o"` and look for `str w9, [x12, w10, uxtw]`.

### Earlier token scanning, type scheduling and lowering

This comparison used the 192,504-byte build and the 190,005-byte build. Both emitted identical objects for each input below.

| Input | Prior time | Current time | Prior instructions | Current instructions | Current peak |
|---|---:|---:|---:|---:|---:|
| Reverse | 2.15 ms | 2.17 ms | 12.6 M | 12.2 M | 2.75 MiB |
| Inspector | 2.86 ms | 2.67 ms | 24.3 M | 20.8 M | 3.14 MiB |
| Prior compiler, 192,504 bytes | 19.34 ms | 15.86 ms | 353.8 M | 278.1 M | 9.80 MiB |
| Compiler after scheduling changes, 190,005 bytes | 18.96 ms | 15.49 ms | 344.5 M | 270.4 M | 9.55 MiB |

On the 190,005-byte source, compilation took 18.3% less time and retired 21.5% fewer instructions. The prior build used 9.52 MiB of resident memory on this input. These measurements depend on the host and its load.

### Earlier control-flow changes

The following measurements compare the 179,002-byte build with the 192,504-byte build after short-circuit lowering, range analysis and leaf register allocation.

| Input | Earlier time | Current time | Earlier instructions | Current instructions | Current peak |
|---|---:|---:|---:|---:|---:|
| Reverse | 1.95 ms | 1.92 ms | 12.7 M | 12.6 M | 2.77 MiB |
| Inspector | 2.68 ms | 2.71 ms | 25.3 M | 24.3 M | 3.20 MiB |
| Earlier compiler, 179,002 bytes | 18.57 ms | 17.03 ms | 360.3 M | 330.8 M | 9.30 MiB |
| Compiler after control-flow changes, 192,504 bytes | 19.94 ms | 18.22 ms | 385.5 M | 354.1 M | 9.70 MiB |

Compiling the 192,504-byte source took 8.6% less time on this Mac. Its peak resident size was 9.45 MiB with the earlier compiler. The two small inputs took nearly the same time in both builds.

On the 179,002-byte input, the number of consecutive `cset w9`, `str w9`, `cbz w9` or `cbnz w9` sequences fell from 752 to 160. This is a static count. Expressions that must produce an observable boolean still materialize it.

### Repeat the measurements

After rebuilding, run this in zsh from the repository root. For a comparison, set `prior` to a previously verified native compiler before running it. Keep the input paths fixed. The self-build and target checks verify the output separately.

```sh
set -eu
zmodload zsh/datetime
timings=$(mktemp -d "$work/timings.XXXXXXXX")
for source_file in docs/fixtures/reverse.apace apps/inspect/inspect.apace "$work/mac.apace"
do
    compilers=("$work/mac0")
    if [[ -n ${prior:-} && "$prior" != "$work/mac0" ]]; then compilers+=("$prior"); fi
    for tool in "${compilers[@]}"
    do
        "$tool" < "$source_file" > /dev/null
    done
    for n in {1..21}
    do
        for tool in "${compilers[@]}"
        do
            start_time=$EPOCHREALTIME
            "$tool" < "$source_file" > /dev/null
            elapsed=$(( (EPOCHREALTIME - start_time) * 1000 ))
            if [[ "$tool" = "$work/mac0" ]]; then label=current; else label=prior; fi
            print -r -- "$elapsed" >> "$timings/$label"
        done
        compilers=("${(@Oa)compilers}")
    done
    for tool in "${compilers[@]}"
    do
        if [[ "$tool" = "$work/mac0" ]]; then label=current; else label=prior; fi
        printf '%s %s %.2f ms, ' "$source_file" "$label" "$(sort -n "$timings/$label" | sed -n '11p')"
        : > "$timings/$label"
        for n in {1..5}
        do
            /usr/bin/time -l "$tool" < "$source_file" > /dev/null 2> "$timings/run"
            awk '/maximum resident set size/{print $1}' "$timings/run" >> "$timings/rss"
            awk '/instructions retired/{print $1}' "$timings/run" >> "$timings/count"
        done
        sort -n "$timings/rss" | awk 'NR == 3 {printf "%.2f MiB, ", $1/1048576}'
        sort -n "$timings/count" | awk 'NR == 3 {print $1, "instructions"}'
        : > "$timings/rss"
        : > "$timings/count"
    done
done
```

# Apace 0 · Bootstrap target

Proposed revision 0 for the [bootstrap source profile](bootstrap-profile.md). Fix one encoding so two people can independently derive the same file. The [emitter](bootstrap-emitter.md) supplies function bodies. The [reversal fixture](bootstrap-cases.md) gives a complete expected image.

Target a single Linux x86-64 process with one thread, 4,096-byte pages and blocking input and output. The process runs one invocation and exits. No dynamic loader, external symbols, libraries, relocation sections or runtime code generation are needed.

## Executable layout

Use an ELF64 executable. Follow the generic ABI's [file header](https://gabi.xinuos.com/elf/02-eheader.html) and [program header](https://gabi.xinuos.com/elf/07-pheader.html) layouts and Linux's [machine identifiers](https://github.com/torvalds/linux/blob/master/include/uapi/linux/elf-em.h) and [segment definitions](https://github.com/torvalds/linux/blob/master/include/uapi/linux/elf.h). All multibyte fields are little endian. Offsets and lengths below are decimal. Hexadecimal byte strings appear in file order.

Write the 64-byte header, three 56-byte program headers, the exit routines, all functions in increasing ID order and the entry adapter. No intervening alignment or trailing bytes. Include uncalled definitions in this profile. Define `F` as the final file length, `W` as total writable storage and `A` as the file offset of the first adapter instruction.

| Offset | Width | Field | Value |
|---|---|---|---|
| 0 | 16 | `e_ident` | `7f 45 4c 46 02 01 01 00 00 00 00 00 00 00 00 00` |
| 16 | 2 | `e_type` | 2 |
| 18 | 2 | `e_machine` | 62 |
| 20 | 4 | `e_version` | 1 |
| 24 | 8 | `e_entry` | `0x00400000 + A` |
| 32 | 8 | `e_phoff` | 64 |
| 40 | 8 | `e_shoff` | 0 |
| 48 | 4 | `e_flags` | 0 |
| 52 | 2 | `e_ehsize` | 64 |
| 54 | 2 | `e_phentsize` | 56 |
| 56 | 2 | `e_phnum` | 3 |
| 58 | 6 | `e_shentsize`, `e_shnum`, `e_shstrndx` | Three zero halfwords |

Write these program headers at offsets 64, 120 and 176. The first two fields are four bytes each. The remaining six fields are eight bytes each. Every eight-byte field in this target fits an unsigned word followed by four zero bytes.

| Segment | Type | Flags | File offset | Virtual address | Physical address | File size | Memory size | Alignment |
|---|---|---|---|---|---|---|---|---|
| Read and execute | 1 | 5 | 0 | `0x00400000` | `0x00400000` | `F` | `F` | 4096 |
| Read and write | 1 | 6 | 0 | `0x10000000` | `0x10000000` | 0 | `W` | 4096 |
| Stack | `0x6474e551` | 6 | 0 | 0 | 0 | 0 | 0 | 16 |

The writable segment starts zero-filled and occupies no file bytes. Code has no write permission. The stack requests no execute permission. Check that both load ranges, rounded to pages, are disjoint and fit below `0x100000000`. Check `F` and `W` against the recorded limits before committing the header. Never narrow an overflowing calculation to obtain an address.

## Private calling convention

The adapter sets `RBP` to the fixed writable base `0x10000000` and clears the direction flag. Every function preserves both. Other registers used by a template are scratch. Nothing is live in a scratch register across calls. `RSP` carries return addresses only. Use a direct near call and `c3` to return. This is a private convention for the closed image. No function calls a C library.

Reserve one fixed frame per function in ID order starting at writable offset zero. Place parameters in declaration order, then a distinct result, then the maximum simultaneously live scratch space of that function. The next frame begins immediately afterward. No frame can be active twice because calls descend strictly in ID order and execution is serial. A reentrant, threaded or suspended runtime needs its own storage plan.

| Type | Layout |
|---|---|
| `bool` | Four bytes holding 0 or 1 |
| `u8`, `u32` | Four bytes holding the zero-extended value |
| `(array u8 n)` | Exactly `n` bytes plus zero padding to a multiple of four |
| `(array u32 n)` | Exactly `4 × n` bytes |
| `(pair a b)` | Layout of `a` immediately followed by layout of `b` |

Zero-length arrays occupy zero bytes. Their slots can share an offset. No operation may access a byte of such a slot. Check sizes against remaining space before multiplying, adding or rounding. Initialize all bytes of a newly produced value, including padding. A second call can see old scratch bytes if the emitter omits a write.

Compute maximum simultaneous return addresses by giving a leaf depth one and a caller depth one plus the maximum depth of its actual callees. Reserve at least eight bytes per level for the `run` path, including the adapter's call into `run`. The host must supply adequate stack and mapped memory. A terminated process has no usable result.

## Exit routines

Use the [instruction encoding conventions](bootstrap-emitter.md#instruction-templates) throughout. Place `b8 3c000000 0f05 0f0b` at offset 232. It exits with the code in `EDI` and traps if the exit syscall returns. Immediately follow this with eight ten-byte entries in ascending status order. Each emits `bf U(status) e9 R(232)`. Entry `E(k)` starts at `241 + 10 × (k − 64)`. Function code therefore begins at 321.

| Status | Meaning |
|---|---|
| 0 | The complete success prefix was written. |
| 1 | The program returned nonzero status and the diagnostic prefix was written. |
| 64 | More than `N` input bytes arrived. |
| 65 | Input or output failed, including zero progress on a nonempty write. |
| 66 | The returned byte count exceeded `M`. |
| 67 | The entry precondition was false. |
| 68 | A private call violated its precondition. |
| 69 | A postcondition was false. |
| 70 | Arithmetic overflow or underflow. |
| 71 | An index was outside its array. |

The seed reports a fault category. The [diagnostic evaluator](execution.md#what-a-call-means) can replay a failing invocation to recover its source path. A false predicate and an arithmetic fault while evaluating the predicate are different failures.

## Entry adapter

Use the Linux [x86-64 syscall convention](https://man7.org/linux/man-pages/man2/syscall.2.html) and [syscall numbers](https://github.com/torvalds/linux/blob/master/arch/x86/entry/syscalls/syscall_64.tbl) for `read`, `write` and `exit`. Only file descriptors 0, 1 and 2 are used. Treat every negative syscall result as a host failure. This version retries positive short transfers and fails on interruption. The host must discard partial output on a signal or failed exit, even after a [successful short write](https://man7.org/linux/man-pages/man2/write.2.html).

Let `I` and `O` be **absolute addresses** of the input and output arrays. Let `L`, `S` and `Q` be **frame offsets from RBP** of the input count, result status and output count. If the `run` frame starts at `B`, these are fixed by the signature.

```text
I = 0x10000000 + B
L = B + round4(N)
S = L + 4
O = 0x10000000 + S + 4
Q = S + 4 + round4(M)
```

The adapter [reads](https://man7.org/linux/man-pages/man2/read.2.html) up to `N + 1` bytes into the input slot. The extra byte lands in its padding or the first byte of the still unused count slot. That byte is reachable even for `N = 0`. If it arrives, exit immediately without calling the program. For valid input the unread tail remains zero. On EOF set the count to the distance advanced and invoke `run` once.

Emit these rows in order. Labels mark positions and occupy no bytes. `U` writes one unsigned word and `R` writes one signed relative displacement from the end of that field. `run` in a displacement denotes the exported function's first instruction.

```text
entry   fc bd U(0x10000000) 31ff be U(I) ba U(N+1)
read    31c0 0f05 4885c0 0f88 R(E(65)) 0f84 R(got)
        01c6 29c2 0f84 R(E(64)) e9 R(read)
got     89f0 2d U(I) 8985 U(L) e8 R(run)
        8b95 U(Q) 81fa U(M) 0f87 R(E(66))
        be U(O) 8b85 U(S) 85c0 0f95c0 0fb6f8 ffc7
write   85d2 0f84 R(done) b8 U(1) 0f05 4885c0 0f8e R(E(65))
        01c6 29c2 e9 R(write)
done    ffcf e9 R(232)
```

The adapter is 149 bytes. Check the result count before the first write. Normalize the status to 0 or 1, add one to select stdout or stderr, then subtract one from that descriptor for the exit status. A zero-length result skips the write syscall. Positive transfers advance the address and reduce the remaining count. Registers `RCX` and `R11` carry no state across a syscall.

This adapter supplies the [bounded exchange](bootstrap.md#a-bounded-host-interface) for reconstruction. Neither the adapter nor the fixed addresses isolate an untrusted executable from its host. Treat running a bootstrap image as executing native code with the authority of its process.

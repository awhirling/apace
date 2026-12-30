# APX · Apace executable images

Design draft. The [APX 0 compiler](../compiler/apx/readme.md) reproduces the [two-byte reversal](apx-examples.md) tested under an emulated host. [APX 1](service-image.md) describes a service that can wait for a write. The [Linux bootstrap](bootstrap-target.md) and [macOS target](macos.md) keep their existing formats.

**Before executing a single instruction, a host should be able to tell what it would have to provide.** A checker can then ask whether the native code honors that interface. The host decides whether it can make those commitments here and now.

The [Apace inspector](../apps/inspect/readme.md) reads these declarations directly from the reversal image.

```text
APX 0   x86-64   exchange/0
run @be55317a27744f08a522b08f10bb2f76   text+485
input up to 2 bytes   output up to 2 bytes
workspace 60 bytes   return stack 16 bytes
declared effects none
```

The host supplies bytes and receives a result. It can be a test runner, a process adapter or eventually Abide. Only the process adapter needs to know about stdin, stdout and stderr. Giving the pure function a buffer requires no permission to open a file or write to a stream.

Why give this contract its own format? The case for APX depends on what a host does with it. The test for Abide is whether it can compare two releases, identify a new request for authority and refuse an incompatible replacement before either version needs to cooperate. The [writer example](#the-first-abide-service) gives that test a specific outcome.

## What belongs in the file

| Question | Where to find the answer |
|---|---|
| What will run? | The APX image contains native instructions for one target and identifies the entry and its calling convention. |
| What does it ask for? | The image declares the entry's input and result limits, storage and permitted effect interfaces. |
| How can we reproduce these bytes? | The separate [APB build record](apb.md) identifies the source, producers or reference rules, settings and expected products. |
| Who built or released it? | [APA attestations](apa.md) identify specific events. The requester decides which issuers to trust for each role. |
| What has been established? | The [checker](verification.md#scope-of-a-decision) replays [APV evidence](apv.md) against the required claims and their exact inputs, including the complete image for native claims. |
| What can it use now? | The host owns the reservations, grants, generations and outstanding work. |

This split lets two compilers produce the same image and lets someone supply a better proof without relinking it. Changing even a limit in the header changes the image. An entry [ID](graph.md#identity-revisions-and-snapshots) can survive an edit, so it cannot identify the release by itself.

## First experiment

Give APX 0 one pure `run` entry with the [bounded exchange](bootstrap.md#a-bounded-host-interface) signature. Use the existing x86-64 function bodies and private frames. Move the exchange with the outside world into the host. Keep the checks inside the functions.

The format version describes the file. The machine and interface numbers together select a versioned native calling convention. The only pair defined for format 0 is x86-64 with `exchange/0`. That interface fixes the export, types, empty effect list and absence of persistent state. A host can read the whole declaration in 64 bytes.

`N` and `M` must match the two array lengths in the [entry signature](bootstrap-profile.md#resolution), including zero. They describe the representation. The entry's `require` determines which values are in its domain. The release check needs the source contract to establish both facts.

### Bytes on disk

Write the header followed immediately by one fully linked instruction range called `text`. All integer fields are unsigned little-endian words of four bytes. Offsets are decimal. There are no relocations, imported symbols, embedded proofs or trailing bytes.

| File offset | Field | Meaning |
|---|---|---|
| 0 | Magic | Four bytes `41 50 58 00` |
| 4 | Format | 0 |
| 8 | Machine | 1 for x86-64 |
| 12 | Interface | 1 for `exchange/0` |
| 16 | `C` | Length of text in bytes |
| 20 | `E` | Entry byte offset **from the start of text** |
| 24 | `W` | Private zero-filled workspace in bytes per invocation |
| 28 | `K` | Return stack in bytes per invocation, including the return from `run` |
| 32 | `B` | Byte offset of the `run` frame in the workspace |
| 36 | `N` | Input capacity in bytes |
| 40 | `M` | Result capacity in bytes |
| 44 | Flags | Zero |
| 48–63 | Entry ID | Sixteen bytes, one per pair of hex digits after `@`, in printed order |

Use a fixed layout while there is only one range to load. This costs a copy on a host that needs a page boundary between the header and executable memory. Revisit alignment and a section directory when a second range, such as shared read-only data, has a concrete use.

### Reading an image

1. Require the complete header and magic. Report an unknown format, machine, interface or nonzero flags as unsupported. Never guess an older interpretation.
2. Limit the complete file to 16 MiB. Require `C = file length − 64`, `10 ≤ E < C` and the five fault sites below. An entry at the first byte after text is invalid.
3. Require `W` and `B` divisible by four, `B ≤ W ≤ 268435456` and `K` a multiple of eight from 8 through 8,192. These provisional limits match the [bootstrap profile](bootstrap-profile.md#limits-and-diagnostics) with at most 1,024 active functions.
4. Starting with `W − B` bytes, fit the following fields in order. Round each array up to four bytes. Check each length and its padding against the remaining space before subtracting. Never wrap an offset or allocate the declared workspace just to inspect a file.

| Frame field | Size in bytes |
|---|---|
| Input array | `round4(N)` |
| Used input length | 4 |
| Result status | 4 |
| Result array | `round4(M)` |
| Used result length | 4 |

Passing these checks establishes the file shape. An in-range entry can still point into the middle of an instruction. A plausible workspace can still be too small for a helper. A declaration of zero effects cannot constrain arbitrary native code.

### Calling the entry

Use the [revision 0 templates](bootstrap-emitter.md#instruction-templates) for this experiment. Start text with five copies of `0f 0b` (`ud2`). Trap codes 67 through 71 use text offsets `2 × (code − 67)` in [bootstrap order](bootstrap-target.md#exit-routines). Place the functions next in ID order. Resolve every branch and call against the new layout. Set `E` to the first instruction of `run` and `K` to eight times the maximum call depth including `run`.

1. Reject input longer than `N` before entry. Give the invocation fresh, disjoint writable workspace and return stack, both non-executable. Give text read and execute permission only. The host accounts separately for mapping, adapter and result storage.
2. Use a four-byte-aligned workspace wholly below 2³² because the templates form some addresses in 32-bit registers. Copy the input to `B`, leave the unused tail and padding zero and write the actual length. Set `RBP` to the workspace base and clear the direction flag.
3. Enter at `text + E` with an eight-byte-aligned stack growing down. The host's return address occupies the top eight bytes of the reservation. Private calls push one return address each. The host saves its own register state outside the image.
4. On normal return require a status word in 0 through 255 and a result length at most `M`. Copy out the status and exactly that prefix before releasing storage. An invalid representation fails the invocation. The host chooses how to deliver a valid result.
5. A designated trap ends the invocation without a result. Code 67 reports [`outside_domain`](execution.md#what-a-call-means). Codes 68–71 report faults. Any other unexpected trap or exit fails the invocation. Never resume a faulting call or publish a partial result. A returned status byte of 69 is distinct from a trap at text offset 4.

## What a host must decide

The [host interface](host.md) follows the checked image from the installation through admission, return and release of its storage.

**Inspect.** Read the declaration without executing the image. A machine mismatch can still permit inspection by a reader that knows the format.

**Check.** Start from the [expected release and policy](releases.md#issuing-a-request). Bind the complete header and text to the selected snapshot, entry, target, settings and providers. Independently check the claims needed for that use, including the instruction destinations, memory accesses, stack bound and enforcement of the effect boundary. A missing mandatory proof leaves the claim `unknown`. Keep development images isolated.

**Activate.** Use the same immutable bytes that were checked. Match the actual host to the [execution environment](environments.md#resolving-a-build), enforce isolation and reserve resources for every overlapping invocation. Refuse the call if the host cannot honor the plan. A prior success cannot reserve space for a later call.

## The first Abide service

The [partial response writer](environment-examples.md#a-partial-response-and-a-concurrent-edit) needs a [different interface](host.md#a-service-on-abide). The [APX 1 layout](service-image.md#bytes-on-disk) answers the following questions for one writer. An APX 0 reader must refuse it.

| What Abide needs to know | What the service image should declare |
|---|---|
| Where can execution start or continue? | Concrete turn, resume and commit entries with their message, saved value, reply, result and state layouts. |
| What may it request? | Ordered [effect slots](effects.md#declaring-a-turn). Slot 0 accepts the versioned write protocol with at most six bytes per request. |
| What must stay available? | Storage bounds by phase, including pinned requests and a completion place outside the inbox. Identify the deployment assumptions those bounds use. |
| Can it replace a running writer? | The message length and meaning of the cursor. The first contract permits only identity transfer. Check compatibility against the actual old release and pending obligations. |

In the [worked service image](service-image-examples.md), change byte 44 to raise the write limit from six to eight. The same connection and unchanged code cannot justify the extra authority. Abide must detect the wider request before starting the candidate. A six-byte grant is insufficient.

Even a byte-identical replacement must wait for a pending write to settle. If three bytes of `ok=12\n` were accepted, commit cursor 3 and transfer the remaining work under the [handover rules](concurrency.md#cancellation-and-upgrades). The new writer offers `12\n`. Only the running host can know which prefix was accepted.

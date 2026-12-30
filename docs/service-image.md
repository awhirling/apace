# APX 1 · Service images

Design draft for the [Abide host](host.md#a-service-on-abide). The [worked image](service-image-examples.md) writes one six-byte line over as many turns as the stream needs.

**The image tells the host where it can enter and what can come back.** A turn can finish or ask to write part of the current message. If it asks, the host can release the whole invocation, wait, then call the exact resume associated with that request. No native stack survives the wait.

Keep [APX 0](apx.md#first-experiment) for pure exchanges. Give the new file layout format number 1 and the service calling convention interface number 2. The first combination is x86-64, `service/0`, with one value contract called `prefix/0`. An older reader must stop at the format word. Neither convention can call an entry of the other.

## What the first service can do

One image implements one service. A deployment can start several instances. Each message is an immutable array of exactly `N` bytes. The committed state is a `u32` cursor counting the prefix already accepted for the head message. A new head starts at zero. A cursor equal to `N` permits a silent finish.

```text
turn(message, cursor)       → done(result) | issue(site, start, count, saved)
resume[site](saved, reply)  → result
commit(cursor, result)      → next(cursor, disposition)
```

The saved value is the original cursor. A reply carries a write status and progress. A result carries the new cursor and status. The host looks up the site in the selected image. That lookup fixes both a slot and a resume entry. A turn cannot return a capability, address, replacement message or choice of code.

This covers [writing a suffix](effect-examples.md#sending-a-partial-reply) and sending shorter chunks. The source may require a particular chunk and destination. The first contract excludes generated payloads, reads, posts, chained requests and state conversion. Add a new contract for different values or invariants. Change the interface if the meaning of a call changes.

## Bytes on disk

Use unsigned little-endian four-byte words except for the magic, definition IDs and text. All offsets below are decimal byte offsets. Tables have no gaps, padding, pointers or independent offsets. Their positions determine the meaning of each row.

| File offset | Field | Meaning |
|---:|---|---|
| 0 | Magic | `41 50 58 00` |
| 4 | Format | 1 |
| 8 | Machine | 1 for x86-64 |
| 12 | Interface | 2 for `service/0` |
| 16 | `C` | Byte length of text |
| 20 | `N` | Exact message length, 1 through 268,435,432 |
| 24 | `L` | Number of effect slots, 1 through 1,024 |
| 28 | `J` | Number of issue sites, 1 through 1,024 |
| 32 | Value contract | 1 for `prefix/0` |
| 36 | Flags | Zero |

Immediately after the header put the following tables and the complete linked text. Number rows from zero within each table.

| Start | Count | Bytes per row | Fields in order |
|---|---:|---:|---|
| 40 | `L` | 8 | Protocol, slot limit |
| `A = 40 + 8L` | `J` | 8 | Slot position, site limit |
| `B = A + 8J` | `2 + J` | 28 | Definition ID (16 bytes), text offset `E`, workspace `W`, return stack `K` |
| `T = B + 28(2 + J)` | 1 | `C` | Text, beginning with the five APX fault sites |

**Slots.** Protocol 1 means [`write/0`](effects.md#stream-output). A limit is a positive byte count per request. Keep every declared slot in source order, including unused slots. Compare **each slot limit** with its proposed grant. One smaller site, a short message or a small remaining quota cannot reduce the authority requested.

**Sites.** A site names one slot after [forwarding](effect-examples.md#passing-only-the-reply-slot). Set its limit to the minimum of `N`, the slot limit and every mapped limit along the forwarding path. Different sites may use the same slot. Number occurrences by walking the selected turn in source order, visiting both branches and expanding a forward at its occurrence with its composed slot map. Preserve this numbering through optimization. A site is a constant on its checked issue path. Reject code that substitutes another in-range site.

**Entries.** Row 0 is turn, row 1 is commit and row `2 + i` is the private resume for site `i`. This pairing needs no executable reference in the site or the returned value. Encode the 16 bytes after `@` in printed order as in [APX 0](apx.md#bytes-on-disk). Bind each ID to its role in one checked snapshot. Use ordinary, fully resolved definitions with no type parameters or behavior arguments in this profile. Two sites can use the same resume definition. Each has its own row and code range.

### Reading the declaration

1. Limit the whole file to 16 MiB. Check the magic and format before using version-specific lengths. Require all 40 header bytes for format 1. Report unknown versions, machine, interface, value contract, flags or protocol as unsupported. Refuse truncation, invalid fields and extra bytes.
2. Check `N`, `L` and `J` against their bounds **before** rounding or multiplying. Fit each table against the remaining file. Require `T ≤ file length`, `C = file length − T` and `C > 10`. Never allocate the advertised workspace to inspect the image.
3. Check every slot. For every site require `slot < L` before lookup and `1 ≤ site limit ≤ min(N, slot limit)`. A slot can exceed `N`. A site cannot.
4. Require five copies of `0f 0b` at the start of text. Require the first `E = 10`, all subsequent starts strictly increasing and every `E < C`. Each entry owns the half-open range from its start up to the next start or `C`. File offset `T + E` points at its first byte.
5. Set `P = round4(N)`. Require `W` divisible by four, at most 268,435,456 and at least `P + 24` for turn or 20 for commit and resume. Require `K` divisible by eight and between 8 and 8,192 inclusive for every entry.

A reader can now report the interface, all slot requirements, sites, entry ranges and storage. It cannot establish an instruction boundary, a source binding or a live permission from these checks.

## Calling one phase

Use the [APX x86-64 memory and return convention](apx.md#calling-the-entry) separately for each entry. Place only text in executable memory. Give the invocation fresh, disjoint non-executable storage. Zero all `W` bytes at a four-byte-aligned address below 2³² with the whole workspace below that limit. Set `RBP` to its base and clear the direction flag. Include the host return address in `K`. Keep the host's saved registers and dispatch records outside guest access.

Start the public frame at workspace offset zero. Offsets are relative to `RBP`. The host copies the inputs. The entry can write the output and use the rest of `W` as private scratch. Inputs and message padding must remain unchanged. Read outputs only on normal return. Check whole words before narrowing, indexing or changing any host state.

| Entry | Inputs | Outputs |
|---|---|---|
| Turn | Message at 0, zero padding through `P` exclusive, cursor at `P` | Five words at `P + 4` |
| Resume | Saved cursor at 0, reply status at 4, progress at 8 | Result cursor at 12, status at 16 |
| Commit | Committed cursor at 0, result cursor at 4, status at 8 | Next cursor at 12, disposition at 16 |

### Interpreting a return

Use status codes `idle = 0`, `advanced = 1`, `blocked = 2`, `closed = 3`, `denied = 4`. Dispositions are `complete = 0`, `again = 1`, `fail = 2`. Reject unknown codes and nonzero inactive words. Let `s` be the committed cursor, with `0 ≤ s ≤ N`.

| Turn output, in word order | Conditions and action |
|---|---|
| `0, s, idle, 0, 0` | Require `s = N`. Pass the result directly to commit. |
| `1, i, start, count, saved` | Require `s < N`, `i < J`, `start = saved = s`, `1 ≤ count ≤ N − start` and `count ≤ site[i].limit`. Resolve the slot and resume from that row. |

For a request, use the selected bytes of the **original pinned head**, starting at `start`. Retain the four request words after the tag. Discard the invocation. Apply the [host submission rules](host.md#one-turn-across-a-wait) to the resolved slot and that exact range. Invalid output faults before dispatch. A well-formed request refused before submission can receive `denied`.

Validate the answer against this submission. Only `advanced` accepts progress from 1 through **count**. Require zero for `blocked`, `closed` or a host-generated `denied`. Never deliver `idle` or a timeout as a reply. Preserve an impossible matching completion for recovery. A stale operation has no standing to settle the request.

Run the pinned resume once with the saved cursor and the checked reply. Require exactly `(s + progress, reply status)`. The range checks make this sum representable. Run commit with the original `s` and the validated result from either path. For result cursor `r` check the following transition before publishing it.

| Result | Required commit output | Host action |
|---|---|---|
| `r = N`, advanced or silent finish | `0, complete` | Release the head. |
| `r < N`, advanced or blocked | `r, again` | Keep the head. After blocked require fresh readiness. |
| Closed or denied | `s, fail` | Stop with the head and cursor preserved. |

Use APX fault offsets 0, 2, 4, 6 and 8 for codes 67 through 71. A trap, invalid return or unexpected exit yields no phase result. A failed entry requirement at 67 reports `outside_domain`. A fault after confirmation leaves the recorded progress and old state for reconciliation. Never redispatch the write to recover the missing commit.

## Reserving a service

The value contract fixes the following storage obligations per instance. These are logical sizes before host bookkeeping, mapping and alignment overhead.

| Lifetime | What to reserve |
|---|---|
| While active | Four bytes of committed state and one `P`-byte payload per inbox place, including the claimed head |
| During a phase | That entry's `W` and `K`. A serial worker can reuse separate maxima across entries after clearing the storage. |
| Across submission | Sixteen bytes for site, start, count and saved cursor. Retain the head backing and the original code and binding. |
| Through settlement and commit | One eight-byte reply place outside the inbox and eight bytes to carry the result into commit |

Reserve before submission even for an inline answer. Keep the completion until commit or recovery. Include identities, watches, envelopes, provider holds and any copies in the [deployment plan](environment-examples.md#a-partial-response-and-a-concurrent-edit). A provider retaining a block after settlement needs a separate lifetime bound or must delay reuse. The file cannot set the inbox capacity, worker count, quotas or available memory.

## From a declaration to a running writer

**Check the build.** Bind the entire file, including every table, to the expected source, target and checked deployment assumptions. Reconstruct the slots, site ordering, limits and resume pairings from the [service build](service-build.md#deriving-the-service-plan) and its source. Check the exact requests and silence required by the source. Verify entry boundaries, confined memory accesses, stack depth, termination and control flow. Keep ordinary branches and private calls inside the entry's range, apart from designated trap branches. Require matched returns and no ambient effects. A code range may include private helpers. No entry may jump to another phase.

**Admit the deployment.** Check the actual installation, routes, initial state, accepted message meanings, exclusive bindings and reservations. Establish which stream each message belongs to and preserve that destination across partial writes. [APB 1](service-build.md#apb-1-on-disk) records the writer build. [APV 1](service-evidence.md) checks the interaction under explicit host assumptions. The [service release decision](service-releases.md#issuing-a-use) binds these checks to the operator's intended use.

**Replace at a committed boundary.** This contract permits only identity transfer of state and messages. Require the same `prefix/0` interpretation and `N`, plus checked compatibility for the exact old and new releases, routes, stream destination and unfinished work. A shared ID or layout alone cannot establish compatibility. Compare all requested grants before pausing. Follow the [host handover](host.md#changing-owners), preserving the accepted prefix, backlog, readiness and remaining quota. Never send a pending answer to the candidate, even if both resume rows are identical.

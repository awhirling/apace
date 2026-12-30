# Apace 0 · Foreign interface cases

Design fixtures for [foreign interfaces and boundary validation](foreign.md). Use existing Apace bodies, synthetic buffers and model providers. These cases describe the general compiler. They require neither native libraries nor a running Abide service.

## The field reader

Bind [`read_chunk`](type-examples.md#reading-a-length-prefixed-field) as [`chunk_v1`](foreign.md#binding-an-endpoint). It takes a byte slice and a `u32` cursor. Inside the slice, the application uses **one byte** to say how many bytes make up the next field. The surrounding `values_0` frame uses **four bytes** for the length of the slice itself.

```text
03 00 00 00   02 41 42   00 00 00 00
slice length  contents   cursor
```

At cursor zero there is a complete two-byte field. The returned `complete` arm has index two. Its record contains the offset of the first payload byte and a slice containing exactly that field.

```text
02 00 00 00   01 00 00 00   02 00 00 00   41 42
arm index     offset        slice length  contents
```

With 14 bytes of capacity the return word is `0x000000000000000e`. With 13 it is `0x000000040000000e` and no output byte changes. The cursor is a value. Neither call moves any host cursor. Input bytes appear here in hexadecimal.

| Frame | Expected decision with 17 output bytes |
|---|---|
| `00 00 00 00 00 00 00 00` | `returned` with `00 00 00 00`, the `at_end` arm. |
| `01 00 00 00 00 00 00 00 00` | `returned` with `02 00 00 00 01 00 00 00 00 00 00 00`. A complete empty field. |
| `02 00 00 00 02 41 00 00 00 00` | `returned` with `01 00 00 00`. The application reports `truncated`. |
| `03 00 00 00 02 41 00 00 00 00` | `bad_frame`. Only three bytes remain for the cursor. No invocation. |
| `00 00 00 00 01 00 00 00` | `outside_domain`. Valid arguments, false precondition. No body execution. |
| `00 00 00 00 00 00 00 00 00` | `bad_frame`. One trailing byte. |
| `ff ff ff ff` | `outside_window`. The element count exceeds the remaining seven nodes. |
| `07 00 00 00 00 00 00 00 00 00 00 00 00 00 00` | `outside_window`. Fifteen bytes exceed the outer limit. |

### Why the bounds fit

For `n` source bytes the frame uses `8 + n` bytes, `2 + n` nodes and depth at most two. The binding admits up to six source bytes. On success the field consumes one length byte, so at most five payload bytes remain. The largest result uses `4 + 4 + 4 + 5 = 17` bytes. Its nodes are the variant, record, offset, slice and five elements. The deepest path visits the variant, record, slice and an element. Input `[5, 1, 2, 3, 4, 5]` at cursor zero attains all these maxima.

Suppose an agent tries to save a byte of result storage. The checker can refute the proposed **output bound** with the same input. A caller passing capacity 16 to the original working binding can still get `short_output`. Decreasing the implementation's promised maximum to 16 breaks the plan even if that caller would have retried.

```lisp
(finding chunk_v1
  (verdict refuted)
  (path output bytes)
  (limit 16)
  (witness (src 5 1 2 3 4 5) (pos 0))
  (required 17))
```

### Finite replay

Enumerate all slices of lengths zero through six over `{0, 1, 2, 255}` and all cursor values zero through seven. For an independent oracle, compare the cursor with the length. When it is smaller, compare `cursor + 1 + src[cursor]` in exact arithmetic with the length. Check the result tag, original offset and exact payload. Decode every returned frame independently.

| Outcome with enough room | Count |
|---|---:|
| Outside the function domain | 7,279 |
| At end | 5,461 |
| Truncated | 11,831 |
| Complete | 19,117 |

Try capacities zero through 17 on each of the 43,688 frames. Expect 340,402 returns, 314,960 short destinations and 131,022 domain refusals. Fill the destination and guard bytes with `a5` before each attempt. Verify the packed return, unchanged input, untouched suffix and absence of partial writes. Include a null destination at capacity zero in native conformance tests.

Cut each frame at every position short of its length. All 597,088 such prefixes must fail decoding. Append one byte instead. A frame already at 14 bytes exceeds the window. All shorter ones get a trailing-byte error. These are finite regression checks. The size argument above covers all payload octets and cursor values.

## When a byte limit is insufficient

Expose [`contains`](recursion-examples.md#searching-a-finite-tree) at one concrete type. A second specialization needs its own binding, even if a different type has the same width.

```lisp
(boundary contains_byte_v1
  (call (of @b895612f2b5948d99b1962204f93b5cc u8))
  (transport span_0 apace_contains_byte_v1)
  (encoding values_0)
  (input (bytes 33) (nodes 15) (depth 6))
  (output (bytes 1) (nodes 1) (depth 1)))
```

A leaf has tag zero and one byte. A fork has tag one and a pair of inline children. The last byte is the search key. Compare two trees with four leaves. Let `a` be a leaf holding zero and `F` a fork. Use zero as the key.

| Tree | Frame bytes | Nodes including key | Depth | Decision |
|---|---:|---:|---:|---|
| `F(F(a,a),F(a,a))` | 33 | 15 | 6 | Return `01`. |
| `F(F(F(a,a),a),a)` | 33 | 15 | 8 | Reject at depth seven, before reading the fourth tag. |

Each fork contributes a variant and a pair. Each leaf contributes a variant and a scalar. Sharing one leaf in memory leaves the counts unchanged. Try each tree of height at most three over leaves zero and one. There are 38 trees. For the two keys expect 66 true and 10 false answers. Compare against the existing formula, which visits the children in the opposite order.

Also test the decoder by itself.

- For `(slice (array u8 0))`, seven empty elements fit a budget of eight nodes. `ff ff ff ff` also occupies just four bytes but requests 4,294,967,295 elements. Reject after the count, before allocation or iteration.
- For `bool` test all 256 bytes. Only zero and one pass. For `(option u8)` try each tag alone and with one following zero. Accept only `00` and `01 00` respectively.
- Decode a signed `i16` from `ff ff` as −1. The unsigned interpretation gives 65,535. A binding change between those types requires a new interface even though both patterns decode.

## Receiving a message on Abide

For a proposed host integration, give an ingress adapter a grant to deliver byte slices to the [two-place writer](environment-examples.md#a-partial-response-and-a-concurrent-edit). Use `values_0` with ten bytes, seven nodes and depth two. The route accepts lengths one through six. A transport adapter handles any outer framing. A client cannot name the stream or obtain the writer's `write` grant.

1. Supply `03 00 00 00 41 00 42`. Preserve all three payload bytes, including the embedded zero. Acquire a coherent copy before the sender may reuse its storage. After `enqueued`, overwrite the sender's bytes. The pending offer must still be `41 00 42`.
2. While the operation is pending, try `00 00 00 00`. It decodes as an empty slice and fails the route window. Try `03 00 00 00 41`. It fails decoding. Neither consumes the second place.
3. Deliver another valid message while the first waits. Expect `enqueued`. A third valid message gets `full`. The callback never enters the active turn. If admission closes between decoding and publication, check the grant again and return `closed` for a still-authorized sender. A stale grant gets `denied`.

A host accepting web requests can use a distinct ingress route for an application parser. Giving that parser a sequence of bytes makes the sender's payload available for application validation. Passing the boundary checks establishes no claim about its contents beyond the pinned schema and route predicate.

## Settling a foreign write

Use a model provider for the [six-byte reply](resource-examples.md#sending-six-bytes). This test binding selects one stream. `writer` and `tx` resolve to the deployed instance and slot position. The names for the transport and completion encoding refer to the fixture rules below.

```lisp
(boundary client_write_v1
  (provide writer tx (write 6))
  (transport callback_0 send_bytes_v1 write_done_v1)
  (completion progress_0 (bytes 5))
  (release before_completion))
```

```text
void send_bytes_v1(u64 ticket, readonly_byte_pointer data, u32 count)
void write_done_v1(u64 ticket, readonly_byte_pointer reply, u32 length)
```

The host invokes `send_bytes_v1` only after registering the pending write. Entry into the provider counts as submission. The provider must return control within the start phase budget. Returning from `send_bytes_v1` gives no information about progress. The provider may call `write_done_v1` before returning or later. It must stop reading the data before reporting completion. The callback's reply memory is stable only through the callback. Copy or decode it synchronously. The caller of each native routine must supply valid ranges under the [native memory obligations](foreign.md#calling-a-pure-export).

Use a host-issued ticket unique within this provider channel until all old references are retired. Never wrap into a live or stale identity. Exhaustion needs a fresh channel or another checked plan before accepting more work. A ticket alone cannot identify a trusted sender. This in-process fixture assumes a trusted library and a callback path bound to that library.

Check the origin and pending ticket first. A matching length above five stops dispatch before any payload read. These are the only successful translations of a matching notification.

| Native payload | Meaning |
|---|---|
| `00` followed by exactly one little-endian `u32` | `advanced` by that many bytes, from one through the actual offer length. |
| `01` alone | `blocked` with zero progress. Require fresh readiness. |
| `02` alone | `closed` with zero progress. |

The host can deny dispatch before submission. The provider cannot send a denial afterward. An adapter translating a signed native count must classify errors and check the entire count first. Narrowing 4,294,967,297 to one would turn a broken report into apparent progress.

Submit six with a six-byte quota. Have the provider report three inline, then repeat the notification. Expect one settlement and one scheduled resume. Resume only after the start phase releases the instance. Commit cursor three. Transfer at the settled boundary. The new generation offers the remaining three and holds three quota bytes.

- Deliver a late old-generation notification with arbitrary bytes. Ignore it. The current operation remains pending.
- On a fresh copy of the pending state, deliver `00 04 00 00 00` on the current channel. Four fits the slot limit but exceeds the actual offer of three. Stop dispatch. Preserve the committed cursor, three spent bytes, the three-byte hold and the pending backing for reconciliation. Neither resume nor retry. A later ordinary notification cannot lift this stop.
- On another copy, deliver `00 03 00 00 00`. Commit once, finish the item and release backing when its last use ends. The quota has six spent and zero held. This test assumes the provider reported actual progress faithfully.

For each offer length one through six try every first byte alone, then followed by each four-byte count from zero through seven and `ff ff ff ff`. Of 15,360 matching notifications, accept 21 advances, six blocked and six closed. Quarantine the remaining 15,327. Repeat with a stale identity before the matching notification and with another notification after it. Neither extra event may change settlement, spending or the number of resumes.

## Changes that need separate evidence

| Proposal | Expected result |
|---|---|
| Replace the copy with a pointer into a sender's reusable buffer | Missing lifetime evidence. Reuse after admission supplies a counterexample. Keep the copy or establish an enforceable lease. |
| Replace a provider with one using the same symbol but a different count width | Reject the unresolved native signature mismatch before dispatch. |
| Reorder `at_end` and `truncated` | Existing byte tags change meaning. Follow the source and foreign interface migration rules. |
| Add a native search that returns true for every input | A valid boolean still fails the reference computation. Use one leaf zero and key one. |
| Change only private frame layout | Recheck the adapter, placement and target evidence. Keep the same public vectors and independent source proofs. |
| Change the stream provider to retain bytes after completion | The original release rule no longer holds. Select a compatible provider or specify a separate release event and account for it. |

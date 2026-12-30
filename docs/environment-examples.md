# Apace 0 · Execution environment and ownership cases

Design fixtures for [execution environments](environments.md) and [dynamic ownership](dynamic-ownership.md). Use model adapters. The Abide deployment is a proposed use of the language. These programs need the general reader, evaluator and checker.

## One reply builder

Produce a byte sequence followed by LF if the whole line fits. A refusal yields `none`. The limit is supplied by the caller. The private helper returns the same owner even on failure.

```lisp
(apace 0)

(fn @019ff3bfc9b54867889b5bf6d9eddd68
  (label end_line)
  (export)
  (contract
    (in (dst (vector u8)))
    (out (pair (same dst) bool))
    (require true)
    (ensure
      (let ok (second result)
        (and (eq ok (gt (limit dst) (len dst)))
          (and (eq (len (first result)) (sum (len dst) (if ok 1 0)))
            (and
              (all (i (range (len dst)))
                (eq (load (first result) i) (load dst i)))
              (implies ok (eq (load (first result) (len dst)) 10))))))))
  (body (push dst 10)))

(fn @1cf7d5cbcbf445069fa320e77b97d530
  (label build_line)
  (export build_line)
  (contract
    (in (text (slice u8)) (room u32))
    (out (option (slice u8)))
    (require true)
    (ensure
      (match result
        (none (le room (len text)))
        ((some line)
          (and (gt room (len text))
            (and (eq (len line) (sum (len text) 1))
              (and (eq (at line (len text)) 10)
                (eq (slice line (u32 0) (len text)) text))))))))
  (body
    (use finish_line @019ff3bfc9b54867889b5bf6d9eddd68)
    (unpack (draft copied) (extend (vector u8 room) text)
      (if copied
        (unpack (line fits) (call finish_line draft)
          (if fits
            (some (freeze line))
            (discard line none)))
        (discard draft none)))))
```

Each guarantee checks the result length before indexing. Try a hypothetical empty successful result for input `[65]` and room 2. The public guarantee must return false without a fault. For the helper, try replacing a nonempty prefix with an empty one while claiming success. The length test protects the entire `all`. A false first comparison inside `all` would give no such protection.

| Text | Room | Answer | Last operation on the owner |
|---|---:|---|---|
| `[]` | 0 | `none` | Empty extension succeeds. Push refuses. Discard the returned owner. |
| `[]` | 1 | `some [10]` | Freeze a one-byte line. |
| `[65, 66]` | 1 | `none` | Extension refuses without appending a prefix. Discard the empty owner. |
| `[65, 66]` | 2 | `none` | Push refuses. Discard the two-byte owner. |
| `[65, 66]` | 3 | `some [65, 66, 10]` | Freeze the exact fit. |
| `[255, 0]` | 6 | `some [255, 0, 10]` | Freeze only the initialized prefix. |

For a finite check, enumerate every string of length zero through six over `{0, 10, 255}` and every room from zero through six. Use an independent oracle that compares the input length with the room and appends one byte only on a strict inequality. Expect 543 lines and 7,108 refusals in 7,651 calls. Check the original input after each call. Separately, a vector with length and limit both 4,294,967,295 must refuse a push without first computing a machine-word sum.

For the general argument, let `L` be the input length and `N` the room. If `L > N`, the extension refuses and the function discards an empty owner. If `L = N`, the copy fits exactly and the push refuses. If `L < N`, the helper preserves the prefix and writes LF at position `L`. Only this branch needs a successor length, and `L + 1 ≤ N` proves it representable. Freezing publishes exactly those `L + 1` bytes.

## Two ways to run it

The following are deployment fragments for the same snapshot. Names such as `controller` stand for pinned target or provider descriptions. Real build records also include their versions and evidence. The fragments specify a test window for two callers. The pure function still has to meet its contract outside that window.

```lisp
(environment fixed
  (entry @1cf7d5cbcbf445069fa320e77b97d530)
  (target controller)
  (host freestanding)
  (storage caller)
  (inputs (max_length text 6) (max_value room 6))
  (output_bytes 6)
  (slots))

(environment service
  (entry @1cf7d5cbcbf445069fa320e77b97d530)
  (target server)
  (host abide)
  (storage pool)
  (inputs (max_length text 6) (max_value room 6))
  (output_bytes 6)
  (slots))
```

`output_bytes` counts payload only. Both plans need separate representation for the option tag, length and any scratch. Both validate the input window before calling this specialization. A call with room 7 requires another plan or an admission decision. Clamping to 6 would change the admitted input.

**Controller.** Give the caller six disjoint destination bytes with a lifetime covering use of the result. The implementation can build directly there and publish only the live range on success. The workspace is private until publication. If the adapter promises unchanged output storage on refusal, prove that separately, for example by checking the final size before the first store. The caller must finish observing a published result before reusing its storage.

Consider a four-byte input and room 6. A pool that relocates a four-byte block into an eight-byte block on the push needs 12 payload bytes during the copy. With eight bytes available for this work, the direct plan fits and this relocation plan fails. Both must produce a five-byte line when admitted. Returning `none` would violate the contract.

**Web service.** A response producer on Abide uses the same function for a plain-text response body. Another entry has a `post` slot for a writer. Only the writer has the `write` slot for that client's stream. Transport framing belongs to the adapter. A successful construction grants no right to send. Selecting only `build_line` must work without networking, a scheduler or an implicit heap on either target.

## A partial response and a concurrent edit

Give the writer two inbox places for immutable byte slices, a write limit of six and one completion place outside the inbox. Establish that all senders offer lines of length one through six. Each accepted head retains its own line. The committed state is the next byte position.

The writer offers the nonempty suffix at that position. Its resume returns the line length, new position and status. Commit resets the position and completes at the end, retains the position and returns `again` for a partial advance or `blocked`, and returns `fail` with the position intact on `closed` or `denied`. The host enforces the readiness wait for `blocked`. Follow the [partial-write rules](effect-examples.md#sending-a-partial-reply) for every reply.

1. Build `ok=12` with room 6. Post the resulting `ok=12\n`. The writer offers all six bytes. Keep the operation pending.
2. In the producer, keep the old slice `prior`. Evaluate `(freeze (store (edit prior (u32 6)) 4 51))` to obtain `ok=13\n`. Post it to the second place. Both `prior` and the pending request must still contain `ok=12\n`. A third post gets `full` even though the writer released its worker.
3. Request a handover while the write is pending. Close admission and pause new starts. Settle with three bytes accepted. A duplicate notification must have no effect. Commit cursor 3. Only now can both lines, their order, the claim on the head, cursor and binding duties transfer together. Rebind the stream and invalidate the old generation before starting the new one.
4. The new writer offers exactly `12\n`. A `blocked` reply leaves cursor 3. After readiness, offer `12\n` again. Accept all three bytes, then deliver the second line. The accepted prefixes concatenate to `ok=12\nok=13\n`. An in-place edit of the first backing block would have corrupted the first response.

To vary the trace, choose independently which of the five internal byte boundaries in each line end a successful write. This gives 32 partitions per line and 1,024 pairs. Insert a `blocked` attempt and readiness before each advance. For each pair, try one handover during each possible advancing submission, one run per position. Deliver duplicate completions and a late notification from the old generation. Across the 7,168 runs, check the exact suffix on every attempt, the combined bytes, empty final queue and the bound below. Test `closed`, `denied` and an operation that never settles separately. The finite runs establish no eventual delivery guarantee.

### A bound that can be checked by hand

Consider just the writer's payload pool. Each admitted message gets a private eight-byte block. Serialize admission and copy into that block before publishing the envelope. A pending write pins the head block. Headers, completion metadata, worker frames, producer storage and the adapter's own memory are separately budgeted. No transfer between these pools is implicit.

| Point | Payload backing still live | Bytes |
|---|---|---:|
| First write pending | Head, also pinned by the request | 8 |
| Second line admitted | Head and queued line | 16 |
| Partial progress committed | Both lines, including the sent prefix | 16 |
| First line complete with no remaining references | Second line | 8 |
| Second line complete | None | 0 |

Two blocks suffice for this policy. A new adapter that retains its own third eight-byte block from the same pool during submission needs 24 bytes at the peak. It cannot silently reduce the inbox to one place. A handover that copies both lines before releasing either old block needs 32 bytes across the two generations or a checked transfer of the existing blocks. A failed handover leaves the old owner able to resume.

For a retention counterexample, send a one-byte slice of a 4,096-byte allocation. A sharing implementation must keep the entire allocation live. Under the two-block plan, copy the byte into receiver storage while the producer still holds the source or reject the sharing plan. Repeat with successively larger backing allocations and constant visible length. A bound on visible lengths alone cannot justify that optimization.

## Failure and change cases

| Change or operation | Expected decision |
|---|---|
| Try `(push v (load v 0))` | Reject the read after the move. Bind the element first. |
| Borrow an empty range and freeze its owner inside the borrow | Reject the move even with zero elements. |
| Replace the helper's refused owner with an equal fresh vector | Reject the changed identity before comparing contents. |
| Extend `[1, 2]` with `[3, 4]` at limit 3 | Return `[1, 2]` and false. A partial append violates the contract. |
| Push `(div 1 0)` into a full byte vector | Fault while evaluating the operand. A refusal cannot hide it. |
| Truncate `[1, 2]` to one element and read index 1 | Fault. A subsequent successful push of 9 on a fresh run exposes `[1, 9]`. |
| Save a view or vector in a resume argument | Reject the escape. Freezing the owner before issuing the request gives an ordinary value. |
| Change the fit test to leave one spare byte | Reject exact preservation on `[65, 66]` with room 3. |
| Keep all answers, but increase peak storage beyond the reservation | Preserve the source result. Reject that deployment if the excess is established. |
| Remove the stream provider, or supply only a stale generation | The writer lacks a build provider or a live binding respectively. The pure builder still works. |
| Change only the target's alignment | Recheck placement and peak native storage. Reuse source reasoning independent of layout. |

# Apace 0 · Effect cases

These fixtures exercise [capabilities and effects](effects.md) with model adapters. Each source file uses the proposed `effects` extension. The checker can evaluate both files without opening a socket or reading a file.

## Sending a partial reply

The service owns one output stream. The host retains a six-byte reply and a cursor counting bytes already accepted by that stream. Run one turn to offer the remaining suffix. At the end, return `idle` without contacting the adapter.

```lisp
(apace 0)

(fn @be1846a3ca87418fb34ed07cef5ed514
  (label flush_reply)
  (export flush_reply)
  (contract
    (in (line (array u8 6)) (sent u32))
    (out (pair u32 write_status))
    (effects (tx (write 6)))
    (require (le sent (u32 6)))
    (ensure
      (if (eq sent (u32 6))
        (and (quiet) (eq result (pair sent idle)))
        (and (requested tx (write line sent (sub (u32 6) sent)))
          (and (eq (first result) (sum sent (progress reply)))
            (eq (second result) (status reply)))))))
  (body
    (use advance @70a3d476cf704d909f3546336d13a7cb)
    (if (eq sent (u32 6))
      (done (pair sent idle))
      (issue tx (write line sent (sub (u32 6) sent))
        (resume advance sent)))))

(fn @70a3d476cf704d909f3546336d13a7cb
  (label advance_reply)
  (export)
  (contract
    (in (before u32) (answer write_reply))
    (out (pair u32 write_status))
    (require (le (sum before (progress answer)) (u32 6)))
    (ensure
      (and (eq (first result) (sum before (progress answer)))
        (eq (second result) (status answer)))))
  (body
    (pair (add before (progress answer)) (status answer))))
```

The contract names the exact request and describes the result for every reply. A short write advances by the accepted count. The bound on that count establishes the resume function's precondition. The helper receives only the saved cursor and the answer. It has no stream authority.

Use `[52, 49, 61, 49, 50, 10]` for `41=12\n`. Each row starts independently. The last byte is a newline.

| Cursor | Bytes offered | Adapter answer | Required result |
|---|---|---|---|
| 0 | `41=12\n` | Accepted 3 | `(3, advanced)` |
| 3 | `12\n` | Accepted 1 | `(4, advanced)` |
| 3 | `12\n` | Blocked | `(3, blocked)` |
| 3 | `12\n` | Closed | `(3, closed)` |
| 3 | `12\n` | Denied before submission | `(3, denied)` |
| 3 | `12\n` | Completion unresolved | Pending. No cursor update or second request. |
| 3 | `12\n` | Claims 4 accepted | Protocol violation. Stop using the stream. |
| 6 | Nothing | No adapter call | `(6, idle)` |
| 7 | Nothing | No adapter call | `outside_domain` |

For a fixed line, enumerate cursors 0 through 5. At each cursor test every positive progress count through the available length and the three zero-progress replies. Include the silent case at 6. That gives 40 completed cases. Then run all 32 ways to partition six bytes into positive writes. Insert a blocked attempt before any write. The concatenation of **accepted prefixes** must equal the original line exactly once in each successful run.

## Reading a source byte

The host binds a window of 4,096 addressable positions to the compiler's input. The input may end earlier. This turn advances the cursor only when it obtains a byte. It returns the actual answer so a tokenizer can distinguish end of input, failed access and denial.

```lisp
(apace 0)

(fn @af28770f038948cbb4a6938bbc200656
  (label next_source_byte)
  (export next_source_byte)
  (contract
    (in (pos u32))
    (out (pair u32 read_reply))
    (effects (source (read_at 4096)))
    (require (gt (u32 4096) pos))
    (ensure
      (and (requested source (read_at pos))
        (eq result
          (pair (if (eq (status reply) data) (add pos (u32 1)) pos)
            reply)))))
  (body
    (use advance @0288a398476c4e45af614f3fd7487bac)
    (issue source (read_at pos)
      (resume advance pos))))

(fn @0288a398476c4e45af614f3fd7487bac
  (label advance_source)
  (export)
  (contract
    (in (before u32) (answer read_reply))
    (out (pair u32 read_reply))
    (require (gt (u32 4096) before))
    (ensure
      (and (eq (second result) answer)
        (eq (first result)
          (if (eq (status answer) data) (sum before 1) (sum before 0))))))
  (body
    (if (eq (status answer) data)
      (pair (add before (u32 1)) answer)
      (pair before answer))))
```

Test all 256 data bytes, `end`, `failed` and `denied` at every position. At offset 4,095 a data byte advances the cursor to 4,096. The next invocation is outside the domain. End of input is a different outcome. It can occur inside the window, even at offset zero.

Give a tokenizer the payloads 50, 53 and 53 from three successive turns. The [pure byte reader](execution-examples.md#reading-a-decimal-byte) can now parse `255`. That reader still needs no file capability. For reproducible builds the host must pin the source contents or supply a fixed input transcript. A read grant by itself cannot establish that property.

## Passing only the reply slot

Suppose a service can write to a client and a separate audit stream. It can forward a turn to `flush_reply` with just the client slot. These fragments show the caller's effect declaration and body. Assume the same inputs and output as `flush_reply`.

```lisp
(effects (client (write 64)) (audit (write 64)))

(body
  (use emit @be1846a3ca87418fb34ed07cef5ed514)
  (forward emit (client) line sent))
```

The helper can offer at most six bytes on `client`. It has no way to name `audit`. Check the caller's postcondition by replacing the helper's `tx` with `client`. Changing the mapping to `(audit)` passes the limit check and violates a promise to send only to the client. This catches a wrong destination even when the payload and returned progress are identical.

## Changing the write size

Suppose an implementation replaces the suffix write with one byte per turn. Both versions can eventually send the same reply. On input `sent = 3` the first request already differs. A replay must stop before it feeds the old answer to the candidate.

```lisp
(finding request_changed
  (target flush_reply)
  (slot tx)
  (input_cursor 3)
  (before (write 49 50 10))
  (after (write 49)))
```

For a preservation task, reject this change. The original operation could accept three bytes in one turn. The new one cannot. Even a reply accepting one byte on both sides would have hidden this difference if we compared only the returned cursor and status.

If the user explicitly requests one byte per turn, the issuer can record this case on the protected function.

```lisp
(replace_turn flush_reply
  (when (gt (u32 5) sent))
  (request tx (write line sent (u32 1)))
  (expect (pair (add sent (progress reply)) (status reply))))
```

The selection covers cursors 0 through 4. At 5 the original request already has one byte. At 6 the turn must remain silent. Update the implementation and its contract together. Keep the original slot limit and require the specified one-byte request throughout the selection. An implementation offering two bytes now fails even though the host could accept them.

## Replacing the service

Continue the [partial reply case](change-examples.md#an-accepted-change-can-still-be-unsafe-to-activate). Request 41 has added 5 to a total of 7. Request 42 was accepted under the old rule and is waiting to add 2. The new rule doubles future additions.

1. The old owner offers `41=12\n`. While the outcome is pending, a replacement may be prepared. Refuse activation and any second submission on that stream.
2. The adapter confirms three bytes. Run the original resume function once and commit cursor 3. Replaying that notification must leave the cursor at 3.
3. Transfer the stream, total 12, reply bytes, cursor 3 and the resolved obligation for request 42 together. Invalidate the old writer. A stale callback cannot complete a new request on the same stream.
4. The new owner first offers `12\n`. Finish that suffix before processing 42. Applying the saved delta produces `42=14\n`. A new request 43 adding 2 produces `43=18\n`.

The [native writer test](../apps/author/tests/effects.draft) exercises this stream with a blocking pipe and a nonblocking pipe. The [live host](../apps/author/live/readme.md#reload-a-writer) resolves request 42 at admission, so it transfers a total of 14 and the exact queued reply.

The observable stream is `41=12\n42=14\n43=18\n`. A migration that stores only the running total loses the reply cursor. A migration that stores only the raw input for 42 risks reinterpreting it as an addition of 4. Reject both.

For each of the 32 partitions of the first reply, independently insert zero or one blocked attempt before each successful write. This gives 486 schedules. Try a single transfer before the first attempt and after each settled attempt, for 3,645 cases. A transfer after `blocked` must preserve the wait for readiness. Also try to switch while each attempt is pending and deliver each completion twice. No pending transfer may succeed and no duplicate may advance the cursor.

These cases assume a working stream and a running host. For a native implementation, compare the sequence of requests and results with the model, then measure dispatch overhead and retained bytes separately from time waiting for the adapter.

## Authority and failure cases

| Candidate or event | Required decision |
|---|---|
| A pure helper calls `flush_reply` | Reject the effectful call, including in an unreachable branch. |
| A turn forwards its six-byte write slot to a helper requiring eight | Reject the mapping before dispatch. |
| A helper adds logging through a second stream | Recheck callers and the protected interface. No usable log slot follows from the existing reply slot. |
| The implementation sends the right bytes to a different slot | Reject the changed request even if both returned counts agree. |
| Bind two exclusive slots to aliases of one writer | Refuse activation. |
| A grant is revoked between preparation and submission | Return `denied` with zero progress. Do not contact the stream. |
| The same grant is revoked after submission | Prohibit new submissions. Keep the old operation until its outcome is known. |
| A timeout expires after the stream may have accepted bytes | Stay pending. A retry could duplicate bytes. |
| An adapter reports zero with `advanced` | Treat it as a protocol violation. |
| A candidate advances by the requested count | Reject on a short write. At cursor 3, accepting 1 must produce 4. |
| A proof covers only successful writes | Report `unknown` for outstanding claims about the other outcomes. |
| An agent tests a candidate in Vibe mode | Run the model adapter. The draft acquires no live grants. |

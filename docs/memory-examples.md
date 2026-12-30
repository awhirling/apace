# Apace 0 · Memory cases

These fixtures exercise the [memory rules](memory.md). The first file contains a private writer and a bounded allocator. The second example reuses the writer inside the existing byte emitter.

## Two live allocations

Allocate two nonempty ranges from the front of an eight-byte pool. Mark the first byte of each allocation with 17 and 34 respectively, then return the storage. If either request fails, return the original storage and `false`. No other byte may change.

The allocator chooses the placement and failure policy. The language enforces disjointness even if the writer is replaced. The writer can observe only the range it receives.

```lisp
(apace 0)

(fn @7941e7b30c11426d876f00842a17cbcd
  (label mark_first)
  (export)
  (contract
    (in (dst buffer) (byte u8))
    (out (same dst))
    (require (gt (len dst) (u32 0)))
    (ensure
      (all (i (range (len dst)))
        (eq (load result i)
          (if (eq i (u32 0)) byte (load dst i))))))
  (body
    (store dst 0 byte)))

(fn @1ef76cdde27b46cab132ca6e08c004e9
  (label reserve_two)
  (export reserve_two)
  (contract
    (in (storage (array u8 8)) (a u32) (b u32))
    (out (pair (array u8 8) bool))
    (require true)
    (ensure
      (let fits
        (and (gt a (u32 0))
          (and (gt b (u32 0)) (le (sum a b) 8)))
        (and (eq (second result) fits)
          (all (i (range (u32 8)))
            (eq (at (first result) i)
              (if (and fits (eq i (u32 0)))
                17
                (if (and fits (eq i a)) 34 (at storage i)))))))))
  (body
    (use mark @7941e7b30c11426d876f00842a17cbcd)
    (region (pool storage)
      (if (and (gt a (u32 0)) (le a (len pool)))
        (split (left tail) pool a
          (if (and (gt b (u32 0)) (le b (len tail)))
            (split (right spare) tail b
              (let x (call mark left 17)
                (let y (call mark right 34)
                  (pair (join x (join y spare)) true))))
            (pair (join left tail) false)))
        (pair pool false)))))
```

The specification tests an exact mathematical sum. The allocator compares each request with the space still available, so even two maximum `u32` requests cannot overflow a machine addition.

Start with `[10, 11, 12, 13, 14, 15, 16, 17]`. For `a = 3` and `b = 5`, the first split leaves `[0, 3)` and `[3, 8)`. The second divides the tail into `[3, 8)` and the empty range `[8, 8)`. Both calls store at local index zero. Their writes land at pool positions 0 and 3, producing `[17, 11, 12, 34, 14, 15, 16, 17]`. Even the empty owner participates in the join.

| Requests | Required outcome |
|---|---|
| 1 and 1 | Success. Mark positions 0 and 1. Preserve all six spare bytes. |
| 3 and 6 | The first split succeeds. Rejoin the two children and return unchanged storage with `false`. |
| 8 and 1 | The empty tail cannot satisfy the second request. Neither writer runs. |
| 0 and 2, or 2 and 0 | Reject the reservation as an ordinary failure. Empty ranges remain legal for `split` itself. |
| 4,294,967,295 and 1 | The first request fails before any cut. |

For a fixed capacity of eight, requests 0 through 8 cover every possible cut. All larger sizes fail the corresponding fit test. Include 9 and the maximum `u32` as representatives. Exactly 28 ordered pairs of positive sizes fit. Check all eight positions, the success flag and the unchanged input for each case.

**A useful mutation.** Move the first write ahead of the second fit test and rejoin its successor on failure. The ownership check still passes. For 3 and 6 the first byte becomes 17 instead of staying 10. The postcondition must reject that change. Rejoining an owner never undoes a write.

## Reusing an output buffer

Keep the ID, export and contract of [`append_byte`](execution-examples.md#appending-an-output-byte). With the private writer above in the snapshot, this is a complete replacement for its body.

```lisp
(body
  (use mark @7941e7b30c11426d876f00842a17cbcd)
  (if (eq used 3)
    none
    (some
      (region (outbuf storage)
        (split (prefix remaining) outbuf used
          (split (slot spare) remaining 1
            (let changed (call mark slot byte)
              (pair (join prefix (join changed spare)) (add used 1)))))))))
```

The full-buffer path returns before opening the region. Otherwise `used < 3` proves the second cut fits. The writer receives exactly one byte. The prefix and spare capacity are both inaccessible to it. The contract only has to establish the new value of the selected byte at this call. Joining the parts gives exactly the array produced by the original `put`.

With `[10, 20, 30]` and `used = 1`, the writer sees `[20]`. An attempted store at local index 1 must fault even though the backing array contains another byte. Test that the caller still observes `[10, 20, 30]` through the original binding after a successful append of 99 produces `[10, 99, 30]`.

The public function remains valid if a caller keeps reading the old array. In that case the backend may need a copy. For repeated writes, open one region around the loop and carry the owner across iterations. Here is a complete expression for clearing a buffer before reuse.

```lisp
(region (buf input)
  (let count (len buf)
    (let cleared
      (fold (dst buf) (i (range count))
        (store dst i 0))
      (pair cleared count))))
```

After `i` steps, positions below `i` are zero and all other positions retain their entry values. The empty case returns an empty array and zero. The original name `buf` is moved into the fold, so obtain the length first.

For a native performance test, use a 4,096-byte buffer and count copies separately from the required stores. Test freshly initialized scratch space, an input at its last use and an input whose old bytes a caller later reads. Include a run with many updates in one region. Require no per-iteration allocation or whole-buffer copy in that loop. Verify results against the immutable interpretation even when a budget is met.

## Ownership diagnostics

For the [header copy](memory.md#dividing-exclusive-access), the conflicting operation is the join inside the borrow. A compact finding can give the author both uses and a local repair.

```lisp
(finding active_read
  (owner header)
  (loan tag)
  (attempt join)
  (available_after borrow))
```

The agent can shorten the loan and retry without changing the task. A different failure occurs when a borrowed byte lies outside the view. If the view starts at 2 and has length 2, local index 2 faults even when the enclosing buffer has eight bytes. Report both the local index and the view length.

| Candidate | Required decision |
|---|---|
| Read through two overlapping views of one owner | Allow both reads. Keep the owner frozen until both loans end. |
| Write to the sibling of a borrowed range | Allow it. Require the loan to end before joining the siblings. |
| `(pair dst dst)`, or a second use of `dst` after `store` | Reject the second move or stale access. |
| Join two empty children in reverse order | Reject even when the byte sequences are equal. |
| Join adjacent pieces from different splits or different regions | Reject the mismatched identities. |
| Return the other buffer from a helper promising `(same dst)` | Reject even if the two buffers have identical bytes and lengths. |
| Return a view from a borrow, retain it in a pair or put it in an array | Reject the escape. |
| A failure arm drops an owner, or a loop returns only the left child on `stop` | Reject the incomplete path, even if a test never takes it. |
| Move a borrowed owner into a private writer | Reject at the call. A passing postcondition cannot restore the missing permission. |
| Request a view of length zero at the end | Allow it. Reject any executed load through it. |
| Request a view starting at 2 with count 4,294,967,295 in eight bytes | Fault without computing a wrapping end offset. |

## Rechecking a change

Suppose a private helper changes its input from a read-only view to an owned buffer and returns that owner. Recheck every caller, including a caller added after the edit began. A caller retaining another view cannot transfer ownership until that loan ends. A caller that only has a view cannot manufacture an owner. Reject a change that leaves either call invalid.

If only the writer's algorithm changes, reuse caller reasoning that depended solely on its unchanged contract. Check the new body and rebuild any affected inlined code or storage estimates. The [task rules](changes.md#scope-and-intent) still determine which parts the agent may edit.

# Apace 0 · Memory semantics

Design draft extending the [execution rules](execution.md). The [worked cases](memory-examples.md) use a small allocator and Apace's byte emitter.

**Give each writable byte one owner. Let that owner lend reads, divide the storage or pass it on.** A function that needs only the first byte can receive just that byte's range. The checker can establish what the function cannot touch from the call alone.

Keep ordinary values immutable. A region gives an implementation a place to reuse storage while the whole computation remains a function of its inputs. Start with initialized byte buffers and bounded lifetimes. [Parallel expressions](concurrency.md#parallel-expressions) can share reads or work on disjoint owners.

This page uses the byte case throughout. For [typed storage](types.md#slices-and-typed-storage), apply these rules to elements of `T`. A `(buffer T)` owns elements, a `(view T)` borrows them and a `(slice T)` is an ordinary value. Bounds and the contents compared in contracts use elements. Native storage budgets still count bytes.

## Opening and closing a region

```lisp
(region (buf input)
  (let updated (store buf 0 99)
    (pair updated true)))
```

Here `input` is a nonempty `(array u8 N)`. The result is a pair containing the updated array and `true`. Reading `input` again still returns the original bytes.

1. Evaluate the initializer once. Create a fresh logical region of exactly `N` bytes with those contents. Bind `buf` to the sole owner of the whole range `[0, N)`. An initializer such as `(fill u8 4096 0)` requests zeroed scratch space.
2. Evaluate the body. It must return a pair containing the restored whole owner of **this** region and an ordinary value. Every loan from this region must have ended and every split of it must have been rejoined.
3. Consume the owner, turn the final bytes into an ordinary array of the original type and return the pair. The region ends here. A caller interested only in the second component can discard the array.

This defines a pure reference implementation using immutable byte sequences. A native implementation can initialize storage directly, reuse a dead input or copy a live input. It must preserve other observations, including reads through an outer binding. Opening two regions from one array gives independent results.

Every byte is initialized before it becomes readable. Splitting or rejoining storage preserves its contents. Reuse within a region can expose earlier bytes to its owner. A policy promising freshly zeroed allocations must actually establish that property.

## Three ways to use bytes

| Form | What it permits | Lifetime |
|---|---|---|
| `(array u8 N)` | Read, copy, compare, derive a new value with `put` | Ordinary value |
| `buffer` | Read, write, split, join or transfer exclusive access to a range | Until moved or the region closes |
| `view` | Read a bounded range and lend narrower reads | Until its enclosing borrow or private call ends |

An owner is **linear**. Each path must pass it on exactly once. Moving it binds the same range to a new name and ends use of the old name. A write consumes the old owner and produces its successor. Observations such as `len` and `load` only read. Views can be shared while their loan is active.

The checker gives each owner a local identity derived from its region and split history. This identity is unavailable to the program. It cannot be constructed from a number, compared, serialized or used to look up storage. An offset alone grants no access. `eq` accepts only ordinary values in executable code. Compare individual bytes with `load` when needed.

### Reads and writes

| Form | Rule |
|---|---|
| `(len src)` | Return the byte count as `u32`. |
| `(load src i)` | Read one `u8` at relative index `i`. |
| `(store buf i byte)` | Move `buf`, evaluate the index and byte, then produce the same range with exactly that byte updated. |
| `(borrow (v src start count) body)` | Bind `v` to a read-only view of the selected range for the duration of `body`. |

`src` names a buffer, view or byte array. Reserve a read of the source while evaluating the remaining operands of `load` or `borrow`. A borrow keeps that read active until its body returns, even after the last mention of `v`. Multiple readers may overlap. While a buffer is lent, it can still be read but cannot be moved, written, split or joined. This freezes the **whole owner**. Split first if another range needs to remain writable. A read from an ordinary array leaves that value freely usable.

Evaluate operands in [source order](execution.md#expressions-and-order). To update a byte from its previous value, bind the read before moving the buffer. In `(store buf 0 (load buf 1))` the last operand uses a moved name. A checker can suggest `(let x (load buf 1) (store buf 0 x))`.

Interpret unsigned indexes and counts by their numeric values. For length `L`, a byte access requires `i < L`. A range requires `start ≤ L` followed by `count ≤ L − start`. Check in that order so the test itself cannot overflow. An empty view at the end is valid and has no readable byte. A subview is relative to its immediate parent. An out-of-bounds operation is an [execution fault](execution.md#what-a-call-means).

### Dividing exclusive access

```lisp
(split (header payload) buf 4
  (borrow (tag header 0 1)
    (let changed (store payload 0 (load tag 0))
      (join header changed))))
```

This attempted copy is **invalid**. The join would move `header` while `tag` is live. Return the modified sibling from the borrow and join after the read ends.

```lisp
(split (header payload) buf 4
  (let changed
    (borrow (tag header 0 1)
      (store payload 0 (load tag 0)))
    (join header changed)))
```

For a buffer of length at least five, this copies byte 0 to byte 4. The checker sees that the write cannot affect the borrowed header.

`split` moves the parent, evaluates the cut `k` and requires `k ≤ L`. It binds owners of `[0, k)` and `[k, L)` in its body. Both children use local indexes starting at zero. They carry distinct left and right identities even when one is empty. The child identities must be discharged before leaving the split.

`join` consumes the current left and right children of **one split**, in order, and restores its parent with their current contents. Rejoin nested splits from the inside out. Equal lengths, equal bytes or apparent adjacency cannot justify a join. To edit a middle range, split twice and pass only the middle owner to the writer.

The conservation rule is small enough to check locally. At creation the root covers the region. A split replaces one range with two disjoint ranges covering it. A write or move preserves that range. A loan temporarily removes write access. A join reverses a split. No other operation can create an owner of existing storage.

## Checking a body

Track the available owners, their split identities and active loans alongside the local value types. These are derived facts in the [program graph](graph.md#what-lives-in-the-graph). No lifetime names or persistent IDs for borrows are required in source.

- **Bindings.** A use in an owning position moves the value. A pair containing an owner is itself linear. `(unpack (x y) pair_expr body)` evaluates the pair once and binds both components together. Reject `first` or `second` on a linear pair in executable code. They would discard the other component.
- **Parallel arms.** Partition the owners needed by `par` before either arm begins. An owner moved in one arm is unavailable in the other. The [parallel allocator](concurrency-examples.md#parallel-allocation-work) rejoins its two owners after both calls finish.
- **Branches.** Check every arm from the same state after the condition or matched expression. At a common continuation, require the same remaining owners and loans and the same owner identities in corresponding result positions. Contents may differ. Apply this rule to the skipped path of `and` and `or` too.
- **Loops.** Carry changing owners in the loop state. Every `next` must restore the incoming ownership shape. Every `stop` and `finish` must deliver the agreed result shape. Check the empty path too. An outer owner cannot be consumed afresh on each iteration. Loans opened in a step end before the next iteration. An enclosing loan may cover the loop.
- **Scope.** New local owners must be passed out in the result or consumed by their enclosing operation. A borrow result cannot carry its view. Only ordinary values go into arrays and options in this subset. Views can only be bound by a borrow or received as private parameters.

Check ownership structurally even in an unreachable arm. A duplicate move, escaping loan or unmatched child is a static error. A valid use of an owner may still require proof that an index fits. Return `unknown` if that evidence is missing. A definite violation goes to the agent with the conflicting paths and the operation that moved or lent the range.

## Private calls and contracts

Exports still accept and return ordinary values. Private functions can also take individual `view` or `buffer` parameters. Pass a view for a call-scoped read. A buffer argument moves to the callee. The caller establishes that each buffer is disjoint from every other buffer and every view passed to the call. Views may overlap each other.

Each buffer input must appear exactly once in the output type as `(same input_name)`, alone or in a pair. Only incoming owners can appear in the result. Each buffer returns with its original extent. The contents may change as specified. A failure result must carry the owner back too.

```lisp
(in (dst buffer) (source view))
(out (pair (same dst) bool))
```

Here the boolean can report whether a copy fit. If failure must leave `dst` unchanged, say so in `ensure`. Returning ownership alone makes no such promise. A caller can use the returned owner without inspecting the callee's body.

In specifications, input names describe the bytes at entry. Result positions describe the bytes at return. Permit `len` and `load` on these logical sequences, including projections from `result`. They create no loans and require the same bounds as executable reads. Specifications can observe storage only through those operations. A checker may use symbolic entry values without requiring a runtime copy.

For [change checking](changes.md#what-preservation-means), include ownership modes and the mapping from result positions to input positions in the signature. Compare a protected helper on the lengths and byte contents of its legal inputs. Each returned buffer ranges over all byte sequences of the corresponding input length. Check ownership separately from these comparisons. Swapping two owners is invalid even when their bytes happen to match.

## Allocation and native storage

Allocation policy belongs in Apace. A bounded allocator can keep the unused tail, test a request against its length and split off a nonoverlapping prefix. A full pool is an ordinary result. The [allocator example](memory-examples.md#two-live-allocations) shows an exact fit and how to return the original storage when a second request fails.

The initial allocator supports nested lifetimes. Closing a region reclaims all of its temporary storage. There is no implicit global allocator, required garbage collector or hidden growth of an exhausted pool.

The [dynamic ownership extension](dynamic-ownership.md) adds a growable vector with one writer and a runtime element limit. Freeze it to keep an immutable sequence beyond the call. The [execution environment](environments.md#accounting-for-memory) accounts for backing storage until the last observer releases it.

For the first backend, plan storage from fixed array sizes, live ranges, bounded loops and the acyclic call graph. A buffer or view can lower to a base and length. Moves can pass those two values, a split can adjust them and a join can restore the parent. The checker can erase the identities. Preserve bytes still observable through any binding, including loop sources. Check target address calculations before using them, even if logical bounds fit in `u32`.

Measure peak live storage, stack use, bytes copied and allocator calls on the target. Include callees, materialized temporaries and any checks left in the executable. A task can require a fixed budget. Missing evidence leaves that claim unresolved. A target that cannot supply the planned storage reports a build or launch limitation. It cannot turn a successful reservation into an ordinary refusal.

## Hardware and replacement

This draft covers ordinary private memory. A number, a buffer or a read loan cannot authorize physical access. A future device mapping needs a separate capability specifying the range, permitted operations, access widths, alignment and ordering. The issuer must account for aliases of the same physical storage through different mappings. Device reads can have effects and must stay outside pure expressions.

The [first stream protocol](effects.md#stream-output) retains immutable bytes while a request is outstanding. Local owners and views must stay within pure computation. A future transfer to a device needs exclusive ownership of the affected range and stable backing storage until completion or confirmed cancellation. A [live handover](changes.md#beyond-a-source-change) must transfer that obligation exactly once or wait. Restoring the byte contents alone cannot restore exclusive access.

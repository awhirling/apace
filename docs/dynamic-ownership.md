# Apace 0 · Dynamic ownership

Design draft extending [regions and loans](memory.md) for the general language. The [worked cases](environment-examples.md) use one growing sequence on two hosts. These forms are outside [revision B](bootstrap-stages.md#the-first-compiler-revision).

The [process compiler implements a subset](../compiler/c/collections/readme.md) on both hosts. It checks vectors of scalars, [rows with owned fields](../compiler/c/collections/readme.md#store-rows-that-own-collections) and [ordinary records](../compiler/c/collections/readme.md#nest-records-and-build-a-vector-of-rows), [records with owned fields](../compiler/c/collections/readme.md#own-collections-in-a-record), [private calls with multiple owners](../compiler/c/collections/readme.md#functions-and-control-flow), loans, frozen slices and a bound on live payload storage. The rest of this document describes the proposed general semantics.

**Build with one writer. Publish an immutable value. Reclaim storage when nothing can observe it.**

A request can produce a variable number of rows. The caller supplies a page limit at runtime. A function can collect rows up to that limit, freeze the page and return it with a cursor and an indication of whether more work remains. The row type and the function signature need no fixed maximum page size.

## A growable owner

Add one linear type, `(vector T)`, for any [ordinary element type](types.md#which-types-exist) `T` or [owned record](#records-with-owned-fields). A vector has a fresh local owner identity, an immutable `u32` limit and an initialized sequence of length at most that limit. Its length can change. Only the sequence and limit are visible to the program. Physical capacity, address, reference counts and the source of storage are private to the implementation.

| Use | Form | How it ends |
|---|---|---|
| Fixed writable range | `(buffer T)` | Return the owner to the caller or close its region |
| Growing writable sequence | `(vector T)` | Return the same owner to a private caller, freeze it or discard it |
| Temporary read | `(view T)` | End the borrow or private call |
| Persistent sequence | `(slice T)` | The last observation releases the need to retain its backing |

Use a vector for construction or editing. A long-lived collection in service state is an ordinary immutable value. On a later turn a service can edit that value and publish a replacement at commit. The previous state remains observable until the commit decision. This works for a vector of records containing slices and for a vector of frozen rows. A vector may also hold [owned rows](#records-with-owned-fields). Inserting a row ends the independent ownership of its fields.

### Operations

The new names are contextual. `T` is the element type, `n` and `k` are `u32` values and `x` has exactly type `T`. Use an array or slice of `T` for `xs`. For an owned record element, only a slice or loan can supply `xs`. Infer the element type of `edit` from its input. Use the existing unsigned index rules for element access.

| Expression | Result |
|---|---|
| `(vector T n)` | Create an empty owner with limit `n`. A limit of zero is valid. |
| `(edit xs n)` | Create a fresh owner with the contents of `xs` and limit `n`. Require `len(xs) ≤ n`. The original remains usable. |
| `(limit v)`, `(len v)` | Read the limit or initialized length without moving `v`. |
| `(load v i)`, `(store v i x)` | Read or replace an existing element. Require `i < len(v)`. A store consumes the binding and returns its successor. |
| `(borrow (r v start count) body)` | Lend a read of an initialized subrange under the [existing loan rules](memory.md#reads-and-writes). |
| `(push v x)` | Append one element if it fits. Return the successor owner and a boolean. |
| `(extend v xs)` | Append the complete sequence if it fits. Return the successor owner and a boolean. |
| `(truncate v k)` | Consume the binding and retain the first `k` elements. Require `k ≤ len(v)`. Return the successor owner. |
| `(freeze v)` | Consume the owner and return exactly its initialized sequence as `(slice T)`. |
| `(discard v e)` | Consume the owner, then evaluate `e` without access to `v` and return its result. No user code runs on destruction. |

Follow the [ordinary evaluation order](execution.md#expressions-and-order). A consuming operand moves its binding before later operands run. Evaluate all operands before performing the operation's range or fit test. An invalid required bound faults. For variable input that might exceed a limit, `extend` into an empty vector provides a checked alternative to `edit`.

The limit places no requirement to allocate that many elements at construction. For example, a function that creates a vector with limit `n`, pushes once and freezes it needs space for at most one element even when `n` is the largest `u32`. Its push succeeds exactly when `n` is positive.

For both append operations let `L` be the old length, `N` the limit and `K` the number of incoming elements. Test `K ≤ N − L`. The result type is a linear pair of the same vector owner and `bool`.

- On success, return the old prefix followed by the incoming elements and `true`. Empty extension succeeds even at the limit.
- On refusal, return the entire old sequence with `false`. No partial append, truncation or loss of ownership is permitted.
- In either case the limit is unchanged. Unpack the returned pair even if the caller expects success. The old binding is unavailable on both paths.

For example, with `text` a byte slice and `room` a runtime limit, this expression returns a copy with a newline or `none`.

```lisp
(unpack (draft copied) (extend (vector u8 room) text)
  (if copied
    (unpack (line fits) (push draft 10)
      (if fits
        (some (freeze line))
        (discard line none)))
    (discard draft none)))
```

The successful arm determines the option type. Each path consumes the one live owner. A backend can eliminate the intermediate copies once it establishes the same behavior and storage lifetime.

## Checking ownership

Use the [existing structural check](memory.md#checking-a-body). Give each constructor a fresh logical identity. Mutations preserve that identity even if every byte moves. Physical reuse cannot turn a fresh vector into an older owner.

- **Reads.** Keep the entire owner read-only for the duration of any loan. Even a failed push, a zero-length extension or a move into another function would consume it. Read any data needed from the owner before moving it. A view cannot become a slice by changing its type.
- **Control flow.** Check every arm. A common continuation must have the same remaining owners, loans and identities in corresponding linear positions. Vector lengths and contents may differ. Consume independently created owners inside their respective branches before joining on ordinary values. A loop can carry a vector through `next`. Every `stop` and `finish` must discharge or return it, including on the empty path.
- **Parallel work.** Share immutable inputs. One arm may move a vector only if the other arm has no use for it. To build in parallel, use separate owners and combine the results in a specified order. No race for a last free element can affect a pure result.
- **Escape.** Local bindings, linear pairs, linear records, loop state and private calls can carry a vector. Reject it in an ordinary record, option, exported signature, saved continuation, message or committed service state. No move, loan or owner survives a suspension. Ordinary frozen results may survive any of these boundaries.

Keep `split` and `join` on fixed buffers. Splitting a growing sequence would need a rule for ownership of its unused allowance and for relocation while a sibling is live. Use independent vectors or an existing fixed region when disjoint writers are needed.

### Records with owned fields

A record with a vector or owned record field moves as a unit. Construct it by moving each owner into its named position. Read fields through the live binding or consume the whole record with `unpack` to recover independent owners. A loan on a field keeps the containing record live. Discarding the record releases every owned allocation.

The process profile also treats a direct frozen slice field as owned. Each independently bound collection has its own identity and budget charge. Unpack one level at a time.

For a vector of owned records, `push` and `store` consume the entire incoming record. A refusal releases it and preserves the destination. The process compiler packs the initialized contents of each child into the table and retains its logical limit. Replacing or truncating rows makes their space reusable. The compiler accounts for both the table and incoming owners while the transfer is in progress.

Use `(borrow (row rows i) body)` for a scoped read. No child may be moved from this loan. A `load` or `at` instead creates an independent record whose children have fresh identities. The checker charges the [additional storage](../compiler/c/collections/readme.md#what-the-budget-counts) alongside the source. Frozen rows can be copied with `edit` and `extend`. This profile does not share frozen storage.

### Private calls and guarantees

A private helper that receives a vector or owned record input returns it exactly once in a `(same name)` position, alone or inside a pair. Enforce this on every normal path, including a refusal. A helper that creates its own vector can return its frozen contents. It cannot substitute its new owner for an input. As with buffers, establish that each moved owner is independent of the other owners and every view passed to the call.

`same` preserves a vector's identity, element type and limit. Its length and contents can change. For an owned record, `same` preserves each field’s allocation identity in its original position. For fixed buffers, `same` continues to preserve the full extent. Include the kind of owner and the input-to-result mapping in [protected signatures](types.md#changing-a-type).

In specifications, read `len`, `limit` and `load` on logical vector snapshots. Input names denote entry contents. A projected owner in `result` denotes the returned contents. Specification projections create no executable alias. Constructors, moves, writes, freezing and discards are unavailable in formulas.

For a given input vector, quantify over **every** sequence of the element type up to its limit in the corresponding result position. A guarantee must be defined even for the empty sequence and for a false success flag. Guard each indexed comparison with the length facts it needs. Prove ownership separately. Equal contents cannot discharge an identity obligation.

## Reclamation and sharing

The reference evaluator can model a vector as a sequence and limit plus the checker's identity. `freeze` removes the exclusive access. `edit` starts from the value of an immutable sequence. Neither operation reveals whether the implementation copied, transferred or shared backing.

Native storage follows [the environment's plan](environments.md#accounting-for-memory). Storage can be reclaimed in any order once all observations have ended. A target may use stack slots, region allocation, unique heap blocks, reference counting or a combination. No collector, global allocator, observable finalizer or per-element allocation is required.

1. On growth, preserve every initialized element. With relocation, keep the old storage live through the last required read and include both blocks in the peak. Unused capacity is never readable, comparable or serialized.
2. On truncation or discard, release the vector's claims on removed values. Other observers can still keep their backing live. A future append must initialize each new position. Bound any deferred cleanup and its work, including cascades through nested values.
3. On freezing, provide stable immutable backing for every escaping value. On editing, preserve the original, any overlapping slices, pending requests, old committed state and observations needed by contract checks. Reuse storage in place only when all those observations are preserved. A worker's stack cannot back a reply after that worker returns.
4. For sharing, account for the whole retained allocation, including reachable storage inside elements. A small slice may keep a large request alive. A host can copy the visible range into a smaller allocation before saving it. Count the overlap during the copy. Never expose unrelated bytes to a recipient.
5. Release a retained block only after its last possible observation. Include queue entries, supervisor state, outstanding operations and handover copies. A timeout alone ends none of those duties. If using reference counts, check their range and concurrent updates. Prevent stale references from observing reused storage.

The [vector growth case](resource-examples.md#growing-a-vector) derives separate bounds for peak storage, aggregate copying and work on one push.

For repeated updates, establish a bound across arbitrarily many turns. A proof about one turn starting from an empty heap misses a chain of retained old versions. Ownership safety and bounded retention are separate claims.

## What an edit may change

A logical limit is an input to behavior. A function promising to append whenever the result fits cannot start refusing on allocator pressure. Changing a growth factor or compacting an escaping slice can preserve every value while changing peak memory and work. Recheck the affected [environment claims](environments.md#changes-and-reuse) before using the new image.

Start implementation with unique vectors and copying at publication. Check the same programs with sharing enabled before allowing it in a qualified build. Keep ordinary data acyclic. Cyclic heaps, shared mutable collections, transfers of live owners between services and lending memory to devices need separate rules.

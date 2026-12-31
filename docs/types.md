# Apace 0 · Type system

Design draft for the [program graph](graph.md). The [worked cases](type-examples.md) read a length-prefixed field, update a table of records and emit a machine word.

**Declare types at graph boundaries. Infer the rest within one expression.** An agent can change a function using the shapes it mentions and the signatures it calls. It never has to inspect all callers to discover the type of a parameter.

For example, a reader can take a `(slice u8)` and return one of three answers. It reached the end, it found a truncated field, or it read a complete field with a source offset and some bytes. Only the last answer carries a record. An empty field is a successful read. The checker can ask an agent for the missing case before running the reader.

## Which types exist

| Kind | Forms | Where they can go |
|---|---|---|
| Ordinary values | `bool`, fixed integers, [declared types and their applications](generics.md#identity-and-substitution), `(pair A B)`, `(option T)`, `(array T N)`, `(slice T)` and protocol values | Inputs, results, fields, elements, loop state, saved values and messages |
| Exclusive access | `(buffer T)`, [`(vector T)`](dynamic-ownership.md#a-growable-owner), pairs containing owners and [records with owned fields](dynamic-ownership.md#records-with-owned-fields) | Local moves, loop state and [private calls](memory.md#private-calls-and-contracts) with an explicit return path |
| Read access | `(view T)` | A scoped borrow or private input |
| Mathematical integers | Exact arithmetic in [specifications](#specifications-and-evidence) | Local calculations, comparisons and specification signatures |

All components of an ordinary value must themselves be ordinary. A pair or record carrying an owner is linear. A view cannot go into either. `(same dst)` names a particular incoming owner in a private result signature. Slots, live capabilities, definition IDs and control transfers are never first-class values here.

Every ordinary value has a finite construction. Array lengths are `u32` constants. Slice lengths are `u32` values. Types built without inductive data have finite domains. A [recursive variant](recursion.md#finite-recursive-values) can admit arbitrarily deep finite trees. Its domain and the domains of types containing it can be infinite.

## Giving a type an identity

Add one definition kind to the [source snapshot](graph.md#text-in-git). In the grammar below, braces mean repetition and brackets mean optional content. `T` stands for any ordinary type.

```text
Definition = (type Id (label Name) (shape [ Parameters ] Shape))
Shape      = (record Field { Field }) | Variant | (inductive Variant)
Variant    = (variant Arm { Arm })
Field      = (Name T) | (Name (vector Element)) | (Name (slice OwnedRecord)) | (Name OwnedRecord)
Element    = T | OwnedRecord
Arm        = (Name [ T ])
```

`OwnedRecord` names a linear record by ID. A vector or owned record field makes its enclosing record linear. The [budgeted process profile](../compiler/c/collections/readme.md#own-collections-in-a-record) also treats a direct frozen slice field as owned. It supports `u8`, `u32`, `bool`, ordinary records and [records with owned collections](../compiler/c/collections/readme.md#store-rows-that-own-collections) as vector and slice elements. Use `unpack` at each level to move individual fields.

A type has two editable parts, `label` and `shape`. Types, functions and specifications share one ID namespace. An ID can never switch between `fn`, `type` and `spec`. Collect all declarations before checking references, including unused definitions. For [generic types](generics.md#declaring-and-using-parameters), `Parameters` binds ordinary types in the shape. Refer to a declared type by bare ID at arity zero or `(of Id T ...)` with all its arguments. A `use` target must be a function. A missing ID, a wrong kind or a repeated field or tag within a shape is an error.

Keep references between explicit type IDs acyclic, including references in nested arguments and zero-length arrays. Only an `inductive` variant binds `(self)`. Use the [constructor rules](recursion.md#finite-recursive-values) to resolve child positions to this same applied type. The ordinary `tag` and `match` rules then apply.

Names of fields and tags are local to a shape. Preserve their spelling and order. They appear in operations and patterns. A type label is a search hint and binds nothing. The general reader recognizes new operators in form heads and new type names in type positions. Existing locals with those spellings remain usable as value atoms.

**Two declared types agree within a snapshot exactly when their IDs and ordered type arguments agree.** A source offset and an output offset can each be a one-field record around `u32`. Passing one for the other fails even if both have the same label and target layout. Construct the destination explicitly to cross that boundary. Built-in constructors compare recursively by constructor, arguments and any length. There is no subtyping, field-based conversion or implicit array decay.

All shapes are transparent. An exported signature exposes the declarations it reaches. No separate listing is required for these types. A [package](packages.md#membership-and-visibility) can also expose a standalone type by ID. A record admits every combination of its field values. For example, two `u32` fields can represent a span but cannot guarantee that the span fits a particular source. State that relation in a contract or test it before use.

### Building and taking apart values

| Expression | Rule |
|---|---|
| `(make Reference (f a) (g b))` | Supply every field of this record exactly once in declaration order. Evaluate each value against its declared type, left to right. |
| `(field r f)` | Evaluate an ordinary record once and select field `f`. Read an owned record through a live binding. Use a collection operation to read an owned field. |
| `(tag Reference empty)`, `(tag Reference found v)` | Select a tag of that variant. Supply exactly the declared payload, if any. Use a record for several fields. |
| `(match e (empty a) ((found x) b))` | Evaluate the variant once. Run exactly the matching arm. Bind the payload only inside its arm. |

Require exactly one arm per declared tag, in any order. Check the form of each pattern, ordinary binding rules and every arm, including unreachable ones. No wildcard or unchecked payload projection. Value arms agree on one type. In loop steps and turn endings each arm must instead provide the required transfer. Join [ownership](memory.md#checking-a-body) after checking each alternative from the same incoming state.

Use the existing `none`, `some` and two-arm `match` for options. The payload type is part of the option type. User variants cannot impersonate an option or a [protocol reply](effects.md#operation-protocols). Only the host can settle an operation.

Equality first requires the same ordinary type. Compare records by all fields, variants and options by the tag and any active payload, and sequences by length and elements in order. Ignore padding, inactive storage, addresses and sharing. No ordering on aggregates.

## Local type checking

Signatures, fields, payloads and array element types are explicit. Check each body or formula against its declared result, both predicates against `bool` and arguments against the target signature. Use the same rules independently for a task, observer or proof expression. A proof can discharge a range check. It cannot change a type.

1. Generate equalities from the expression and its expected type, if present. A name has its bound type. Connect both arms of an `if` to the same result, each component of a pair to its own position and the operand of `some` to the option's payload type. Connect arithmetic operands to the result and each other. Comparisons connect like operands but return `bool`. A bare integer starts with an unknown machine integer type. `none` starts with an unknown option payload.
2. Solve the equalities together, decomposing built-in constructors and matching named types by ID and corresponding arguments. Treat bound [type parameters](generics.md#checking-a-definition) as fixed. Propagate known types in either direction. Reject incompatible constructors, widths, lengths, IDs and cyclic equations. Never select a declaration by searching for a matching field or tag name.
3. For a group of equal integer types containing literals and still lacking a width, use `u8`, or `i32` if any literal in the group is negative. Check every literal against the chosen range. Never search for a larger width to make a value fit. Reject any remaining unknown, including `(eq none none)`.

Finish a `let` initializer independently before checking its uses. The expected type of the `let` goes to its body. Do the same independent check for the pair bound by `unpack`, the initial loop state and iteration source, and the subject of a `match` before binding payloads. A `next` must meet the fixed state type. All `stop` values and `finish` agree on the loop result. Changes in a loop body cannot silently widen its accumulator.

`(as T e)` checks `e` against ordinary type `T` and returns that value unchanged. Use it to provide missing context, as in `(as (option u32) none)`. `(u32 1)` fixes a single literal. A value already typed `u8` cannot become `u32` via `as`. Require an explicit conversion.

| Expression without an outer expectation | Decision |
|---|---|
| `(add 1 (u32 255))` or `(add (u32 255) 1)` | Both operands are `u32`. Return 256. |
| `(add 255 1)` | Both operands default to `u8`. Execution faults. In a declared `u32` result position the same literals resolve to `u32`. |
| `(let one 1 (add one (u32 255)))` | Reject. The binding already has type `u8`. Write `(u32 1)` at the binding. |
| `(if true (some (u32 7)) none)` | Both arms have type `(option u32)`. |
| `(if true (u8 7) (u32 7))` | Reject even though the second arm never runs. |

Check ownership, slot use and control flow on the resolved expressions. Report a mismatch with both expression paths and types, the declaration or binding that fixed each type, and the smallest relevant shape. For an incomplete match return the missing tags and payload types. These are repair instructions for the agent. They require no new permission to change a body already in scope.

## Integers and bits

Use `u8`, `u16`, `u32`, `u64` and the corresponding `i8`, `i16`, `i32`, `i64`. At width `w`, unsigned values range from 0 to `2^w − 1`. Signed values range from `−2^(w−1)` to `2^(w−1) − 1`. Use decimal, no leading zeroes except `0`, an optional minus on nonzero values and no plus. `(W n)` takes a literal token, never a computed expression. `(i32 -2147483648)` is one checked literal. Parse its magnitude without first trying to represent positive 2,147,483,648 as an `i32`.

Evaluate operands once in [source order](execution.md#expressions-and-order). In this table `W` is a fixed integer type. Arithmetic takes matching types and returns that type. The signedness is part of the type.

| Form | Result and conditions |
|---|---|
| `add`, `sub`, `mul` | Compute the mathematical result. Fault if it does not fit. |
| `div`, `rem` | Divide with quotient truncated toward zero. Remainder is `a − q × b` in mathematical arithmetic. Both fault on zero divisor or an unrepresentable quotient. |
| `le`, `ge`, `gt`, `between` | Compare numeric values of like types. Bounds are inclusive. Return `bool`. |
| `(convert W x)` | Preserve the numeric value. Fault if outside the destination range. |
| `(try_convert W x)` | Return `(some converted)` on a fit and `none` otherwise. Still evaluate `x` normally. |
| `(bits W x)` | Preserve all bits across equal integer widths using two's complement. Reject a width change. |
| `band`, `bor`, `bxor`, `bnot` | Bitwise AND, OR and exclusive OR take two like unsigned words. Complement takes one. Keep exactly the operand width. |
| `(shl x k)`, `(shr x k)` | Unsigned word and independent unsigned count. Fault unless `k < width(x)`. Shift in zeroes and discard shifted-out bits. Return the type of `x`. |

Conversion and bit reinterpretation specify only the destination. Resolve the source independently. A shift count, an index or a range bound has its own unsigned type. Check its full value before any target narrowing. Use `mul` for checked scaling. `shl` moves bits even when high bits are lost. Neither an integer nor its representation grants access to memory.

## Slices and typed storage

`(slice T)` is an immutable sequence of zero through 4,294,967,295 ordinary elements. Its length belongs to the value. A reader can accept any source length with one signature. Unlike a scoped view, a slice may be returned, saved or sent. No spare capacity or backing identity is observable.

| Operation | Rule |
|---|---|
| `(slice src start count)` | Evaluate an ordinary array or slice, then unsigned start and count. Return exactly the selected elements as `(slice T)`. |
| `(len src)` | Return the number of elements as `u32`. |
| `(at src i)` | Read one element of an ordinary array or slice. `put` still requires an array. |
| `loop`, `fold`, `all` | A slice supplies its elements in order, just like an array. |

For length `L`, first require `start ≤ L`, then `count ≤ L − start`. A read requires `i < L`. A violation faults. Positions are relative to the immediate source. An empty slice at the end is valid. Slicing never opens a region or extends a loan.

`(freeze v)` consumes a `(vector T)` and produces a `(slice T)` of its initialized elements. A vector's limit is a runtime value. Two vectors of the same element type have the same type even if their limits differ. [Private vector calls](dynamic-ownership.md#private-calls-and-guarantees) preserve identity and limit while allowing the length to change.

Generalize [regions and loans](memory.md#opening-and-closing-a-region) element by element. `region` starts from `(array T N)` and closes to that same array type. Its owner is `(buffer T)`. `borrow` from a buffer, vector, view, array or slice of `T` produces `(view T)`. Bare `buffer` and `view` mean their `u8` forms. Keep the original spelling for source comparison.

- `len` and `load` work on all five forms. For ordinary elements, `load` returns an ordinary `T`. Loading a [row with owned fields](dynamic-ownership.md#records-with-owned-fields) creates fresh owners. A single-row borrow gives scoped read access instead. `store` consumes a buffer or vector and requires exactly `T`. Offsets, lengths, cuts and extents count elements, including for records.
- Only buffers split. A split preserves the element type. A join still needs the ordered siblings of one split. For a buffer, `(same dst)` preserves identity, element type and extent. In specifications compare logical sequences of that type at entry and return.
- An owner or view cannot be sliced directly into an escaping value. Return the region's completed array and slice that, freeze a vector, or explicitly copy elements into ordinary storage. A slice stored as an element remains an ordinary value when loaded. It cannot refer to writable storage through a loan.

An implementation may share immutable backing, pass a base and length to a reader, or copy the live prefix. Prove that storage survives every observation, including pending requests and queued messages. A returned slice of a local array needs surviving storage. A stale stack address fails this rule. Count the entire retained allocation when sharing, even if only one byte remains visible. Check strides, alignment, offsets and sizes in the target layout before address calculation.

The type alone promises no cheap representation. Derive smaller bounds from entry requirements, operations and deployment limits. Reserve enough storage before committing work. An unestablished budget remains `unknown`. A target that cannot represent the required values reports a limitation. It cannot truncate them or allocate invisibly from a global pool.

## Specifications and evidence

Use the same constructors, matches, slices, conversions and machine operations in pure specifications. The [mathematical operations](specifications.md#mathematical-integers) `sum`, `difference`, `product`, `quotient` and `remainder` accept two fixed or exact integers and yield exact mathematical integers of type `integer`. Resolve each operand independently. A numeric comparison involving an exact integer also resolves each operand independently and compares mathematical values. This does not change the evaluation of a nested machine operation. For example, `(difference 0 1)` is −1 but `(sum (sub 0 1) 0)` faults in the byte subtraction. Only specifications may take or return `integer`. Exact values cannot enter runtime aggregates, indexes, conversions or results.

Check tag coverage, element types, conversion kinds and literal ranges structurally. Prove bounds, arithmetic safety and checked conversions on executed paths. In a match each alternative gets its tag and only the associated payload facts. For slice equality prove equal lengths and equal elements at every valid index. Check `ensure` even on hypothetical results of every tag and length. A passing sample cannot close these [claims](verification.md#deriving-the-required-claims).

## Changing a type

For each protected signature, follow type references through type arguments, fields, payloads, pairs, arrays, slices, ownership modes and protocols. Record the reachable IDs and their ordered shapes once each. Compare this complete set on both sides, even if the text of the contract is unchanged. Ignore labels. Resolve byte access shorthand before comparing types. Pin the shapes used by issued cases and observers with those inputs too.

A new tag can break a consumer that handled every previous possibility. Changing a field can change which results a guarantee quantifies over. Both change the interface under **every** [preservation rule](changes.md#choosing-a-rule). Use fresh type IDs for changed public shapes and follow [interface evolution](changes.md#interface-evolution). Keep the original shapes available to old consumers. A result exception cannot replace the domain of comparison.

For a private shape, one authorized change may update the declaration and all uses together. Recheck affected constructors, matches, proofs, storage plans, routes and generated objects. Key reuse by the actual shape dependencies. Revalidate live transfer separately. Matching source IDs provide no guarantee about an old in-memory layout.

## Bootstrap boundary

Keep the [revision 0 translator](bootstrap-profile.md) fixed. Its bare numerals are bytes, its only wide literal is `(u32 N)`, and its type checks happen under that restricted grammar. In particular, it rejects `(add (u32 255) 1)`. Use `(u32 1)` for a wide operand in translator input. Every accepted bootstrap expression still has the same types and evaluation under the general rules.

Implement each extension in the general compiler, evaluator and checker using their previous supported subset. Compare [positive and negative cases](type-examples.md) before using it in their own sources. The [foreign value encoding](foreign.md#a-first-value-encoding) describes a separate exchange format. Native layouts stay private. This draft leaves mutually recursive type declarations, implicit coercions and pointer casts outside the initial language.

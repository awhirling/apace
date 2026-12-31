# Apace 0 · Standard library

Try the [bundled source packages](../apps/package/readme.md#bundled-packages) for working fixed-size examples on compiler B. The [ELF example](../apps/package/readme.md#read-a-little-endian-elf-field) reads a 16-bit machine number from the bootstrap executable. It passes the actual byte count to `read_u16_le` so a short read cannot silently supply a zero high byte.

Design draft for the [package system](packages.md). The [worked cases](standard-library-examples.md) include three source packages and a client that reads a field from an [APX image](apx.md#bytes-on-disk).

**Give an agent a small set of precise operations it can find by the promises it needs.** An inspector wants to read four bytes without assuming that the file is complete. A compiler wants to emit the same four bytes. Both can use the same definition of little-endian order in their contracts, even if their implementations share no code.

## What ships together

Distribute a local inventory of ordinary, independently versioned source packages, their release records and supporting evidence. A catalog lists the releases recommended together and lets tools index their public definitions. Ship it alongside the tools for offline use. A project can use any subset with its dependencies, supply another eligible inventory or build with no library at all.

| Owner | Examples | Reason |
|---|---|---|
| Language and evaluator | Integer operations, `option`, `slice`, `loop`, private ownership transfers, effect dispatch, exact specification arithmetic | Their rules determine how to evaluate or check other definitions. |
| Standard packages | Bounds, binary encodings, sequence search, parsers, models of their answers | Expressible and checkable in ordinary Apace across projects. |
| Execution environment | Storage plan, actual streams, adapters, host entry points | Require a particular target, resource or grant. |
| Application or separate package | APX layout, HTTP request limits, routing, retry and recovery choices | Callers can reasonably need different answers or release schedules. |

There is no implicit prelude. An ordinary `use`, type reference or `apply` and a [direct import](packages.md#which-references-need-an-import) suffice. A package label beginning with `std_` has no privileges. The inventory binds recommendations to exact package IDs and releases from authorized origins. Changing the installed compiler or the recommendation list cannot move a pin. Neither the catalog nor a search index is an input to executing a locked program.

## First packages

Start with four functions and three public specifications. Keep the generic algorithm in its own package so a consumer of the byte operations can check its whole dependency graph without supporting behavior parameters.

| Package | Executable exports | Exposed formula | Needs |
|---|---|---|---|
| [`std_bounds`](fixtures/stdlib/bounds/bounds.apace) | `range_fits(size, start, count) → bool` | `in_bounds` states `start + count ≤ size` exactly | No dependencies |
| [`std_binary`](fixtures/stdlib/binary/binary.apace) | `read_u32_le(src, pos) → option u32` and `encode_u32_le(word) → array u8 4` | `u32_le_value` reconstructs an integer from four bytes | Both definitions in `std_bounds` |
| [`std_sequence`](fixtures/stdlib/sequence/sequence.apace) | `find_first(xs, context) → option u32` with a bound predicate | `is_first_match` characterizes the answer using the predicate's model | No dependencies |

These are proposed general-language fixtures. They require no live capabilities. None of the four bodies constructs a vector. A predicate supplied by a caller has its own costs. No package promises a particular calling convention, copying strategy or physical allocation count.

### Choosing an interface

- **Accept ordinary values.** Use a slice when length varies and a fixed array for an exact extent. Index from zero relative to the supplied sequence. Count elements, hence bytes for `u8`. Pass only the initialized prefix. An empty range at the end fits. An empty range past the end fails.
- **Make expected failure part of the answer.** Use `option` when absence has one useful interpretation. Distinguish a missing word from the word zero. Use a declared variant with a reason and position when recovery differs. Raw input entry points accept every value of the stated type. A specialized operation may require an established invariant, such as sorted order. Show that obligation before binding it.
- **Specify the choice.** State byte order, widths, treatment of duplicates, output order and the first error reported. Give different policies distinct definitions. Changing a search from first to last on ties changes an answer even when most tests pass.
- **Expose reusable meaning.** Publish a total formula when callers can use it independently, such as a value reconstructed from bytes. Keep loop invariants and proof strategy local. A formula relates arbitrary typed inputs and proposed answers, including impossible answers. Guard every partial observation accordingly.
- **Keep the cost visible.** Offer separate operations for finding one index, collecting every index and building transformed values. Take any caller-controlled output limit explicitly and define what happens at the limit. Keep [vectors and loans](dynamic-ownership.md#private-calls-and-guarantees) inside the implementation. Returning even a tiny slice can retain a large backing allocation. Include that lifetime in the selected storage plan.
- **Bind behavior explicitly.** A [static predicate and its model](behavior.md#what-a-provider-promises) can operate on arbitrary ordinary element types. Pass runtime data as separate values. Request ordering laws only where needed. Use concrete widths for shifts, conversions and arithmetic. An unconstrained type parameter gives no such operations.

A malformed token, a violated call requirement, a deployment too small to run and an unfinished proof are four different outcomes. A library must never turn the last three into an ordinary parse failure.

## Finding and adopting an operation

Extend the [focus response](graph.md#what-an-agent-receives) with a search over the current snapshot and eligible local releases. Start with the values already available, the wanted result, allowed effects and any known obligations. A request might ask for the [first position matching a runtime delimiter](standard-library-examples.md#finding-a-delimiter), with no intermediate list. The agent need not know an export name.

1. Match shapes and arity, including explicit type substitutions and outstanding behavior bindings. Exclude incompatible effects and unavailable language features. Separate already usable entries from candidates requiring a new dependency, a changed pin or additional authority.
2. Return a short handle, owner and release, the actual signature, requirements, guarantee and relevant exposed formulas. Show any unfilled bindings, law obligations, relevant examples, applicable cost evidence and the proposed dependency changes. Report unsupported or unknown claims honestly. A keyword match on “first” cannot establish the tie rule.
3. Prefer an eligible operation already in the locked graph when it meets the request. Check the particular call against its caller's contract and budgets. If several choices differ observably, use the issued intent or report the difference with a witness. Refresh affected index entries when bindings or recommendations change. Discard stale handles.
4. Expand the chosen reference to IDs. Propose the body, imports, ranges and pins together under [ordinary update rules](packages.md#adding-and-updating-dependencies). A standing policy can cover additions from approved releases with no changed existing pins, new effects or weakened requirements. In that scope the whole edit needs zero prompts. Group any remaining decisions by consequence. A Vibe draft can try the binding without publishing it.

For a pure call, an agent can submit a predicate on the available inputs and a wanted predicate on the answer. At the proposed binding, first prove that the input facts imply the callee's requirement. Then prove that those facts and the callee's guarantee imply the wanted predicate for **every** allowed result. Check the implementation, binding laws and budgets separately. A guarantee allowing any matching position leaves the first-position claim open. A witness against that implication alone need not be an actual execution. Report whether the missing fact is in the contract or a concrete call gives a wrong answer.

Search is advisory. A person can make exactly the same edit from the manifests and source alone. Removing the entire catalog after selection must leave a build reproducible given the locked objects and required provenance.

## What to add next

Grow the library when distinct callers need the same observable behavior. Choose a package boundary when consumers need different dependencies, features or release schedules. These are candidates beyond the first set.

### Parsing and formatting

Start `std_ascii` with canonical unsigned decimal input and output. A compiler can use it for literals. A service can choose it for a field that requires exactly the same grammar. Define `parse_u32_decimal` over a complete byte slice. A public [variant](types.md#giving-a-type-an-identity) can express all outcomes with this shape.

```lisp
(shape
  (variant (number u32) (empty) (non_digit u32) (leading_zero u32) (overflow u32)))
```

Scan left to right. At each byte reject a non-digit first, then a second digit after an initial zero, then a decimal step exceeding the word range. Report the offending zero-based byte index. Check the prefix **before** multiplying. This makes `0x` a non-digit at 1, `00` a leading zero at 1 and `4294967296x` overflow at 9. Empty input has no offending byte. Accept `0`. Do not trim, accept signs or silently parse a prefix. A streaming parser needs a different interface with an explicit end-of-input decision.

Give the formatter the unique accepted spelling. Check both directions, including preservation of every accepted spelling. A caller needing padding or permissive parsing must select a different policy. Use `option` for simple absence and a specific variant here. Introduce a shared generic outcome type only when multiple APIs need to compose the same success and error operations.

Keep text validation separate from binary and ASCII operations. A future `std_text` can return a validation result with a byte position and expose a predicate for subsequent operations. A [transparent record](types.md#giving-a-type-an-identity) containing bytes cannot certify validity. Require or establish the predicate wherever an operation relies on it. Specify the indexing unit, invalid input policy and pinned data tables for each text transformation. Nothing consults the machine's locale.

### Collections

Add [selection and transformation](behavior-examples.md#source) when a caller actually needs the resulting sequence. Keep input order and specify the output length or a bound. Reuse [lookup and interning](generic-examples.md#lookup-and-insertion) for a bounded table where the first occurrence owns the index. A full table still finds existing entries. A new key at capacity gives a distinct refusal. A sorted search must name the ordering, establish its laws and define the insertion point on duplicates.

Before adding a general map, choose key equivalence, duplicate handling, capacity behavior, iteration order and equality of independently constructed maps. A public record of buckets would expose representation through ordinary equality and freeze its shape for clients. Prefer returning the promised logical sequence where that suffices.

### I/O and services

Factor reusable decisions out of a [write turn](effect-examples.md#sending-a-partial-reply). A pure helper can compute the next offer count from `length`, `sent` and a positive `limit`. Require `sent ≤ length` and return the smaller of `length − sent` and `limit`. Zero means the output is complete. The caller proves that a positive offer fits its declared slot. An integer argument cannot change a slot limit.

Keep the actual turn in the caller until a particular protocol and limit warrant a shared wrapper. A wrapper would declare the concrete slot, issue at most one request and report exact progress and status. For `blocked`, wait for readiness outside the turn. For an unresolved completion, retain the pending operation. Never retry behind the caller’s back. [Forwarding](effects.md#declaring-a-turn) maps explicitly granted slots. Importing the package grants none.

An Abide service can parse request fields and plan replies with the same pure packages as an offline test. Its host supplies admission, scheduling and the stream. File access, time, randomness and network connections need their own defined protocols and provider guarantees before a standard package can request them.

## Evidence and evolution

For each proposed release supply source, examples with independent expected answers, failing cases for nearby mistakes and replayable [evidence](verification.md#evidence-and-replay) for claimed guarantees. Publish source costs under a named [counting model](resources.md#source) with explicit domains. Distinguish work done by the body, the checks and the caller's providers. Only an issued budget makes a bound a condition of adoption. Recheck target costs against the actual artifact and environment.

Use [exact preservation](changes.md#what-preservation-means) by default for continuing standard exports. Protect exposed shapes and formula meanings, including all lawful generic bindings. Adding a second operation is often the simplest way to offer a different policy. A corrected bug that changes an answer still needs an explicit decision and a witness. Recheck adoption against the client's actual closure. The [package rules](packages.md#what-an-update-must-preserve) keep publication, adoption and activation separate.

A compiler can inline, specialize or replace a proved byte loop with a target operation under the ordinary [lowering rules](compiler.md#lowering). Establish equivalence for the selected definitions, types, bindings, checks and target, including bounds, permitted memory accesses, fault order and any observable requests. A matching label or ID alone proves nothing. Retain the ordinary source path. A host implementation would need the usual [provider evidence](foreign.md#native-providers-and-trust). Never let library membership introduce a trusted axiom.

## Implementation order

1. Keep the [bootstrap profile](bootstrap-profile.md) and revision B self-contained. After the [first agent edit](bootstrap-stages.md#first-agent-edit), check the bounds package with the general reader, reference evaluator and checker. Its exact sum needs more than 32 bits.
2. Check the reader, encoder and client together. Exercise offline resolution and rejection of a missing or stale pin. Compare both directions against known bytes, every truncation of the sample image and independent word calculations. Measure the cost of passing a short logical input backed by a large buffer. Establish the storage plan before replacing a production helper.
3. Check generic search once for arbitrary lawful predicates, then check concrete bindings and the first-hit work bound. Try a change that preserves every answer but scans the entire suffix. Show the failed budget separately from correctness.
4. Compare a client edit using search and imports with the same edit written directly from IDs. Expect equivalent source bindings, the same decisions after deleting indexes and no prompts under the same standing grant. Measure the [agent workflow](graph.md#how-to-judge-the-design) before enlarging the catalog.

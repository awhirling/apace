# APV · Evidence for Apace executables

Design draft for [APX](apx.md) and the [Apace checker](verification.md). The [APV 0 cases](apv-examples.md) cover a pure exchange. [APV 1](service-evidence.md) follows a service through an exact request, every legal reply and the resulting commit. [APV 2](provider-evidence.md) checks the queue behind those replies. [APV 3](adapter-evidence.md) checks how the adapter handles offers, callbacks and readiness. [APV 4](host-evidence.md) checks how the host coordinates all three during a handover.

**An APV file carries an argument. The checker produces the verdict.** A publisher can ship evidence with an application. Someone else can supply a shorter proof or a failing input later. Neither needs to rebuild the application.

For example, the reversal program takes up to two bytes. Its control flow depends on the length. The [first APV file](fixtures/reverse.apv) proposes three paths, leaving the byte values free. Replay must establish that every value follows the proposed path and produces the correct result. Trying three inputs would leave 65,790 others unchecked.

## What travels together

| Material | What it supplies | Who decides whether to rely on it |
|---|---|---|
| Verification request | Expected release, intended use, policy, rules, permitted assumptions and required observations | The party requesting the check |
| APX image | Complete header, any service tables and native text | The reader checks layout. The checker relates these bytes to the expected program. |
| [APB build record](apb.md) | Exact source, roots, producers or reference rules, settings, providers, output identity and [decisions made during lowering](compiler.md#what-the-build-reports) | The checker compares these with the request and independently verifies the required relationships. |
| [APA attestations](apa.md) | Signed statements about events such as a build or release | The requester supplies the trusted identities and defines what each may attest to. |
| Evidence (`.apv`) | Arguments for particular claims, including ways to reproduce failures | Anyone can contribute. The checker replays each argument it uses. |
| Local check record | Derived claims, verdicts, reasons, coverage and dependencies | Only the local checker can populate its trusted cache. |

An offline release includes the referenced inputs or pins for immutable objects already available to the checker. Resolve each by its role and exact contents. Keep the authority for expected inputs, policy and observations outside the submitted material. Matching bytes alone cannot establish who produced them.

Keep evidence added after a build out of the image and its [build identity](compiler.md#reproducible-builds). If the compiler used a fact to specialize code, retain that exact fact, the selected build inputs and its use sites in the build record. A later derivation can establish the same fact. The checker must still justify its use at every [removed check](compiler.md#removing-runtime-checks) in this image.

## What a claim means

Use the existing [claim and proof rules](verification.md#evidence-and-replay). Write down a question precise enough that two independent checkers can tell whether they are answering the same one.

| Part of the question | Example for the two-byte case |
|---|---|
| Subject and relation | Compare the selected source `run` with execution of this complete image from its declared entry. |
| Domain and quantifiers | For every pair of bytes in order and every initial machine state allowed by the exchange model. |
| Observation | Normal return with the same status, complete result array and count. |
| Semantics and assumptions | Apace 0, the specified machine and host model, including a fresh workspace and disjoint return stack. |

Include concrete type and behavior bindings, prerequisite facts, observers, limits, units and scope wherever they change the proposition. Include both snapshots for a comparison. Check that the assumptions can hold and that the claimed domain covers the issued work. A proof of delivery given eventual progress answers a different question from unconditional delivery.

Keep three things distinct in a check record.

- **Statement.** The fully resolved question above. Its meaning survives a change of proof method.
- **Derivation.** How this answer was obtained, including rule versions, checked premises, actual input dependencies, coverage and any witness. Keep alternative successful derivations separately.
- **Decision.** Which statements this release must satisfy under this request, with the exact build, policy and any required authorizations. Two releases can share a statement while requiring different decisions.

Preserve the smallest useful conclusions. A single replay can establish a stack bound, a workspace bound and a result relation. A failure to return the right result does not by itself refute either bound. An established bound of 16 bytes can answer a 32-byte allowance. To refute an eight-byte allowance, show a reachable use above eight.

## Checking a release

The [release model](releases.md#qualifying-one-target) combines these program checks with the selected build and the requester's origin requirements.

1. **Resolve the request.** Match the expected source, [package closure](packages.md#checking-a-locked-build) if any, image, build and environment. Compare the entire image, including its header. An unavailable input leaves dependent questions open. A substituted object fails the identity check. Never silently switch to the supplied release.
2. **Derive the obligations.** From the request and actual inputs reconstruct the [source claims](verification.md#deriving-the-required-claims), entry bindings, native behavior, checks removed, resource limits, provider obligations and any required comparisons or measurements. Do this even with zero APV files. An issuer can request just one claim for diagnosis. Report that narrower scope.
3. **Replay.** Match each attempt to a derived question or a needed lemma. Resolve temporary handles to their full bindings. Check prerequisites before use. Prohibit circular support. A loop or recursive proof needs its own checked induction rule. Verify every case split and keep branch facts local. Combine partial results only for the same question with checked coverage of the whole domain.
4. **Decide each claim.** Return `established` for a complete argument, `refuted` for a checked violation of the statement and `unknown` otherwise. Report the missing case, assumption, unsupported step or exhausted limit. A malformed argument or an unsuccessful search cannot refute the program. Try independent alternatives. Contradictory checked answers to the same question stop qualification pending investigation.
5. **Report the decision.** A refuted requirement blocks qualification. Otherwise any open requirement leaves it `unknown`. When all hold, report exactly which release and policy the evidence covers. Keep publication and [live activation](apx.md#what-a-host-must-decide) separate. No evidence record grants permission to run.

Bound file size, nesting, numbers, dependencies, model steps and aggregate checking work before committing resources. Treat imported results as claims to replay. Run only the checker's own rules and isolated models. Never dispatch a real effect, execute submitted proof code or call an untrusted image in the checker process. Keep private traffic and live authority out of portable evidence.

## Reuse and withdrawal

At [installation](installer.md#what-keeps-an-object), retain the [dependencies read during replay](verification.md#incremental-checking), including failed lookups, checked prerequisites, assumed provider guarantees and the checker and rules used. Keep reverse references from each dependency to its uses. An established claim needs **one** still-valid derivation. A derivation needs **all** its premises. A release needs **every** required claim. Follow those relationships when a fact changes.

| Event | Work to repeat |
|---|---|
| Another APV arrives | Check its relevant arguments. Keep independently justified answers. A reproducible counterexample must be reconciled even if an earlier proof succeeded. |
| One APX byte changes | Rebind every claim about the complete image. Reuse independent source facts. |
| A compiler or package changes but the output bytes match | Recheck release identity, origin, bindings and affected facts. An image-only bound may still hold. |
| A proof rule or checker version is withdrawn | Stop relying on affected derivations and their dependents. Use an unaffected derivation or replay with accepted rules. Report the releases left without required support. |
| Policy adds a requirement | Regenerate the required set. Reuse answers to unchanged questions. |
| A grant expires or less memory is available | Reconsider live admission. The proof of how much space the code needs can still hold. |

Before launch, match the checked immutable bytes, applicable policy, trusted rules and host assumptions again. Bind current rights and reservations at activation. A stale decision cannot admit new work. Existing commitments still follow [settlement and handover](effects.md#dispatch-and-settlement).

## APV 0 on disk

Start with a small proof format for one question about the [APX 0 exchange](apx.md#calling-the-entry). Can the selected entry return the same ordinary value as its source on **every** byte string through capacity, using only the declared space and no external operations? Call this the **total exchange** claim. Request it explicitly. An ordinary Apace entry may have a narrower domain.

The first profile covers one standalone [revision 0 source](bootstrap-profile.md) and one x86-64 APX image. It can be checked without a build record. Its conclusion concerns this pair under the named model. Full release qualification still requires the build and all other issued obligations.

```text
File     = Header LF { Attempt LF }
Header   = (apv 0 (source Digest) (image Digest) (entry Id) (model exchange_x86_64 0))
Attempt  = (evidence 0 (for (length U32)) (by Path))
         | (evidence 0 (for (length U32)) (counterexample Trap))
Path     = (path 0 (next { U32 } host) (result Byte ({ Term }) U32) (workspace U32) (stack U32))
Term     = Byte | (input U32)
Trap     = (trap 0 (input { Byte }) U32)
```

Use [canonical lists](graph.md#text-in-git), one per line, with one space between children and a final LF. Braces indicate repetition. Use unsigned decimal numbers without leading zeroes except `0`. A `Byte` is 0 through 255 and a `U32` is 0 through 4,294,967,295. Use the [package digest convention](packages.md#what-identifies-the-bytes) on the canonical source stream and separately on the exact binary image. The [ID](graph.md#what-gets-an-identity) names the selected source definition. Match all header fields to independently chosen inputs. Reject unsupported versions, extra fields, duplicate lengths, out-of-order lengths and trailing data.

Each file can cover a subset of lengths in increasing order. Several files can propose alternatives for the same length. A malformed file contributes no evidence. A well-formed attempt with a failed step cannot invalidate other lengths. No verdict, timestamp, local path or live credential belongs in the format.

The model version fixes the question. The versions on `path` and `trap` select ways to answer it. A future rule could split a length by the first byte or justify a loop with an invariant. An older checker that lacks the rule must leave that attempt unused. A change in what the host observes needs a new question.

### Deriving the cases

Independently validate the source profile and [image layout](apx.md#reading-an-image). Match the export, entry ID, parameter and result types and both capacities. The code at `E` must still implement that entry. Derive one case for every `n` from zero through `N` inclusive. Each case covers all `256^n` strings of length `n`, including the single empty string at zero. Determine missing lengths by range, without allocating a table from an unchecked count.

Supply the same bytes followed by zeros to the source array and the native input slot, with `used = n`. Require normal source execution with its contracts, a representable status, an output count at most `M` and a normal native return with the same status, all `M` array elements and count. Require the native execution to preserve the entry input, stay within the declared workspace and return stack, and perform no external operation. A nonzero status is an ordinary returned value. A false entry requirement excludes that input from the ordinary source domain and defeats this stronger total exchange claim.

### Replaying a path

1. Require `0 ≤ n ≤ N`. Give each input position below `n` a distinct free byte. They can take equal values. Evaluate the source with the [reference rules](execution.md#what-a-call-means), including private calls, independently of the native traversal. Read `result` as a status, exactly `M` terms and a count at most `M`. A literal term denotes that byte. `(input i)` denotes the original byte at position `i < n`. Compare the claimed result with both computations.
2. Model all legal placements under the exchange convention, using disjoint text, workspace and return stack ranges with valid nonwrapping addresses. Start with the specified zero fill, registers, direction flag and host return address. Treat unspecified machine state as arbitrary. Assume ordinary uninterrupted instruction execution and a conforming host. Count neither the host's own frames nor the cost of delivering the result in the image's bounds.
3. Decode the actual text starting at `E`. Follow the supported [instruction forms](bootstrap-emitter.md#instruction-templates) with their exact widths, flags, addressing and relative targets. Check whole accesses before use, including padding. Fetch only from text, keep ordinary data accesses in the workspace and use the stack only for matching calls and returns. Track each return address. Reject a proposed derivation that relies on unavailable state, an undecided branch, an unsupported instruction or an unproved memory access.
4. After **every** conditional branch, unconditional jump, call and return, compare the actual successor with the next item in `next`. Include fall-through. Numbers are text offsets. Only the final return to the host consumes `host`. Check instruction boundaries, complete consumption and balanced returns. The list can never choose a branch.
5. Recompute `workspace` as the largest exclusive end offset touched by a native data access in the workspace, zero if none. Recompute `stack` as peak simultaneous bytes of return addresses, including the host's eight bytes. Check both exact observations and their declared limits. A completed path proves its case only if every step holds for every assignment and placement.

If control depends on a free byte, this single-path rule may be insufficient. Keep the case open or use another checked method, such as [complete enumeration](verification.md#initial-proof-rules). Sampling one representative cannot close the case.

### Replaying a counterexample

For `trap`, require `0 ≤ n ≤ N`, exactly `n` concrete bytes and a code from 67 through 71. Establish a normal source result. Replay the image from entry through the first trap and verify the designated site and code. Establish that the trace occurs in a legal initial state. This witness refutes normal return and therefore total exchange. A wrong site, an out-of-domain witness or a stopped replay supplies no such refutation. A returned status byte equal to the trap code is still a return.

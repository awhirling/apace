# APV 1 · Service evidence

Design draft for [APX 1](service-image.md). The [worked proof](service-evidence-examples.md) follows one writer through a short write, a wait and a commit. Three one-byte edits give counterexamples at different phases.

**Prove what the service asks for before considering how the outside world answers.** A writer at cursor 3 on `ok=12\n` must offer `12\n`. A writer offering just `12` can get the same one-byte answer and commit the same cursor. Comparing only the final state would miss the change.

## The claim

The first question is whether one native writer implements the source interaction for every permitted turn under the named host model. Call this claim `prefix_x86_64 0`. Use the [suffix writer source forms](service-build.md#first-reference-profile), the APX 1 x86-64 `service/0` convention, `prefix/0` values and [write protocol](effects.md#stream-output). It is a claim about the selected source, roots and complete image. A different emitter may satisfy it.

Let `M` be any message of exactly `N` bytes and `s` any committed cursor from zero through `N`. Include every legal initial machine state for **each fresh call**. Require normal, bounded, confined execution of every phase the host can invoke under this model. The observation includes the exact request or silence, saved value, continuation binding, returned result, successor state and disposition.

1. **Prepare.** At `s = N` require silence and result `(s, idle)`. Otherwise require site 0, the declared position of `tx`, protocol `write/0`, exactly the bytes `M[s:N]` in order, saved cursor `s` and the source-selected resume. Compare the full returned frame and resolve the site through the actual directory. No reply is in scope yet.
2. **Wait.** Freeze that observation. The host retains the original message, slot binding, image, saved value and resume row. An unresolved submission produces no program result. No guest instruction or stack needs to survive. A delay cannot select a different continuation.
3. **Settle.** For that one offer require the result for **every** legal answer. With `advanced`, progress `p` ranges from 1 through the offered count. With `blocked`, `closed` or `denied`, progress is zero. Denial is possible only before submission. Require the pinned resume to return `(s + p, status)`. No request may escape from resume. Silence skips this phase.
4. **Commit.** Pass the original `s` and the actual checked result to the pure commit. Require the same next cursor and disposition as the source. Check the [host transition](service-image.md#interpreting-a-return), including the readiness obligation after blocking. Never supply a guessed result to make commit succeed.

An input case covers arbitrary byte values, including repeated bytes. Distinct positions can hold equal values. Requiring the original head, offset and count as well as the normalized bytes prevents a coincidence on one message from justifying a different request.

### What the host supplies

Assume a running host honoring the [dispatch and settlement rules](host.md#one-turn-across-a-wait). It protects the committed state, admits only typed values, supplies fresh zeroed frames, validates the answer against the actual offer, pins the original binding and code, matches tickets, settles once and publishes commit atomically. The stream's report of an accepted prefix is a premise. A timeout, stale callback or impossible progress count is never a legal program reply.

These assumptions create separate deployment obligations. The claim supplies no live authority, provider correctness, eventual readiness, delivery to a peer, recovery after host loss or compatibility with a replacement. In particular, an unending sequence of blocked writes can preserve the claim.

## How a checker derives the work

Start from the request even with no evidence. Validate the canonical source under the specified language rules. Resolve the selected turn and commit together. Derive the issue occurrence, actual slot position, every declared limit including unused slots, saved type and private resume from source. Check the [image layout](service-image.md#reading-the-declaration), all bindings, target and representations independently. A changed limit can fail this comparison while leaving every reachable instruction unchanged.

Establish the source contracts separately. Check requirement definedness, nonempty domains, guarantee definedness even for typed results the body never produces, arithmetic safety, legality of each request, the resume requirement for all allowed answers and the commit requirement on both paths. For this family the [source arguments](service-build.md#replaying-the-decisions) reduce to integer inequalities, tag cases and equality of the selected range. Never assume a guarantee in order to justify its own removal.

Set `left = N − s`. For an answer let `r = s + p`. Derive the following groups, in this order, before reading any proposed split. Each positive path must cover its **whole** group. The counts below leave all `N` message bytes free.

| Key | Domain | Number of phase calls | Required output words |
|---|---|---:|---|
| `turn issue` | `s < N` | `N` | `1 0 s left s` |
| `turn done` | `s = N` | 1 | `0 s 0 0 0` |
| `resume 0` | All answers to the checked issue | `N(N+1)/2 + 3N` | `r status` |
| `commit partial` | Advanced, `r < N` | `N(N−1)/2` | `r 1` |
| `commit final` | Advanced, `r = N` | `N` | `0 0` |
| `commit blocked` | Blocked | `N` | `s 1` |
| `commit closed` | Closed | `N` | `s 2` |
| `commit denied` | Denied | `N` | `s 2` |
| `commit idle` | Silent result | 1 | `0 0` |

There are `N(N+1)/2 + 3N + 1` completed cases. Derive them by enumerating the legal progress counts **per cursor**. Counts alone cannot check coverage. At `N = 1` the partial group is empty by arithmetic. Require evidence only for nonempty groups.

An issued case needs its turn, resume and commit. A silent case needs its turn and commit. A checked commit path can remain useful on its own, but cannot supply its missing predecessors. Do not transfer coverage between equal-looking answers. Closed and denied have different origins even when their commit paths are identical.

## APV 1 on disk

Keep [APV 0](apv.md#apv-0-on-disk) for exchanges. Use one canonical ASCII list per line, one space between children and one LF after every record. The grammar wraps for readability. Braces indicate repetition.

```text
File      = Header LF { Attempt LF }
Header    = (apv 1 (source Digest) (image Digest) (turn Id) (commit Id)
             (model prefix_x86_64 0))
Attempt   = (evidence 0 (for Key) (by Path))
          | (evidence 0 (for Key) (counterexample Witness))
Key       = (turn issue) | (turn done) | (resume 0)
          | (commit partial) | (commit final) | (commit blocked)
          | (commit closed) | (commit denied) | (commit idle)
Path      = (path 0 (next { U32 } host) (words Term { Term })
             (workspace U32) (stack U32))
Term      = U32 | s | left | r | status
Witness   = (witness 0 (message Byte { Byte }) (cursor U32)
             (reply Answer) (words U32 { U32 }))
Answer    = none | advanced U32 | blocked | closed | denied
```

Use the [APV digest, ID and unsigned number conventions](apv.md#apv-0-on-disk). Hash canonical source and raw APX bytes, including the whole directory. Compare the header against independent expectations. Keep the APB outside this subject so the same claim can be checked for an image with no build history, including a diagnostic edit.

Use five words for turn and two for resume or commit. Bind `s` and `left` at preparation. Bind `r` and `status` only after the actual answer, or to `s` and `idle` on the silent commit. Status and disposition use the APX word codes. A turn term referring to a future answer is invalid.

Allow a subset of keys in strictly increasing table order, at most once per file. Reject malformed syntax, extra fields, duplicate keys, noncanonical encodings and trailing bytes. A malformed file contributes nothing. An unsupported model or proof rule supplies no derivation. A wrong path leaves its group open without discarding other valid attempts. Try alternatives in matching files independently.

Bound bytes, records, successor counts and total replay work. The first experiment allows 4,096 bytes per file and 64 numeric successors per path. Check lengths before allocation. Set a separate work budget across attempts. Exhaustion leaves the affected obligation open. Never treat a partial traversal as success.

### Checking a path

1. Reconstruct group members from the source, binding and protocol. For each member evaluate the reference operation and its contracts independently of native replay. Represent each message position by a free byte. Keep the cursor and reply concrete during finite enumeration. An unsupported dependency on a free byte leaves the path open unless justified for all assignments.
2. Start from the actual directory entry under the [APX phase convention](service-image.md#calling-one-phase). Model every legal placement of disjoint text, workspace and return stack. Initialize only defined registers and inputs. Treat other machine state as arbitrary. Clear the whole workspace before each call. Discard the previous call's flags, registers, stack and scratch.
3. Decode the actual instructions and check boundaries, operand widths, flags, nonwrapping addresses and whole accesses. Require confined control flow, preserved inputs, matched returns and no other effects. As in [exchange replay](apv.md#replaying-a-path), check `next` after every control transfer including fall-through. Use text-relative offsets. Only the final matched return consumes `host`. Evidence cannot direct execution. Require exact list consumption.
4. Require `workspace` to equal the largest exclusive end of any native workspace access on this path, zero if none. Require `stack` to equal the peak live return bytes including the host return. Check both against the corresponding entry's limits. The host still reserves the full declared frame even if the code leaves part of the output zero.
5. Compare every returned word with both the reference result and the evaluated terms. Check tags, inactive fields and all host validation conditions. At an issue compare the original message range and pinned continuation **before** expanding replies. At a later phase use the checked prior output. All members must match the same proposed path and bounds.

### Checking a counterexample

Use exactly `N` concrete message bytes and an admitted cursor. Require `none` for a turn observation or a silent commit. For a resume or issued commit require one legal answer to the matching request. Derive the key from the source case, never from the candidate's incorrect result.

Replay from the turn, even for a commit witness. Establish agreement and legal host transitions up to the named phase. Establish a legal initial machine state and the actual returned words at that phase. Require exact agreement with the witness words and a difference from the required words. A witness can identify an invalid frame before the host rejects it. Never feed that frame to the next phase. This first rule handles returned-word mismatches. Traps or missing termination need a different argument.

A stale image digest, impossible reply, earlier disagreement, invented output or unsuccessful replay cannot refute the named claim. A valid witness refutes the universal interaction claim for that subject. It need not refute an independent storage bound. Use the [APV decision rules](apv.md#checking-a-release) for missing coverage and contradictory results.

## From one turn to a stream

Use state induction to lift a complete turn argument to any finite history on one exclusive stream. Assume every new head starts at zero. Keep an ordinary mathematical count of the confirmed prefix for that head. It is independent of the program's state.

| Boundary | Required invariant |
|---|---|
| Between turns | The confirmed prefix is exactly `M[0:s]`. |
| Submitted, no answer | The committed cursor stays at `s`. Hold the exact offer and prohibit a second submission. Actual external progress may be unknown. |
| Answer recorded, before commit | The confirmed prefix ends at `s + p`. The committed cursor is still `s`. Only the pinned continuation and commit can finish this transition. |
| After commit | `again` restores the invariant at `r`. `complete` releases a fully confirmed head and resets to zero. `fail` preserves the unfinished head and stops. |

An advanced answer appends exactly `M[s:s+p]`. A zero-progress answer appends nothing. A fresh readiness signal can enable another attempt after blocked. It cannot itself append bytes. A pause cannot turn a recorded answer into a committed cursor. Apply the induction across a replacement only with a separate [handover argument](host.md#changing-owners) preserving these facts. If the host assumptions fail, stop applying the argument and preserve uncertain work.

## Joining a service build

For a build decision, independently bind the complete [APB 1](service-build.md#apb-1-on-disk), its recipe, plan, source, roots and raw image. Require the same subject as the evidence. Reconstruct the [check inventory and justifications](service-build.md#replaying-the-decisions) from the source and native uses. Record exactly which conclusions discharge which obligations.

For example, the positive paths cover the resume addition only on legal answers. They never exercise a carry out of a 32-bit word. A claim that the emitted entry rejects **every** out-of-domain sum also needs an argument about both failure branches. Likewise, the observed workspace peak does not establish the host's inbox or settlement budget. Keep those questions open until separately answered.

Report the subject, assumptions, covered groups, first disagreement or missing case and any outstanding requirements. A complete interaction proof supplies one part of a [service release decision](service-releases.md#qualifying-the-writer). The [worked release](service-release-examples.md#check-the-selected-programs) checks the entry guards separately.

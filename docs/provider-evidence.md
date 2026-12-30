# APV 2 · Provider evidence

Design draft for [providers on Abide](providers.md). The [worked proof](provider-evidence-examples.md) checks a three-byte stream and reproduces three failures in edited implementations.

**Check the change to the destination independently of the answer given to the host.** If the queue stores `ok!` and reports three bytes for `ok=`, both the answer decoder and the writer can be correct. A checker needs an observation of the queue to catch the substitution.

## What needs evidence

Start from the issued [provider requirement and selection](providers.md#three-things-to-identify). Resolve the protocol, acceptance point, ordering, permitted failures, limits, dependencies and allowed premises before looking at any proposed proof. Derive separate claims for each part of the path.

| Claim | Required connection |
|---|---|
| Service | [APV 1](service-evidence.md) relates the writer to the exact offer and its behavior under every legal reply. |
| Provider | Relate the selected implementation's actual state changes, answers and waits to the required stream. Include actions by the peer. |
| Adapter and host | Check the [adapter decisions](adapter-evidence.md) and their execution. Show that the offer reaches that implementation once, the reported answer reaches the matching operation, release and lifetime rules hold, and readiness and accounting survive races. |
| Deployment | Match the selected code, configuration and lower providers. Establish confinement, budgets, current authority and exclusive ownership of the intended destination. |

Keep the conclusions separate. For example, an adapter may translate every count correctly but keep a pointer past release. An isolated process can still answer falsely. A model checked against its own queue cannot supply evidence about an unrelated socket.

## The first claim

Call the first question `queue_write 0`. It concerns a canonical [Apace program](bootstrap-profile.md), its one `run` entry and the fixed [serial queue contract](provider-examples.md#one-step). The model fixes the configuration, including the three cells, six-byte offer ceiling, private state, commands, [completion encoding](foreign-examples.md#settling-a-foreign-write) and acceptance at queue publication. The source has no external imports. This is a source claim. It can be checked before choosing a native build.

For **every** exchange of zero through fourteen bytes, pass those bytes followed by zero padding and the actual length. Require the source and its invoked predicates to return normally. The output has status, twelve storage bytes and a count. Compare only the published prefix. The checker derives the following obligations.

- A malformed frame or disallowed command must return status 1 and count zero. The model leaves the old state in place. Refusal of a test command supplies no stream reply.
- A successful step must return status zero, exactly seven state bytes and exactly the permitted answer. Require a valid successor. Compare the closed flag, watch state, occupied bytes in dequeue order and complete answer. Ignore unused cells and allow any valid head placement representing that sequence.
- For an open queue of size `n` and legal offer `B`, independently derive `p = min(length(B), 3 − n)`. If positive, the new queue must equal the old queue followed by `B[0:p]`. Require a report of exactly `p`. If full, require blocking and a watch due. Closure takes precedence over fullness. Neither outcome can append bytes.
- A drain returns and removes the first occupied byte when present. Closing preserves all unread bytes. Arming, latching and consuming readiness preserve the bytes and follow the watch rules. A due watch must notice room or closure on arming, even if the change preceded the arm.

The private exchange contract is stronger than the general write protocol. A provider that copies one byte where two fit can violate this model while implementing a legal short write under a different selection. Name the precise claim that failed.

## Deriving the cases

Make the input split independently of the evidence. Each row covers a set of concrete inputs. Give each unconstrained byte its own origin. Distinct origins may hold equal values.

1. For lengths 0 through 7 keep every supplied byte free. These eight rows must refuse.
2. For longer frames split each control byte into individual legal values and one remaining interval. Head has four classes, size five, closed three and watch five. Check the resulting 300 combinations. Watch 0 or 1 is always possible with legal fields. Watch 2 requires open and full. Watch 3 requires closure or space. This leaves 72 valid combinations. For each of the 228 invalid combinations and seven lengths keep the entire remaining input free.
3. For each valid combination at length eight split the command into `D`, `C`, `A`, `N` and all other bytes. At each length nine through fourteen split it into `W` and all other bytes. Keep the three cells and any data bytes free. Reject an ill-shaped command even if its first byte names a real operation.

These disjoint rows cover the whole input domain. Of 2,828 rows, 720 have a valid frame shape, including 387 commands disallowed in their current state. The other 2,108 cover framing. Use the following key order.

| Key | Rows | Selection |
|---|---:|---|
| `advance 1`, `advance 2`, `advance 3` | 24, 18, 12 | Open with space, by independently required count |
| `blocked`, `closed` | 18, 72 | Full open queue, or closed queue |
| `drain byte`, `drain empty` | 54, 18 | Occupied or empty before draining |
| `close` | 72 | Close, including repeated closure |
| `arm`, `consume` | 24, 21 | Watch due or latched respectively |
| `refuse` | 387 | Write with a watch, arm without a due watch or consume without a latch |
| `framing` | 2,108 | Short frame, invalid state or wrong command for the length |

## APV 2 on disk

Use the [APV conventions](apv.md#apv-0-on-disk) for canonical lists, numbers, IDs and digests. One ASCII record per line with a final LF. Braces denote repetition. Parentheses around a key are literal.

```text
File     = Header LF { Attempt LF }
Header   = (apv 2 (source Digest) (entry Id) (model queue_write 0))
Attempt  = (evidence 0 (for (Key)) (by Rule))
         | (evidence 0 (for (Key)) (counterexample Trace))
Rule     = (origins 0 (queue Base { Input }) (watch Update) (reply { Term }))
         | (reject 0)
Base     = prior | tail
Input    = b0 | b1 | b2 | b3 | b4 | b5
Update   = stay | due | notify | check | clear
Term     = first | Byte
Trace    = (trace 0 (events Event { Event }) (returned Byte { Byte }))
Event    = (write Byte { Byte }) | (drain) | (close) | (arm) | (consume)
```

Match the digest of the entire canonical program, entry ID and model to the issued claim. Use a subset of the table keys in strictly increasing order. Reject duplicate keys, extra fields, out-of-range values, noncanonical bytes and trailing data. A malformed file contributes nothing. An unsupported version supplies no derivation. Keep well-formed but unsuccessful attempts local to their keys.

Limit the first experiment to 16 files of 4,096 bytes each. An origin rule has at most three appended positions and five reply terms. A trace has one through sixteen events, one through six bytes per write and seven through twelve returned bytes. Bound source size, evaluation work and aggregate replay independently. Exhaustion leaves affected claims open.

### Checking origins

Start from the actual entry. Resolve calls by binding, evaluate requirements and guarantees, and check arithmetic, indexing, loops and selected branches using the [source rules](bootstrap-profile.md#types-and-execution). A copy preserves the identity of its input position. A constant stays a constant. Resolve a comparison on a class only when it has the same truth value throughout. A branch on an unconstrained byte needs a further checked split or another argument. A convenient sample cannot choose that branch.

Interpret `prior` as the old occupied sequence and `tail` as that sequence after removing its first byte. Append the listed offer positions in order, counting from zero. In the reply, `first` denotes the old first byte. A missing byte makes the attempt fail. For watches, `stay` preserves the state, `due` sets 1, `notify` changes 2 to 3 and preserves other states, `check` sets 3 when ready and 2 otherwise, and `clear` sets 0. The command determines closure.

Compare these predictions with both the source observation and the independently required transition for **every row of the key**. For `reject` establish refusal on every row. No proposed term directs execution. Cover a key only with a complete derivation. Combine keys across files for the same subject. A failed prediction gives no negative verdict.

### Checking a trace

Start with seven zero bytes. Derive the input for each event from the actual prior output. Require a legal successful command and agreement up to the last step. No event may follow a settled `closed` write in this rule. The trace cannot supply a private starting state, callback or expected key.

At the last step derive the key from the required transition. Require a successful source return and an exact match of the submitted `returned` bytes with its published prefix, including the physical state. Require an observable disagreement with the contract. A different unused cell alone is insufficient. This rule covers bad successful returns on legal histories. A trap, invalid frame or other failure needs its own argument.

Apply the [ordinary decisions](apv.md#checking-a-release). A checked counterexample refutes the universal claim. Without one, missing coverage yields `unknown`. Complete coverage establishes the claim under its assumptions. Contradictory checked results for the same claim stop qualification.

## From the queue to a deployment

Induct from the empty state. Let `D` be the drained bytes and `Q` the occupied sequence. Each advancing publication extends `D ++ Q` by precisely the reported prefix. A drain moves a byte across the boundary inside that concatenation. All other steps preserve it. This remains true when a peer drains before the report reaches the host.

To join the [provider stream claim](providers.md#establishing-the-stream-claim), require the adapter to publish the returned state exactly once, release the offer before reporting, protect the pending answer and prohibit another submission until settlement. Before publication the outstanding contribution is empty. From publication to settlement it is the published prefix. Settlement moves that prefix into the host's confirmed history once. A timeout has no such effect. Preserve the same queue and pending readiness across an authorized transfer.

For a native selection, also bind the actual build, loaded implementation, dependencies and settings. Require evidence that execution implements the checked step, that the adapter enforces the ordering above and that the observed queue really is the selected destination. Record remaining policy-authorized premises explicitly. A missing connection leaves [service qualification](service-releases.md#qualifying-the-writer) incomplete. A rule for a destination with different semantics needs its own model.

Retain the subjects, covered keys, witnesses, assumptions and dependencies of each conclusion. A new build can reuse an unchanged source proof. It needs its own connection to those source semantics. A policy change can withdraw reliance on a native provider while leaving the queue argument intact. No APV grants a live binding.

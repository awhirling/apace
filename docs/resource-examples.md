# Apace 0 · Resource accounting cases

Design fixtures for [resource accounting](resources.md). Use the existing source files and service protocols. The frame sizes, pool policies and limits below are test inputs for a future checker. They make no performance claim about [compiler B](../compiler/readme.md).

## Four reads or forty-one

Use [lower_bound](recursion-examples.md#the-first-position-at-or-above-a-key) with the [short_search budget](resources.md#a-checkable-budget). Take eight zeros and key zero. Every pivot comparison selects the left prefix. Count `at` operations across the complete invocation.

| Length at entry | Body | Requirement | Guarantee | Combined |
|---:|---:|---:|---:|---:|
| 8 | 1 | 14 | 8 | 23 |
| 4 | 1 | 6 | 4 | 11 |
| 2 | 1 | 2 | 2 | 5 |
| 1 | 1 | 0 | 1 | 2 |
| 0 | 0 | 0 | 0 | 0 |
| **Total** | **4** | **22** | **15** | **41** |

For each nonempty call of length `m`, the body reads the pivot once. The requirement reads two neighbors for each position except zero. The guarantee reads each position once. The combined charge is `3m − 1`. The empty case has no reads. Neither slicing nor the checker evaluating the budget adds a reference `at` event.

For an upper bound use the largest possible child length.

```text
B(0) = C(0) = 0
B(m) = 1 + B(floor(m / 2))
C(m) = 3m − 1 + C(floor(m / 2))    for m > 0
```

Both bounds are nondecreasing. A right child can only be shorter than or equal to the left child. The all-zero example attains both bounds. This establishes the maxima for **all** sorted byte slices of length at most eight without enumerating the whole domain.

| Requirement on the same domain | Decision |
|---|---|
| `(body reads) ≤ 4` | Established. |
| `(combined reads) ≤ 40` | Refuted by eight zeros and key zero. |
| `(combined reads) ≤ 41` with only the coarse bound `6m` | Unknown from that argument alone. At eight it gives 48. The recurrence above establishes 41. |
| At most four physical loads in an optimized build | Unresolved by these counts. Check the actual lowering, adapter and retained checks. |

The coarse bound follows by summing lengths down the path, which gives at most `2m`. For a variable budget use `(at_most (product 6 (len xs)))` in the clause for combined reads. The exact count on the longest left path at the largest `u32` input length is 25,769,803,642. A checker using a `u32` accumulator could approve a false bound.

### Finite replay

Use the [recursion fixture's alphabet](recursion-examples.md#finite-reference-checks). Check the budget domain independently against sortedness on all 87,381 sequences of lengths zero through eight. For each of the 495 admitted sequences try all 256 keys. Count events by evaluating the expressions and compare each trace with the recurrence bound. Expect 126,720 calls at the root, 3,490,176 combined reads overall and 6,575 calls exceeding 40. These totals are regression checks for this finite workload.

## Two searches on one stack budget

Take a parent running `(par left right)` where each arm does the search above. Give the parent one 64-byte frame through the join and each active search invocation one 64-byte frame. Each arm can reach five active calls. The inputs are read-only and the scalar results fit in the parent's frame. The subject is the total live frame storage across workers. Budget scheduling metadata and other pools separately.

| Plan | Peak schedule | Frame bytes |
|---|---|---:|
| One worker, left then right | Parent plus one chain of five | 384 |
| Overlap allowed on two workers | Parent plus both chains of five | 704 |

The second plan allows both workers to pause at their empty calls. This is a reachable peak. With a 512-byte shared budget the serial plan fits and the overlapping plan fails. If overlap is only a guess, 704 is a conservative estimate until a legal schedule demonstrates it. Each plan still makes at most eight body reads. Counting only the longer arm understates total work.

Use a different claim to limit each worker's own stack. Include the waiting parent's frame wherever it actually lives. Under either plan keep a result's backing until the join if a future version returns a slice.

## Growing a vector

Take a [byte vector](dynamic-ownership.md#operations) with logical limit 64. Start empty. In this test plan the first push allocates one payload byte. A push into a full block doubles capacity, copies the initialized bytes, releases the old block and writes the new element. Reuse the current block on all other pushes. No sharing or relocation in place. Count destination bytes written in the payload pool, including copies. Allocator metadata, source reads, final publication and cleanup need separate costs.

| Successful pushes so far | Current block | Peak live bytes so far | Bytes written so far |
|---:|---:|---:|---:|
| 0 | 0 | 0 | 0 |
| 1 | 1 | 1 | 1 |
| 2 | 2 | 3 | 3 |
| 3 | 4 | 6 | 6 |
| 32 | 32 | 48 | 63 |
| 33 | 64 | 96 | 96 |
| 37 | 64 | 96 | 100 |
| 64 | 64 | 96 | 127 |

At push 33 the old 32-byte block is still live when the new 64-byte block arrives. Relative to that starting occupancy, allocating gives `(d, p) = (64, 64)` and releasing gives `(−32, 0)`. [Composition](resources.md#combining-costs) yields `(32, 64)`. Add the initial 32 for the 96-byte peak. A 64-byte pool cannot support this plan, even though the result fits. A fixed destination of 64 bytes is a candidate alternative.

For append-only sequences, let `P = max(0, 2 × length − capacity)`. The initial potential is zero. Check each successful push.

- The first writes one byte and raises the potential to one.
- With spare space, one byte is written and the potential increases by at most two.
- Growing from a full block of size `k` writes `k + 1` bytes. The potential changes from `k` to two.

Thus the total through `n` successes is at most `3n`. A 65th attempt refuses at the logical limit. It adds one source `pushes` event, zero `appended` elements and zero payload writes. It still consumes execution work. A budget of three payload writes **per push** already fails on push five. If a service spreads these pushes across phases, it must carry the potential along with the state or prove a new starting bound.

## Sending six bytes

Use one head of the [two-place writer](environment-examples.md#a-partial-response-and-a-concurrent-edit). The message has six bytes. Each attempt offers the entire unsent suffix. The following are deployment clauses. `writer`, `six_bytes` and `tx` are issued handles for the instance, the input window and its stream slot. The window permits every legal protocol reply.

```lisp
(budget delivered
  (subject (instance writer))
  (scope item)
  (domain six_bytes)
  (model protocol_0)
  (measure (accepted_bytes tx))
  (at_most (integer 6)))

(budget offered
  (subject (instance writer))
  (scope item)
  (domain six_bytes)
  (model protocol_0)
  (measure (offered_bytes tx))
  (at_most (integer 33)))
```

Accepted bytes equal the committed cursor plus any confirmed progress awaiting commit on the current attempt, until the item finishes. Record the final total against that work ID before resetting the cursor for the next item. Every advance is positive and at most the remaining length. Duplicate delivery never advances it twice. The first budget holds even if a reply never arrives. It places no minimum on delivery.

Try a denial of the first write. Preparation succeeded, so count one request and six offered bytes. The adapter received nothing. Count zero submissions and zero accepted bytes. A timeout after submission instead leaves one submission, an unresolved result and coverage for all six bytes.

The second budget fails. Six attempts blocked at the starting cursor can offer 36 bytes. Each retry needs a fresh readiness event. Readiness promises no progress. A single such prefix refutes the limit. Even an eventual-delivery assumption allows this prefix followed by a successful attempt.

### A conditional bound

For a **separate** claim, suppose the issuer has a supported adapter guarantee of at most `b` blocked replies per item. The base stream protocol supplies no such guarantee. Keep the writer and its protocol fixed across any handover. End this test at completion or failure, with no supervisory retry. For a message of length `n > 0`, each advancing attempt reduces the remaining length by at least one. An attempt that fails terminally or remains pending can occupy the last position in that decreasing sequence. Each blocked attempt adds at most `n` offered bytes.

```text
issues ≤ n + b
start and resume phases ≤ 2 × (n + b)
offered bytes ≤ n × (n + 1) / 2 + b × n
accepted bytes ≤ n
```

At `n = 6` and `b = 2` these bounds are 8 issues, 16 phases, 33 offered and 6 accepted bytes. Two initial blocks followed by six one-byte advances reach all four. This counts the writer's own dispatches. A bound on duplicate event processing, work in other services or elapsed time needs additional evidence. An unresolved operation can still wait forever.

Enumerate all ordered positive advances summing to six. There are 32 such sequences. Insert zero, one or two blocks before any of the advances, including twice at the same position. With `k` advances the number of insertions is `1 + k + k × (k + 1) / 2`. Expect 416 distinct successful histories. Also vary the final attempt of each distinct unfinished prefix. Try denial before submission, then separate runs with closure or an indefinitely pending operation after submission. Check every prefix and deliver a duplicate completion. Repeat without the limit on blocks to reproduce the failing prefix above.

### Work per dispatch

Give this test build a [weighted model](resources.md#target-and-protocol) for the writer's dispatches. Price a complete start at `5 + m` work units for an offer of length `m` and a complete resume at 4. Include checks, dispatch, queue operations, submission or denial, and commit in these prices. These are fixture values. A real build needs evidence for the code and providers implementing each phase.

Each dispatch fits 11 units under the base protocol. With the additional two-block guarantee the dispatch work for one item fits `8 × (5 + 4) + 33 = 105` units. The same two initial blocks and six one-byte advances attain both maxima. Removing the guarantee preserves the 11-unit bound while allowing arbitrarily many dispatches.

This measure excludes work outside dispatches. A budget for total item work must also cover admission, adapter work while waiting, notifications, any migration and cleanup. If the adapter can generate unlimited duplicate notifications charged to the item, even a limit on blocked replies leaves that total unbounded.

### A live quota

Give the stream a quota of six confirmed bytes. This trace has one writer and no prior admission hold. It reserves at submission. The monitor records confirmed spending `S` and outstanding coverage `H` independently of the writer's cursor.

| Event | Offered so far | S | H | Available |
|---|---:|---:|---:|---:|
| Submit six | 6 | 0 | 6 | 0 |
| Timeout, still unsettled | 6 | 0 | 6 | 0 |
| Confirm three | 6 | 3 | 0 | 3 |
| Duplicate completion | 6 | 3 | 0 | 3 |
| Commit, transfer to a new generation | 6 | 3 | 0 | 3 |
| Submit the remaining three | 9 | 3 | 3 | 0 |
| Settle as blocked | 9 | 3 | 0 | 3 |
| Commit, observe readiness and submit three | 12 | 3 | 3 | 0 |
| Confirm three and finish | 12 | 6 | 0 | 0 |

A second stream drawing from the same account cannot reserve even one byte while all six are held. If the first stream had guaranteed coverage through completion, its unspent balance would return to that promise after a partial advance. It would remain unavailable to competitors. The [two-place inbox's payload reservation](environment-examples.md#a-partial-response-and-a-concurrent-edit) is independent of this quota. To guarantee quota for two six-byte messages at once, cover twelve bytes. With only six, the deployment must allow the protocol's dispatch denial or provide stronger evidence about the admitted workload. It cannot return `full` for a vacant place.

## What an agent receives

For the failed offered-byte budget a focus response can return this compact witness. `six_blocks` identifies the replayable event sequence including the readiness signals.

```lisp
(finding offered
  (verdict refuted)
  (scope item)
  (unit bytes)
  (limit 33)
  (witness six_blocks)
  (observed 36)
  (accepted 0)
  (cursor 0))
```

Replacing the proof cannot make this witness disappear. Under the same delivery obligation, returning early after the fifth attempt would change the service. The agent can report the specific conflict and keep working on independent claims. An issuer can choose a different protocol or budget in one decision. A service that only needs bounded work per phase can require that property directly.

For the two-search case an agent with authority over scheduling can instead serialize the arms, recheck frame lifetimes and retry without changing the shared 512-byte limit. A previously verified count of eight body reads remains usable. A prior timing measurement on the parallel build does not.

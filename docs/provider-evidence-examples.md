# APV 2 · Checking a queue

The [first provider](provider-examples.md) has three cells. Its original tests use nine distinct byte markers. Consider an edit that stores `!` every time it sees `=`. None of the markers is `=`. The edit can pass all 720 marker cases while corrupting the writer's very first reply.

The [provider evidence rules](provider-evidence.md) let the checker leave every payload byte free and check a concrete failure independently.

## Follow one advance

Use the [canonical queue program](fixtures/provider/queue.apace) and the entry and model in the [complete proof](fixtures/provider-evidence/queue.apv). The checker independently expects the source and entry [pinned for this deployment](provider-examples.md#choose-the-boundary).

```text
(evidence 0 (for (advance 2)) (by (origins 0 (queue prior b0 b1) (watch stay) (reply 0 2 0 0 0))))
```

Start with the head at cell 1, one occupied byte, the stream open and no watch. Offer five bytes. Call the physical cells `x y z` and the offered positions `b0 b1 b2 b3 b4`. These names describe origins. They can all have the same value.

| Observation | Required | Derived from the program |
|---|---|---|
| Old occupied sequence | `y` | Read cell 1 |
| Accepted count | `min(5, 3 − 1) = 2` | Two iterations |
| First copy | Append `b0` | Write cell 2 |
| Second copy | Append `b1` | Wrap to cell 0 |
| New occupied sequence | `y b0 b1` | Read cells 1, 2, 0 from physical `b1 y b0` |
| Report | Two accepted | `00 02 00 00 00` |

The same rule must cover all 18 rows for this key. Each of the three head positions permits an empty queue with an offer of length two, or one occupied cell with an offer of length two through six. The internal physical ordering changes. The logical result always has the proposed origins.

The checker also needs every other [key](provider-evidence.md#deriving-the-cases). Omitting `arm` leaves 2,804 of 2,828 rows covered. Supplying just that key in another matching file closes the gap. Repeating a successful drain proof cannot close it.

## Replay three failures

Each case makes one private draft with [apace-author](../apps/author/readme.md). All three keep the same entry ID and change the canonical digest. Check each witness against its own draft. Begin with an empty open stream and derive each subsequent state by replay.

### The right count for the wrong bytes

The [copy edit](fixtures/provider-evidence/byte.change) inspects each incoming byte. Even if the positive file is relabeled for this draft, its origin rule cannot decide the comparison with 61 on a free byte. All 54 advancing rows remain open. That failed proof yields `unknown`.

Now try the [byte witness](fixtures/provider-evidence/byte.apv). Offer `ok=12\n`. The edited program succeeds with these twelve published bytes in hexadecimal.

```text
head size closed watch    cells        report
00   03   00     00       6f 6b 21     00 03 00 00 00
```

The report passes a count check. At offset two, the required byte is `3d` and the stored byte is `21`. The checker can now report `refuted` for this source. A witness claiming the last cell contained `22` fails replay.

### The right bytes for the wrong count

The [count edit](fixtures/provider-evidence/count.change) reports one whenever it copies two. The [trace](fixtures/provider-evidence/count.apv) first writes `o`. Next offer `k=12\n`. The queue now holds `ok=` but the second answer reports only `k`. One is a legal count for the five-byte offer. It disagrees with the two bytes actually appended. A writer following this report would offer `=` again.

### Losing a wakeup

The [watch edit](fixtures/provider-evidence/watch.change) arms without rechecking. The [watch witness](fixtures/provider-evidence/watch.apv) uses four actions.

| Event | Queue | Required watch |
|---|---|---|
| Write `ok=` | `ok=` | Absent |
| Write `12\n` | `ok=` | Due after blocking |
| Drain one | `k=` | Still due |
| Arm | `k=` | Latched because space is available |

The edited program returns watch 2, armed, instead of 3, latched. With no further activity the writer could stay parked. Remove the drain and watch 2 is correct. A checker must replay the lead-up to the failure.

## Run the checks

With [apace-author built](../apps/author/readme.md#build), run the [fixture](fixtures/provider-evidence/check.py) from the repository root.

```sh
python3 docs/fixtures/provider-evidence/check.py
```

The driver checks the four exact source identities and compiles each for static checks. It discards the products. A small [source evaluator](fixtures/provider-evidence/source.py) reads the canonical definitions, follows the actual uses and checks invoked contracts. The [queue model](fixtures/provider-evidence/queue_model.py) derives the cases and compares logical observations. The [evidence reader](fixtures/provider-evidence/evidence.py) validates each file, combines alternatives and reports coverage or a replayed failure.

The evaluator is restricted to those four checked programs and 1,024 expression visits per exchange. It has no rule for choosing a branch that depends on an arbitrary payload byte. The experiment checks the serial source claim. Native code, delivery of the recorded report, exclusivity and live deployment remain [separate obligations](provider-evidence.md#from-the-queue-to-a-deployment).

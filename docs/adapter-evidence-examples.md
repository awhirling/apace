# APV 3 · Checking the writer's adapter

Take the [two-line writer](host-examples.md#one-deployed-writer). The first three bytes of `ok=12\n` have settled and committed. The next offer is `12\n`. A notification now arrives with these five bytes in hexadecimal.

```text
00 04 00 00 00
```

Should the host ignore it, isolate the operation or record four bytes? **All three decisions are possible for this payload.** The answer depends on which call is pending.

| Context | First action | Final action |
|---|---|---|
| Different ticket | Ignore without reading | None |
| Matching ticket, release unconfirmed | Isolate without reading | Keep backing and holds |
| Matching released offer of three | Inspect five bytes | Isolate. Four exceeds the offer. |
| Matching released offer of six on a fresh run | Inspect five bytes | Record four and return the unused two bytes of quota. |

This last case exercises the full stream protocol. The [three-cell queue](provider-examples.md) itself cannot produce an honest four-byte advance. Adapter validation and provider truthfulness have separate proofs.

## Follow the controller

Check the [Apace source](fixtures/adapter-evidence/adapter.apace) against the [issued model](adapter-evidence.md#the-claim). The first two lines below identify the subject. The last line gives the proposed phase map in [reference order](adapter-evidence.md#apv-3-on-disk).

```text
entry     @389a13d6d8d05b251d1a89fbf857c86e
source    4222 hfefd470370af764a7d9389c55159c7ebf94812f82a87f94e4878c700786dd24f
states    0 1 2 3 4 5 6 7 8 9 10 11
```

Start in `open` with cursor three. Use decimal bytes for the private calls. Each output begins with the new phase. The remaining nine bytes are the observable action.

```text
submit     0 0 3 0 0 0 0 0 111 107 61 49 50 10
         → 1 1 0 3 49 50 10 0 0 0

return     1 2 0 0 0 0 0 0 0 0 0 0 0 0
         → 2 0 0 0 0 0 0 0 0 0

notice     2 3 0 1 1 1 1 5 0 0 0 0 0 0
         → 2 2 0 5 0 0 0 0 0 0

decode     2 4 3 0 0 0 0 5 0 4 0 0 0 0
         → 11 4 0 0 0 0 0 0 0 0
```

The host installed the pending record before sending the suffix. Returning from the provider left the three-byte hold intact. The notice authorized a single five-byte read. The host built the decode frame using **three from its pending record** and four from the reply. Preserve the three previously spent bytes, three held bytes, original cursor, code and work for reconciliation. A second notification reporting three cannot undo isolation.

## Check the whole relation

The [positive file](fixtures/adapter-evidence/adapter.apv) proposes one simulation. Each of twelve phases has 134 ordinary cases. Both phases capable of inspection have 96 additional decode cases. The checker must establish all 1,800 under a consistent mapping.

For example, omit `failed` and `isolated`. The other phases contribute 1,532 rows. A second proof covers the 268 terminal rows but swaps those two codes. Both terminal phases ignore every event, so their local proofs succeed. The first proof sends impossible callbacks to code 11. The second calls that code `failed`. Keep the proofs separate until they agree on the meaning of the successor. Repeating the terminal proof with the original map completes the simulation.

## Reproduce a disagreement

The [checks](fixtures/adapter-evidence/check.py) create each edit in a temporary draft, confirm its independent source identity and replay the matching witness. The original provider and service stay unchanged.

| Edit | First observable violation |
|---|---|
| [Ignore the start offset](fixtures/adapter-evidence/range.change) | [Submit](fixtures/adapter-evidence/range.apv) offers `ok=` in place of `12\n`. The count is still three. |
| [Ignore the ticket](fixtures/adapter-evidence/ticket.change) | A [stale report](fixtures/adapter-evidence/ticket.apv) requests five bytes of reply memory. |
| [Skip release](fixtures/adapter-evidence/release.change) | A [current report](fixtures/adapter-evidence/release.apv) requests one byte without establishing release. |
| [Check against six](fixtures/adapter-evidence/limit.change) | The [oversized count](fixtures/adapter-evidence/limit.apv) above records four against an offer of three. |
| [Drop the wait at commit](fixtures/adapter-evidence/wake.change) | A [fresh wake after transfer](fixtures/adapter-evidence/wake.apv) is ignored. |

The last trace takes seven events. Submit the suffix, receive an inline blocked reply, return, claim the resume, commit, move the owner, then deliver a current wake. Both implementations emit the same actions through the move. At commit their private states diverge. Only the seventh event exposes the disagreement. The witness names the ignored wake. It never supplies a phase or decoder input.

## Run the checks

With [apace-author built](../apps/author/readme.md#build), run this from the repository root.

```sh
python3 docs/fixtures/adapter-evidence/check.py
```

The driver pins and type-checks the controller and five drafts. The [shared evaluator](fixtures/provider-evidence/source.py) interprets the canonical source with at most 1,024 expression visits per call. The [reference transitions](fixtures/adapter-evidence/adapter_model.py) derive the cases and expected actions. The [evidence reader](fixtures/adapter-evidence/evidence.py) checks proposed relations and failures. The checker never launches emitted code.

The [concrete examples](fixtures/adapter-evidence/examples.py) also connect the two Apace models. Delay the first report, block on the full queue, drain one byte before arming, and transfer while parked. Deliver a stale signal followed by the current one. The three advances of three, one and two bytes must drain as `ok=12\n` with six spent and nothing held.

Finally run the [foreign notification sweep](foreign-examples.md#settling-a-foreign-write) for six offer lengths, all 256 tags and ten payload shapes. Expect 21 advances, six blocked, six closed and 15,327 isolated operations. Insert a stale notice before and a duplicate after each case. Neither can authorize a read. These examples exercise the model. A real callback path still requires the [native deployment checks](adapter-evidence.md#joining-the-live-path).

# Apace 0 · Qualifying the writer

Two runs produced the same [APB 1](fixtures/service-build/writer.apb) and the same [APX 1](fixtures/service/writer.apx.hex). The [service release model](service-releases.md) lets them share the [interaction argument](fixtures/service-evidence/writer.apv) and still reach different decisions after a builder loses authority.

This is a local simulation. The signatures use disposable test keys under one controller. No key has authority over Apace. Nothing was publicly released, installed or activated.

## Choose the request

Use a fresh test project with the following independent inputs. The versions share a target, accepted source, roots, recipe and deployment requirements.

```text
project     @e9a35746569dc68e51b8b17c8720aa79
target      service_x86_64 0
turn        @be1846a3ca87418fb34ed07cef5ed514
commit      @8a8c2c5849bd4b688d9cd2aa03a8c697
recipe      hc4cedd6539b73ed3ec89db032858af30a88f8a3f85407baa46cbc1ac7054d613
0.1.0 → A   448 h5f2c2e2f95c459ef41c93ada3b0fab6ac2669f4352db49139451a4778c737521
0.1.1 → B   448 h9478478d782805cfbba4b1acba435a735ed4f54fb8c24a2275aa7c0b4a8051a3
```

Use the direct issuer and public key pins in the [fixture checks](fixtures/service-release/check.py) as local policy revision 1. Authorize A and B to report builds under this exact recipe. Authorize the publisher to select it for versions 0.1.0 and 0.1.1. Require current authority, a fresh local reproduction, the source and entry arguments below and complete APV 1 interaction coverage. Accept the test checker and reference rules for this exercise. Rely on no signing time, historical tool identity or independent operator claim.

In the normal inventory, [0.1.0](fixtures/service-release/old.apa) selects [run A](fixtures/service-release/built_a.apa). [0.1.1](fixtures/service-release/new.apa) selects [run B](fixtures/service-release/built_b.apa). Keep the [competing publication](fixtures/service-release/fork.apa) outside that inventory until the conflict test. These fixtures represent different views. A real reader must consider every eligible selection in its required inventory and protected history.

### Bind the use

Use the [two-place writer](host-examples.md#one-deployed-writer) under a model host. One instance accepts exactly six immutable bytes per message from the designated reply producer. Keep FIFO order including the active head. Start at cursor zero. Bind slot 0 exclusively to this client's model stream using `write/0`. Allow six bytes per request and twelve confirmed bytes across both generations. Close ingress after the two lines for this exercise.

Assume the [host contract](service-evidence.md#what-the-host-supplies), one serial worker, backing release at settlement and an adapter capable of all legal answers. Require preservation of accepted prefixes over every finite history. There is no deadline or unconditional delivery requirement. A different provider needs its own checked guarantees.

Reserve the following value and invocation storage together for the instance.

| Allocation | Bytes |
|---|---:|
| Two padded six-byte heads, including the claimed one | 16 |
| Committed cursor | 4 |
| Pinned site, start, count and saved cursor | 16 |
| Completion outside the inbox and result for commit | 16 |
| Largest workspace and return stack | 32 + 8 |
| **Total** | **92** |

The model separately supplies code mappings, queue envelopes, operation identities, scheduler, adapter and other host storage. Only the listed category has a 92-byte limit. Transfer the immutable payload blocks in place. Verify capacity for both code holds and any temporary overlap separately. Budgeting only the steady-state values cannot establish a safe switch on a physical host.

## Check the selected programs

**Origin.** Verify the [APA 1 statements](service-releases.md#apa-1-for-service-builds) with the issued keys and match the full signed build objects. The two observed runs used separate temporary directories. Each rebuilt the 217-byte plan, 331-byte image and 834-byte record. Both matched exactly. The reference steps give no account of the original hand assembly.

**Source and build.** Accept the [three canonical definitions](fixtures/service-build/writer.apace) as the requested snapshot. Check the [source argument and eleven check dispositions](service-build.md#replaying-the-decisions). Reproduce the [full record](service-build-examples.md), including the binding from source byte 1773 through issue site 0 to resume row 2. Reconcile every reported failure branch with the actual target at file byte 140.

**Entry guards.** Interpret the inspected instructions with unsigned word comparisons. For turn the comparison rejects exactly cursors above six. For resume a carry means the mathematical sum exceeds the word range. Without carry the low word is the sum, and the next guard rejects it above six. Together these guards accept exactly sums through six.

For commit let `s` be the old cursor and `r` the result cursor. The first guard rejects `r > 6`. At `s = 6`, require equal cursors and idle. Otherwise require advanced with `r > s`, or blocked, closed or denied with `r = s`. These tests also exclude every `s > 6`, even without a separate branch for that condition. The fixture compares the source and machine predicates on all five typed statuses and both cursors from zero through eight. This covers the comparison outcomes because the tests use only six, equality and the order between the cursors. Two representatives above six suffice for both orders and equality.

**Interaction.** Check the exact APV subjects and replay all [40 completed cases](service-evidence-examples.md#why-forty-cases-suffice) with arbitrary message bytes. The [disabled carry branch](service-evidence-examples.md#a-missing-guard-that-all-forty-cases-miss) passes those paths under its changed identity. It fails the entry check above and could never substitute for the selected image.

Both releases qualify for this model use under policy 1. The source, image, build checks and provider assumptions can be shared. Each selected run needs its own valid chain of authority.

## Switch after three bytes

Under policy 1 compare A to B for the same instance, route, stream and provider. The program and use are unchanged, so identity transfer preserves the head meaning, state and all remaining requests. Require the same destination, at most two unfinished messages, no unsettled or uncommitted operation and the existing quota account at transfer.

1. A submits `ok=12\n`. Request a pause. B qualifies for replacement but the host waits for settlement.
2. Three bytes are confirmed. The stream has accepted `ok=`. The quota has nine bytes left and the old committed cursor is still zero. B must wait for A's resume and commit.
3. At cursor 3 the host can recheck both generations, current authority, holds, reservations and live predicates. Transfer both messages and the quota once. B may offer only `12\n` from this head. It has no right to reset the quota.

The [host cases](host-examples.md#the-point-where-replacement-becomes-safe) follow the transfer through a blocked attempt and completion of the second line.

At step 2 the operator can see both decisions together. These handles refer to the exact local records above. The host observation expires as soon as the owner advances.

```lisp
(decision (selection run_b) (policy 1) (use client_replies)
  (outcome qualified) (transfer_from run_a)
  (conditions same_destination identity_state (backlog_at_most 2)))
(replacement (from run_a) (to run_b) (owner 1)
  (status waiting_for_commit) (cursor 0)
  (recorded advanced 3) (quota (spent 3) (held 0)))
```

## Change one condition

Start each row from the normal inventory and policy 1 unless stated otherwise.

| Change | Finding |
|---|---|
| Add the competing publication of B as 0.1.0 | `conflict` for 0.1.0 despite identical products. Preserve both histories. Changing the version in its signed body invalidates the signature. |
| Revision 2 withdraws A's build grant | 0.1.0 is `rejected` for new reliance. 0.1.1 remains `qualified`. The old binding survives, so the competing selection would still conflict. |
| Omit provider guarantees or the only proof of denial | `incomplete`. For the missing proof, 34 of 40 interactions remain covered. |
| Permit at most five bytes per request or 91 value and invocation bytes | `rejected` for this use, even when only three message bytes remain. |
| Required capacity temporarily unavailable, or live grant too narrow | The release can remain qualified. Refuse admission before pausing the owner. |
| B would write to another client's stream | Refuse transfer even with identical signatures, limits and layouts. A fresh instance for that client needs a separately qualified use. |

## Run the cases

```sh
python3 docs/fixtures/service-release/check.py
python3 docs/fixtures/host/check.py
```

Run from the repository root with OpenSSL supporting Ed25519 and the [host model prerequisites](host-examples.md#run-the-writer-model). The first script checks the signed links, rebuild, retained guards, evidence, resource arithmetic and policy cases for the fixed writer. The second exercises live transitions in a separate model. Neither script installs a service, runs the submitted image or establishes the guarantees of a real provider.

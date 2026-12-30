# Apace 0 · Qualifying the reversal program

The [release decision](releases.md) changes when the project withdraws build authority. With the first authority snapshot the selected APX build qualifies for the experiment. After the second snapshot the same selection fails the builder requirement. The program still reverses every admitted input.

This is a simulation with disposable keys, a test clock and one operator. It uses the [development seed](../bootstrap/seed/0/readme.md) and a small reference model. No key here has authority over Apace. Nothing was published, installed or activated.

## Choose the request

The [earlier signed release](apa-examples.md#follow-the-selection) selects Linux ELF. The [exchange evidence](fixtures/reverse.apv) describes an APX image. Both builds use the same source and plan. Trying to qualify one with the other's evidence fails at the image identity. Use a separate test project for the APX run.

For this exercise take the following values as local inputs. Outside the exercise the requester must supply them independently of the submission.

```text
project     @1252657d60bc5981aae6f4d1828782ac
version     (0 1 0)
target      exchange_x86_64 0
entry       @be55317a27744f08a522b08f10bb2f76
recipe      hafe0f83d7f2f4f9cb437ad33af58fcf4b04f4de954696f468e78a1aa8dcd694c
selection   449 h145ba4635ad09438d6e68584e5f1fcc9fc8df01923bfc183bf731258af4ed5ba
trust 1     hf82168848d8246de446758457b902a5b60f97f7a6897cd285c14f3eac6e03436
```

Use revision 1 of the following test policy.

- **Use.** One isolated exchange at a time. Require normal return with status zero and the reversed input for every string of zero through two bytes. Preserve the input, allow no external operations and limit workspace to 60 bytes and return stack to 16 bytes per call. The host supplies the [exchange convention](apx.md#calling-the-entry) and its own storage.
- **Source.** Take the [851-byte program](fixtures/reverse.apace) as the authorized first snapshot. Check both definitions under the bootstrap profile. There is no predecessor, dependency selection or requested change.
- **Build.** Require the pinned planner, reference APX emission, all checks retained and a fresh local match of the full build. Accept the experimental source evaluator and [path rule](apv.md#replaying-a-path) for this fixture. No general compiler or checker qualification is assumed.
- **Origin.** Require an eligible publisher, the exact eligible build it selects and an eligible reproduction of the same APB. Allow one controller for all roles. Accept the pinned tools and rules without a claim about earlier history. Consult only the test project's saved selections and the three APA files below.
- **Time.** Begin with [revision 1](fixtures/release/1.trust) at simulated second 100. Require both root signatures and an unexpired head. The experiment permits offline reliance until expiry or an earlier accepted update. Test [revision 2](fixtures/release/2.trust) separately as a subsequent update.

## Follow the signed build

1. Check the enrolled digest over the first snapshot's body and verify both root signatures. Check the issuer, key and exact permission for each event. Use the recipe **line including LF** for the builder and publisher grants.
2. Follow [release.apa](fixtures/release/release.apa) to all 449 bytes of [build.apa](fixtures/release/build.apa), including its signature. It names the 1,062-byte [build record](fixtures/reverse.apb). Match the source, entry and target. Compare the binary image decoded from [reverse.apx.hex](fixtures/reverse.apx.hex).
3. Check [rebuild.apa](fixtures/release/rebuild.apa) against the same full APB. The second event can support reproduction. It cannot fill a missing link to the selected build. Both runs omit tool ancestry and all three statements use `time none`.
4. Compare the recorded products with fresh results. In each run recover the 125,310-byte planner from the pinned seed, invoke it on the source and expand the resulting [73 rows](fixtures/reverse.plan) under the [reference rules](apb.md#from-source-to-products). Reconstruct the report from source sites, plan rows and emitted branches. Keep saved products out of the production steps.

The two runs matched each other and the existing fixtures at every stage. The plan has 817 bytes. The image has 1,345 bytes including the 64-byte header. Entry row 27 starts at text offset 485, file offset 549. The report contains both functions and all 20 retained checks. The two signed events refer to these test runs. The identity of the tool that wrote the original fixture remains open.

## Check the program

**Source.** The sole export calls a private helper on a two-byte array. The helper admits every array. The entry admits every array paired with a count of 0, 1 or 2. Both requirements are defined for all typed inputs. The guarantees read only fixed array positions 0 and 1 and compare the count as a scalar. They remain defined for every typed hypothetical result, even a result reporting a count above two.

Evaluating the helper on 65,536 arrays and the entry on 196,608 admitted pairs satisfied the contracts. The entry preserves both bytes for counts 0 and 1 and swaps them for count 2. The source check includes 130,815 pairs with nonzero unused storage that the host never supplies.

**Image.** Match the APV header to the selected source, binary image, entry and model. Derive the [three lengths](apv-examples.md#three-paths-cover-the-exchange) from the interface. Replay each with free input bytes and a zero-filled tail. Compare every successor, the full array, status and count, input preservation, memory accesses and balanced returns. A relative address calculation covers each legal placement. The only extra return address is for the helper call on length 2.

The following is a view of the local decision. The selection and policy above apply to every row.

```text
qualified     isolated exchange    0.1.0   exchange_x86_64 0   trust 1 at 100
established   source               2 definitions, all admitted inputs
established   selection            publisher → signed build → APB → APX
established   reproduction         local byte match and signed observation
established   total exchange       65,793 strings, no external operation
established   workspace            60 bytes per call
established   return stack         16 bytes per call including host return
```

## Change one condition

Start each case from the first decision. For a missing proof case, discard any cached derivation of that case and allow no other proof search.

| Change | Expected decision |
|---|---|
| Omit the last APV attempt | `incomplete`. Report missing length 2. Keep lengths 0 and 1. A second matching APV containing only the missing path completes coverage for the same release. |
| Reduce the policy's stack budget to eight bytes | `rejected`. The helper call on `ab` needs 16. If only the host's available space fell to eight, keep the original qualification and refuse admission. |
| Change file byte 689 from `0c` to `00` | `rejected` as the selected image. Under the changed image's own identity, the [counterexample](fixtures/reverse-bad-branch.apv) shows a trap with code 69 on `ab` where the source returns `ba`. |
| Require the identity of every emitter used | `incomplete`. The reference recipe identifies emission rules. The APB supplies no emitter image. |
| Require separate controllers for the two test runs | `rejected`. One operator controlled both. If control were unknown, the independence claim would remain open. |
| Add an eligible selection of another signed run for this project, version and target | `conflict`, even for the same APB. Preserve both statements. A different file passed off as the pinned build instead fails its byte comparison. |
| Require a Linux target as well | `incomplete` for the pair. The earlier Linux example belongs to another project. Keep the APX result. |
| Reach second 200 with only revision 1 | `incomplete`. The head has expired. Stop new reliance until a fresh authority decision is available. |

### Withdraw the builder

At second 150 accept revision 2 under the [transition rules](trust.md#advancing-the-snapshot). Both roots signed it. It retains the publisher and reproducer grants and removes the builder. The next decision should identify the broken link directly.

```text
rejected      isolated exchange    0.1.0   exchange_x86_64 0   trust 2 at 150
refuted       build eligibility    builder lacks permission for this recipe
retained      selection history    publisher still names the same signed build
established   reproduction         unchanged APB and eligible reproducer
established   program and bounds   unchanged source, image and checking rules
```

Replaying revision 1 cannot restore authority. A different proof cannot repair this link either. If the update races installation, stop the stale commit and decide again at revision 2. The [installer example](installer-examples.md#interrupt-the-operation) follows both orders through recovery.

## Repeat the fixture checks

From the repository root, with OpenSSL supporting Ed25519 and `xxd` available, run the [offline check](fixtures/release/check.sh).

```sh
sh docs/fixtures/release/check.sh
```

It checks these two snapshot bodies, seven signatures, grants, the pinned selection and the object links through the APV header. It neither enrolls a key nor executes the image. Its pins describe these fixtures only.

The rebuild, source evaluation and symbolic replay used temporary tools during design. A separate x86-64 emulator also ran all 65,793 strings at each of two placements, including one with workspace ending at 2³². These runs cross-check the modeled paths. Additional tests covered competing signed selections, duplicate statements, wrong roles, expiry, withdrawal and both stack limits. The script does not repeat these tests. A maintained Apace checker, independent validation of its machine model and a production host remain open.

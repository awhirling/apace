# APB · Apace build records

Design draft for [reproducible builds](compiler.md#reproducible-builds). The [APB 0 cases](apb-examples.md) compare the [APX build record](fixtures/reverse.apb) and [Linux build record](fixtures/reverse.elf.apb) for the same source. [APB 1](service-build.md) follows a service from two roots through an issue site and its private resume.

**Give someone enough information to repeat a build and locate the first disagreement.** If two images differ at byte 605, did the compiler read different source, make a different decision or encode the same operation differently?

An APB records one successful build of one image. Its first line is the **recipe**. Freeze it before generating code. The rest records the **results**, including intermediate products, storage and where the checks ended up. A failed build returns diagnostics. Keep partial output out of the record.

## Three identities

| Question | Compare |
|---|---|
| Did we ask for the same build? | The recipe, including the exact source, selected entry, tools, target and compilation choices. |
| Will the host receive the same bytes? | The complete image, including its header. |
| Did we reproduce the whole build? | The complete APB and all the products it names, including the check report. |

Renaming a label changes the source and recipe. The emitted instructions can stay identical. Conversely, identical recipes with different results expose a reproducibility failure. Keep both records and identify the first difference.

Keep the APB outside the executable. A compiler can then rebuild itself and compare image bytes even when the producing compiler changed. Keep [APV evidence](apv.md) separate too. A better proof of an existing claim can arrive after the build.

## What to record

Resolve the [execution environment](environments.md#what-varies-independently) before freezing the recipe. Include every choice the producer can observe that affects the products. A versioned profile can fix a choice for every build that uses it.

| Recipe input | What to retain |
|---|---|
| Source | The canonical snapshot and language rules. For a packaged root, include the [root object, lock and selected objects](packages.md#one-root-lock). |
| Roots | Selected definition IDs, concrete type arguments, behavior bindings and externally visible interfaces. |
| Producers | Exact tool images by role, their input conventions, stage order and any versioned reference rules used instead of a particular tool. |
| Target | Instruction set, features, layout, calling convention, image format, adapters, runtime and providers. Include deployment assumptions used to specialize the build. |
| Choices | Lowering and optimization policy, selected facts, transformations and any other settings that affect the output. |

Retain the actual inputs alongside the record or in an immutable store from which they can be recovered offline. A digest identifies missing bytes but cannot recover them. Keep local paths, timestamps, worker order, caches, live grants and credentials out of the recipe and results.

Record where each stage ends. For example, the [Mac compiler](../compiler/macos/readme.md) produces an object. A record ending there can reproduce the object. Extending the claim to an installed executable also requires the link inputs, tools, settings and a binding to the final signed bytes. Keep a signing event and its authorization separate from deterministic compilation.

### When a proof affects the build

Suppose the compiler can remove a bounds check. Before emission, freeze either the guarded choice or the removal at that use. For a removal, identify the [exact statement](apv.md#what-a-claim-means), assumptions, covered paths, concrete substitution and chosen rewrite. Pin any proof material the producer itself reads to make the choice. A warm cache finding another proof cannot silently change a frozen build.

After emission, map each original check to the guard that remains or to its justification for removal. Account for copies, merged guards, enclosing removals and introduced checks under the [compiler report rules](compiler.md#what-the-build-reports). Reconstruct the expected sites independently. If evidence is missing for a selected removal, withhold qualification. Putting the check back creates another recipe.

The first encoding below fixes all these choices to the checked bootstrap lowering. It supports neither check removal nor packages. The [service profile](service-build.md#replaying-the-decisions) gives an example of a fixed set of removals and the obligations that go with them.

## APB 0 on disk

Use one standalone [revision 0 source](bootstrap-profile.md), one exported `run`, the [revision 0 planner](../bootstrap/planner.md) and one of two x86-64 targets. Include every definition in ID order. The profile has no imports, external linker, implicit options or additional provider images.

```text
File       = Recipe LF Products LF Storage LF Function LF { Function LF }
             { Retain LF } { Boundary LF }
Recipe     = (apb 0 (source Object) (entry Id) (lower bootstrap 0)
             (planner Object) Emit (checks retain))
Emit       = (emit exchange_x86_64 0 reference)
           | (emit linux_x86_64 0 (tool Object))
Products   = (products (plan Object) (image Object))
Storage    = (storage (frame U32) (workspace U32) (stack U32))
Function   = (function Id U32 U32)
Retain     = (retain U32 U32 U32 U32 { U32 })
Boundary   = (boundary Operation U32 U32)
Operation  = read | input | result | write
Object     = U32 Digest
```

The grammar wraps for readability. Write each record on one ASCII line with [canonical spacing](graph.md#text-in-git) and one LF, including the last. Braces mean repetition. Use decimal unsigned 32-bit integers without leading zeroes except `0`. Use [definition IDs](graph.md#what-gets-an-identity) and the [package digest convention](packages.md#what-identifies-the-bytes). Reject malformed or duplicate fields, unknown versions, unsupported combinations, incorrect ordering and trailing data.

An object is its byte length followed by its digest. The enclosing field fixes its role. Count the final LF in source and plan streams. Use the raw binary bytes of tool and output images, even when a fixture stores them as hex. For lookup, digest the complete first line including LF for the recipe and the complete file for the build record. Keep both keys external. The recipe can be computed before the output exists.

### From source to products

1. Match the selected ID to the sole definition exporting `run` and check the entire source against the profile. The planner takes the canonical source stream and returns a [template plan](bootstrap-plan.md#bytes-on-disk). The plan is a result to compare. Regenerate it from source on a clean rebuild.
2. Use the named planner image and, for Linux, the named expander image through the [bounded stream interface](bootstrap.md#a-bounded-host-interface) on Linux x86-64 or an equivalent model. Fix the [bootstrap capacities](bootstrap-plan.md#capacity). Supply one complete input per fresh invocation. Require success, complete output and an empty diagnostic stream. Stop on failure.
3. Validate the plan, including row targets, frame bounds, entry row and checked size calculations. Match its shape and operations to the [source traversal](bootstrap-emitter.md#planning-a-function). Compare the complete intermediate product before continuing.
4. Emit the selected image as specified below. Reconstruct the report from source, rows and final instructions. Compare the whole image and every report field, including the last record.

**APX.** `exchange_x86_64 0 reference` specifies the [APX 0 encoding](apx.md#calling-the-entry). Start text with the ten fault bytes, assign row offsets from 10, resolve each displacement in text coordinates and prepend the 64-byte header. Take the entry ID from the selected source, the entry offset from row `J` and the return stack bound from the call graph. The host handles input and output. The recipe identifies the emission rules. It makes no claim about the identity of a particular APX emitter.

**Linux.** `linux_x86_64 0` uses the pinned expander on the plan. Require the [bootstrap ELF layout](bootstrap-target.md#executable-layout) including its exits, fixed addresses and stream adapter. The planner and expander are build tools. Their own bootstrap histories can be checked separately against the [development seed](../bootstrap/seed/0/readme.md).

### Reading the report

All offsets are zero-based. Image offsets count from **file byte zero** for both targets. This lets an inspector go straight to the named instruction.

| Record | Fields in order |
|---|---|
| `storage` | Byte offset of the `run` frame in the workspace, total workspace bytes and return stack bytes per invocation. |
| `function` | Definition ID, first plan row and first instruction's file offset. Include every function once in increasing ID order. |
| `retain` | Plan row, canonical source byte, failure code and file offsets of all conditional branches enforcing that check. List sites by row and branches in instruction order. |
| `boundary` | Adapter operation, failure code and file offset of the enforcing branch. Use adapter instruction order. |

Recover frame offset `B` and workspace `W` independently from the [slot rules](bootstrap-target.md#private-calling-convention). Set a leaf's depth to one and a caller's depth to one plus the greatest depth among its direct call targets. Count all emitted calls, including those in unselected arms. Use eight times the depth of `run` for the stack, including its caller's return address. These are storage requirements for this layout. The host separately accounts for its own work and actual reservations.

Give one `retain` record to each row that checks a source operation. Use the byte offset of the opening parenthesis of the responsible form in the canonical source. The `(checks retain)` policy accounts for why each site remains.

| Row | Source form | Failure |
|---|---|---|
| `guard` | `require` on `run`, private `require`, or `ensure` | 67, 68 or 69 respectively |
| Checked add, subtract or multiply | `add`, `sub` or `mul` | 70. Include both branches for a byte operation. |
| `at8`, `at32`, `check` | `at` or the `put` whose destination is checked | 71 |

Trace a staged write to the original `put` even if the final store occurs many rows later. Count that check once. Exclude ordinary conditionals that select an answer. Verify the lowering and every recorded branch destination against the [instruction templates](bootstrap-emitter.md#instruction-templates) and target failure sites.

APX has no `boundary` rows. Linux has exactly four. Relative to the [adapter](bootstrap-target.md#entry-adapter) they are `read` at 25 for failed input (65), `input` at 41 for excess input (64), `result` at 82 for excess output (66) and `write` at 127 for failed output (65). Add the adapter's file offset before recording them.

## What a match establishes

**Inspect.** Parse the record as bounded data. Match roles, sizes and identities against independently expected inputs. Check available relationships without invoking any tool. Report missing objects separately from conflicting bytes. A name in an APB never authorizes fetching or running a program.

**Rebuild.** With separately authorized tools in isolation, repeat the recipe from the pinned inputs without reading saved products as build inputs. Compare exact bytes at each stage. Report the first differing stage, byte or missing suffix, with the row and source site when known. An unsupported stage, missing tool or exhausted budget leaves reproduction incomplete.

**Qualify.** A match establishes that the recipe can reproduce the products. If origin matters, check [APA attestations](apa.md) against independent authority records to bind an authorized producer to this APB. A reference step cannot satisfy a requirement to identify every producer image. Recheck the [required claims](apv.md#checking-a-release) against this candidate. Reproducing a mistaken translation reproduces the mistake too.

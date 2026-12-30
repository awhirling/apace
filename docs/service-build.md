# APB 1 · Service builds

Design draft for [APX 1](service-image.md). The [worked build](service-build-examples.md) reproduces the existing writer from its turn, resume and commit definitions.

**Start from two roots, then derive every place the host can enter.** The requester selects the turn and commit. The source selects the continuation at each issue site. Allowing a builder to supply the list of resumes would let it leave out precisely the path a checker needs to inspect.

For example, put an unused audit stream before the writer's reply stream. The turn can still return site 0. Its instructions can stay identical. The build must now point site 0 at **slot 1**. Getting this wrong sends a valid request to the wrong stream.

## What the build binds

Keep the [three APB identities](apb.md#three-identities). The recipe identifies what to build, the image identifies what the host loads and the complete build record identifies the claimed results. Give the service its own APB version. An APB 0 reader must decline it even if it recognizes every definition ID.

| Stage | Inputs | Result to compare |
|---|---|---|
| Select | Canonical snapshot, ordered roots, language and target profiles, producers and check policy | First line of the APB |
| Lower | Selected source and lowering rules | Service plan with ordinary layouts, slots, issue paths and concrete phase operations |
| Emit | Regenerated plan and target rules | All APX bytes, including the directory, traps and entry bodies |
| Account | Source, plan and final layout | Locations, storage and the disposition of each original check |

Freeze the recipe before lowering. Pin any externally supplied facts, providers or deployment assumptions used to change the code. The first profile below uses fixed reference rules for both stages. It reads no external proofs, tool configuration, deployment or cached decisions. A recipe using a particular compiler binary would need to identify that producer and its input convention. A reference recipe cannot establish which program historically built a file.

Bind one service per image. A deployment can use that image with different initial states, routes, capacities and reservations when the corresponding invariants hold. Grants, stream identities, current cursors, tickets and confirmed progress never enter this build. Specializing code to a deployment would require a different recipe.

## Deriving the service plan

These rules define the correspondence to check for any service lowering. The first encoding implements a small subset.

1. **Resolve both roots in one snapshot.** Check the [turn and commit signatures](concurrency.md#service-instances) together. Unify the state and result on every path. Record concrete type and behavior arguments where present. Require a pure commit. Resolve private references by local bindings and IDs. Reject ambiguous, missing or cyclic interaction edges.
2. **Copy the whole slot declaration.** Preserve order, protocol revision and maximum, even for unused slots. A tighter implementation bound cannot silently narrow the public declaration.
3. **Enumerate occurrences before optimization.** Traverse the turn in source order, including both arms. At a forward, compose the callee's slot positions with the caller's map. Check each mapped declaration, then expand the callee at that occurrence. Identify a site by the ordered path of forward occurrences followed by the issue occurrence. Use the canonical source byte of each opening parenthesis within this snapshot. Bound expansion against the [image limits](service-image.md#reading-the-declaration) and a traversal budget. Never truncate a path to fit.
4. **Bind each issue.** Derive its root slot, protocol, effective limit, evaluated arguments, saved representation and pure resume. For a prefix write the limit is the minimum of the message length and every declaration on the path. Check that the selected bytes come from the immutable head. Preserve operand evaluation and the first possible fault. Bind the resume input to the exact saved value and legal answers for that request. Its result must feed the same commit as a silent turn.
5. **Assign entries by role.** Place turn and commit first. Give site `i` resume row `2 + i`. Reuse of a definition does not merge occurrences. Account for every copy of a check. A resume is a later host entry, so its stack depth does not add to the submitting turn's depth.

For example, if two branches forward to the same helper, the helper's issue byte occurs twice with different paths. A map keyed only by that byte or by the resume ID would lose a site. The checker must recover both paths from the source even when a branch is impossible. A lowering that does not support forwarding must decline the build before producing an APB.

## First reference profile

Use the proposed [effects](effects.md#declaring-a-turn) and [commit](concurrency-examples.md#a-writer-with-two-inbox-places) semantics with `service/0` and `prefix/0`. The `suffix 0` lowering recognizes a family of three-definition writers. It always offers the entire remaining suffix. This is stronger than the image contract, which also permits shorter chunks.

Use the [canonical writer](fixtures/service-build/writer.apace) as the three source forms. Match the whole parsed definitions, including contracts and both branches. The following substitutions define the family.

- Choose distinct definition IDs and ordinary labels. Update the `use advance` target to the private resume. Keep the exports and local names. Sort definitions by ID. The selected turn and commit must occupy their respective roles.
- Replace the six-byte array length and every `(u32 6)` in the three definitions with the same positive `N`. Keep the zero literals. Require `N ≤ 104` for these instruction templates.
- Give `tx` any positive decimal `u32` write limit at least `N`. Optionally declare one unused `audit` write slot of any positive limit before or after `tx`. Both the requested operation in the guarantee and the actual issue still name `tx`.

Accept only this standalone canonical stream. Other well-formed services, including a different implementation of the same contract, need another lowering. A changed cursor expression or commit branch cannot select this template by matching its signature.

### Plan bytes

Write one line per record. Brackets below denote an optional record. `N`, `Limit` and `Position` are decimal unsigned words. `Turn`, `Commit` and `Resume` are the resolved IDs. Use the [APB text conventions](apb.md#apb-0-on-disk) for both plan and record.

```text
(plan suffix 0 (prefix N))
(slot 0 write 0 Limit)
[(slot 1 write 0 Limit)]
(site 0 Position N 2)
(entry 0 Turn suffix 0)
(entry 1 Commit commit)
(entry 2 Resume advance)
```

Each slot carries its own limit. The site gives the occurrence number, position of `tx`, effective ceiling and resume row. The last operand of `suffix` is the site number. The profile fixes the [frame layouts and status codes](service-image.md#calling-one-phase). These three operations have the following meanings.

| Operation | Required behavior |
|---|---|
| `suffix 0` | Check `s ≤ N`. At equality finish with `(s, idle)`. Otherwise issue site 0 with start `s`, count `N − s` and saved value `s`. |
| `commit` | Check the source relation between the old cursor and answer. On closed or denied preserve the cursor and fail. At the end reset to zero and complete. Otherwise keep the updated cursor and request another turn. |
| `advance` | Check the mathematical sum of saved cursor and progress against `N`. Return that sum and the answer status. |

### Native emission

Use `service_x86_64 0 reference` for the [APX 1 directory](service-image.md#bytes-on-disk) and the [fixed instruction templates](fixtures/service-build/x86_64.txt). Emit one protocol-1 row per slot. Emit the site's slot and ceiling. Take the three IDs from the plan in entry order. All entries are leaves. Reserve exactly eight stack bytes per invocation and no private scratch beyond each frame. For `P = round4(N)`, the workspaces are `P + 24`, 20 and 20 bytes.

Read the template in order. Blank lines and lines containing only a label emit nothing. Each other line is one instruction. Concatenate hex tokens in printed byte order. Substitute one byte for `N`, `P` and `P+k` using decimal `k`. The largest frame displacement is `P + 20`. At 104 it fits a signed byte. At 105 it would be 128. This is a limit of the emitter, independent of the APX limit.

Lay out all instructions before fixing branches. A `domain` operand reserves four bytes and targets text offset zero. Other symbolic branch operands reserve one byte and target the named label. Encode the signed displacement from the end of the instruction in little-endian two's complement. Reject unresolved labels and out-of-range displacements. The labels `suffix`, `commit` and `advance` determine the three entry starts. Prepend the directory after computing text length. No linker, assembler options or host adapter enter this step.

## APB 1 on disk

Use canonical ASCII with one LF after each record, including the last. The grammar wraps for display. Use the [APB 0 object and ID encodings](apb.md#apb-0-on-disk). Hash the first line including LF for the recipe identity. Hash the whole APB for the record identity. Count raw APX bytes. Neither digest is embedded in its own subject. Reject noncanonical integers, missing or extra rows, invalid ordering and trailing bytes. Report unknown versions or profiles as unsupported.

```text
File     = Recipe LF Products LF Slot LF [ Slot LF ] Issue LF
           Phase LF Phase LF Phase LF
           Retain LF Omit LF Inside LF Inside LF Host LF Omit LF
           Retain LF Omit LF Retain LF Omit LF Omit LF
Recipe   = (apb 1 (source Object) (turn Id) (commit Id)
            (lower suffix 0 reference) (emit service_x86_64 0 reference)
            (checks prefix 0))
Products = (products (plan Object) (image Object))
Slot     = (slot U32 U32 U32)
Issue    = (issue 0 U32 U32 U32 U32)
Phase    = (phase U32 U32 U32 U32 U32 U32)
Retain   = (retain U32 U32 67 U32 { U32 })
Omit     = (omit U32 U32 Rule)
Rule     = suffix_result | remaining | commit_result | resume_result | checked_sum
Inside   = (inside 0 U32 U32)
Host     = (host 0 U32 write_range)
```

Use zero-based byte offsets from the beginning of the **complete** source or image. Source locations point at opening parentheses. Only the APX entry directory itself uses text-relative starts. Validate offsets against actual boundaries before following them.

| Record | Fields after the tag |
|---|---|
| `slot` | Position, source declaration byte, APX slot row byte. Include every declaration in order. |
| `issue` | Site, source `issue` byte, source `resume` byte, APX site row byte, file byte of the return carrying the request. |
| `phase` | Entry number, directory row byte, first instruction byte, exclusive end, workspace and stack. In entry order. |
| `retain` | Entry, source `require` byte, trap code and every enforcing conditional branch in instruction order. |
| `omit` | Entry, source byte and the exact justification to replay below. |
| `inside` | Entry, source byte and the enclosing removed guarantee's source byte. |
| `host` | Entry, source byte and the required host check. |

Derive the [check inventory](compiler.md#what-the-build-reports) before template selection. Visit entries in directory order and checks within each entry in source byte order. Count each requirement and guarantee once. Count each checked `write` range, `sub` and `add`, including uses in guarantees. Mathematical `sum` has no machine overflow check in the source. Protocol validation at the host remains mandatory. The first profile has eleven sites, including the two inside the removed turn guarantee.

### Replaying the decisions

The recipe fixes the following choices for every matching writer. The rule names select obligations, never prior verdicts. Derive them from this snapshot, binding, operation and reaching paths. If a different policy keeps the guarantees, give it a different recipe.

- **Requirements.** Keep all three as entry guards. Every failing path reaches trap 67. Check the predicate implemented by the branches together. An ordinary branch to a different result is not a fault check.
- **`remaining`.** On the issue arm, the entry guard and the failed equality give `s < N`. Subtraction is defined and positive. Keep the calculation. Remove its underflow branch.
- **`write_range`.** Check the actual start, count, site, saved word and pinned head at the [host boundary](service-image.md#interpreting-a-return) before submission. The source range is valid by the previous inequality and the declaration. The host must still reject malformed output. It cannot establish that the source required this exact request.
- **`checked_sum` and `resume_result`.** A carry or a low word above `N` fails the mathematical requirement. Only after both tests may the computed word serve as the body's addition. Its overflow is then impossible. The unchanged reply status and this word establish the resume guarantee for every admitted input.
- **`suffix_result`.** At `s = N` the result is silent. Otherwise prove the exact destination and suffix. For every legal answer, progress is between zero and `N − s`. Apply the established resume result with the original cursor. Check [definedness of the guarantee](effects.md#checking-without-live-access) separately, including its range and subtraction even for typed results the body never returns. Mark these two checks as covered by that removal.
- **`commit_result`.** The quiet result occurs at the end. Advanced progress strictly increases the cursor through `N`. Each other legal status preserves a cursor below `N`. These cases establish the commit requirement and make the body's failure-first decision agree with the guarantee's completion-first decision. Check the pure commit on its entire declared domain.

## Independent checking

Start with the requested source and roots. Derive the plan, entry ranges, storage and all required checks independently of the report. Reject a missing site, extra branch record, substituted path, unexpected resume or unmatched phase. Compare the regenerated plan before emission, then the complete image, then the full report. Keep the first disagreement with its coordinates. Never use a submitted plan to rebuild the image it purports to explain.

For a native claim also check the actual instruction semantics, branch targets, input preservation, output words, zero-fill assumptions, bounded execution, memory confinement, matched returns and absence of other effects. [Service evidence](service-evidence.md) relates each possible request and every legal continuation to the source. Check that the commit result preserves the state invariant across turns. Matching a template or rerunning the same translator can reproduce an erroneous rule.

A malformed record or contradicted binding fails. Missing inputs or unsupported rules leave reproduction incomplete. Missing evidence for a mandatory claim leaves it [unknown](apv.md#what-a-claim-means). Preserve independently established results. The [service release profile](service-releases.md#qualifying-the-writer) joins this record with the signed selection, program evidence and deployment requirements. A live host still has to [admit the deployment](service-image.md#from-a-declaration-to-a-running-writer).

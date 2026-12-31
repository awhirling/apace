# Running the examples

[Build the tools](../../readme.md#build-the-tools) from a trusted checkout. Run the commands from the repository root. The signing examples need OpenSSL 3 or later. They use disposable identities and leave your trust settings alone.

Run all thirteen checks with the [test runner](../../readme.md#running-the-tests). It builds a private copy of the authoring tools.

```sh
.build/test .build/c2 examples
```

To run one check with the tools in your checkout, use `.build/fixture-NAME` with the fixture directory’s name. For example, the host check reruns the service, queue and adapter proofs first.

```sh
.build/fixture-host-evidence
```

Each `check.draft` defines a native Apace test suite. The [test support](../../tests/support.md) gives each run a private workspace. Only the local Apace models and test programs run. Submitted images, reports and evidence remain data.

## Following an evaluation

The [queue](../provider-evidence-examples.md), [adapter](../adapter-evidence-examples.md) and [host](../host-evidence-examples.md) checks share a [source evaluator](provider-evidence/source.draft). The driver pins each original program or edited draft and checks it with Compiler C before evaluation. This reader only covers those specific programs.

- `apv_load` indexes the canonical source once. Each expression has a slot. A reference names its binding’s slot, and a call uses the actual target ID from its local `use` declaration.
- `apv_run` walks the requested expressions with an explicit stack. It evaluates each selected precondition, body and postcondition, including in callees. It skips untaken branches. A call tree has a budget of 1,024 expression visits.
- Each input position holds a concrete byte, a symbolic byte or a class of bytes. A copied symbol keeps its identity. For example, a queue drain can establish which byte was returned without choosing its value. `apv_compare` accepts a comparison on a class only when every member gives the same answer.
- A failed contract, unsupported operation or exhausted budget returns an unknown result. The proof reader decides which cases that leaves open.

When reading a frame in the evaluator, use the following values. They are internal to the tests. APV files and native calls use their published formats.

| Value | Meaning |
|---|---|
| 0–255 | A concrete byte |
| 257–263 | A byte whose minimum is the value minus 256 |
| 264 | An opcode other than `A`, `C`, `D` or `N` |
| 265 | Any opcode except `W` |
| 300–311 | The twelve message positions |
| 400–413 | Other symbolic input positions |

The evaluator uses slot 0 for the initial call and slots 1–2,044 for parsed forms. Slot 2,045 marks an assignment. Slots 2,046 and 2,047 hold the padded frame and its original length. The pinned call graphs are acyclic, so a callee can reuse its slots after returning.

## Reading a host state

The [host model](host-evidence/model.draft) and [recovery experiment](recovery/check.draft) share a 32-word state. Each word can carry a symbolic byte identity.

| Slots | Contents |
|---|---|
| 0–8 | Owner, paused, revoked, line, cursor, held, spent, status, progress |
| 9–10 | Adapter phase and number of bytes drained |
| 11–17 | Offer length and up to six bytes |
| 18–23 | Pending reply length and up to five bytes |
| 24–30 | Queue head, size, closed flag, watch and three cells |
| 31 | Unused |

The [traversal](host-evidence/check.draft) appends each new state to table 0 and visits states in insertion order. Tables 1–3 store distinct host, adapter and queue calls. Tables 4–7 index those four tables. Table 8 stores counts. A hash match always requires a full key comparison.

<p align="center">
  <img src="docs/assets/apace.svg" width="128" alt="">
</p>

<h1 align="center">Apace</h1>

Apace is an experimental programming language for coding agents. Each function has a [stable ID](docs/graph.md) and a contract that spells out what it expects and what it guarantees.

The goal is to catch changes you didn’t ask for, even when the code and its contract agree. For example, if you ask for a refactor, [a write that exactly fills a buffer](docs/change-examples.md) should still succeed afterward.

## Getting started

The compiler is written in Apace and can compile itself. It supports a subset of the proposed language.

- Bootstrap on [Apple silicon](compiler/macos/readme.md) or [Linux x86-64](compiler/readme.md#rebuild-from-source), then [build Compiler C](compiler/c/readme.md). All development tools use C2.
- [Write and edit Apace](apps/author/readme.md) with short names, readable source and focused changes.
- [Build a local package](apps/package/readme.md) with pinned dependencies and generic functions from the bundled libraries.
- [Build a native CLI](compiler/process/readme.md) that reads files and uses [dynamic collections with checked ownership and memory budgets](compiler/c/collections/readme.md).
- [Check a function](verification/scalar/readme.md) on every input or [check all scalar functions](verification/scalar/readme.md#check-all-scalar-functions) in a program.
- [Verify small arrays, records, pairs and options](verification/scalar/readme.md#check-structured-values) and [read a failing example](verification/scalar/structured.md).
- [Assign a refactor in the full inspector](apps/author/readme.md#assign-a-refactor-in-the-inspector) and check the result against a concurrent edit.
- [Compare two drafts](apps/author/readme.md#see-what-changed) to see which inputs, guarantees and answers changed.
- [Combine concurrent edits](verification/scalar/readme.md#reconcile-a-refactor-with-a-newer-program) and verify a refactor against the latest callers.
- [Verify a bug fix](apps/author/readme.md#verify-a-bug-fix) that lets exact-fit writes succeed and preserves every other case.
- [Prepare a refactor in Accord](verification/accord/readme.md#prepare-a-refactor) across source files without changing the working tree.
- [Replay a verified change with Accord](verification/accord/readme.md) from a local checkpoint.
- [Compile a program to APX 0](compiler/apx/readme.md) and reproduce the reversal image byte for byte.
- [Try `apace-inspect`](apps/inspect/readme.md) to read Mach-O sections, ELF segments and [APX](docs/apx.md) declarations without executing the input.

## Use Apace in another project

Set `c` to the path of [C2](compiler/c/readme.md#build-and-use-c2) and choose a new directory. The [build](apps/build.py) uses Python 3.9 or later and the standard library. Install Apple’s command line tools on Apple silicon or a C compiler, assembler and linker with glibc on Linux x86-64. Run from the repository root.

```sh
set -eu
kit=$(apps/build.py "$c" "$HOME/apace-tools")
export PATH="$kit/bin:$PATH"
example=$(mktemp -d)
apace-author build docs/fixtures/reverse.apace "$example/reverse"
printf ab | "$example/reverse"
```

The example prints `ba`. The four commands in `bin` are `apace-author`, `apace-process`, `apace-apx` and `apace-inspect`. Move the entire directory together. The commands work outside the checkout and use the matching compiler and verification tools in `lib`. The commands run as native Apace programs. Some operations call utilities directly, including AWK for source and report processing, a checksum utility for snapshots, and the system linker for native builds. See [how the commands run tools](apps/cli.md).

Keep [issued tasks](apps/author/readme.md#issue-a-task-and-check-a-proposal) private. By default they live inside this installation. Set `APACE_TASK_DIR` to a private directory outside it before issuing tasks if you plan to replace or share the tools.

## Running the tests

From the repository root, pass C2 to [the test runner](tests/run.py). It builds a private copy of the tools and removes it afterward. The default suites cover authoring, inspection, APX, verification, examples and [compiler conformance](compiler/conformance/readme.md).

```sh
tests/run.py "$c"
tests/run.py "$c" process tools
```

Select individual suites with `author`, `inspect`, `apx`, `verification`, `examples`, `conformance`, `process` or `tools`. The examples use OpenSSL 3 or later and local fixtures. They do not deploy a service. The process suite covers native I/O, collections and the [file-based inspector](apps/inspect/readme.md#open-a-file-by-name). On Linux it also needs `readelf`. The [installation tests](tests/tools.py) move the four commands and their libraries before running them.

The [private edit benchmark](verification/benchmark/readme.md) checks 100 scripted edits against expected outcomes and measures how quickly the verifier decides each one.

[Apache License 2.0 with a runtime library exception](license.md)

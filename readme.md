<p align="center">
  <img src="docs/assets/apace.svg" width="128" alt="">
</p>

<h1 align="center">Apace</h1>

Apace is an experimental programming language for coding agents. Each function has a [stable ID](docs/graph.md) and a contract that spells out what it expects and what it guarantees.

The goal is to catch changes you didn’t ask for, even when the code and its contract agree. For example, if you ask for a refactor, [a write that exactly fills a buffer](docs/change-examples.md) should still succeed afterward.

## Getting started

The compiler is written in Apace and can compile itself. It supports a subset of the proposed language.

- [Build the tools](#build-the-tools) with Compiler C on Apple silicon or Linux x86-64.
- [Write and edit Apace](apps/author/readme.md) with short names, readable source and focused changes.
- [Run a stateful program](apps/author/live/readme.md) and reload edits while keeping its state and [unfinished output](apps/author/live/readme.md#reload-a-writer).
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

## Build the tools

Start at the root of a trusted checkout. Use Apple’s command line tools on Apple silicon or a C compiler, assembler, linker and glibc on Linux x86-64. You also need standard Unix utilities, including a SHA-256 utility.

For a first build on **Apple silicon**, follow the [Mac bootstrap](compiler/macos/readme.md#first-build-with-docker). On **Linux x86-64**, read the [seed precautions](bootstrap/seed/0/readme.md), then run these commands in an isolated environment.

```sh
mkdir -m 700 .build
cc -O2 -o .build/start bootstrap/start.c
.build/start
.build/setup
```

If you already have a trusted C2 executable, you can use the same steps on either platform. Pass its path to `.build/start` as the only argument. Use a fresh private `.build` directory for this step.

The [startup adapter](bootstrap/start.c) runs the first stream compilers and links the [native setup command](bootstrap/setup.draft). Setup builds the [development commands](bootstrap/commands) from Apace. See [how the build works](bootstrap/readme.md#building-the-development-tools) for the stages and checks.

On either host, build the authoring tools in the checkout.

```sh
c="$PWD/.build/c2"
.build/build-author "$c"
apps/author/apace-author check docs/fixtures/reverse.apace
```

The test runner builds the suites it runs. To refresh a development command you invoke directly, run `.build/setup` or rebuild it by name, for example `.build/setup test-tools`. Rebuild the [test launcher](tests/launch.draft) itself with `.build/setup test`. After editing the [application sources](apps/programs), rerun `.build/build-author "$c"` to update the local tools.

## Use Apace in another project

Run the [installer](apps/build.draft) from the repository root. Choose a new directory.

```sh
set -eu
kit=$(.build/build-tools "$c" "$HOME/apace-tools")
export PATH="$kit/bin:$PATH"
example=$(mktemp -d)
apace-author build docs/fixtures/reverse.apace "$example/reverse"
printf ab | "$example/reverse"
```

The example prints `ba`. The four commands in `bin` are `apace-author`, `apace-process`, `apace-apx` and `apace-inspect`. Move the entire directory together. The commands work outside the checkout and use the matching compiler and verification tools in `lib`. The commands run as native Apace programs. Some operations call utilities directly, including a checksum utility for snapshots and the system linker for native builds. See [how the commands run tools](apps/cli.md).

Keep [issued tasks](apps/author/readme.md#issue-a-task-and-check-a-proposal) private. By default they live inside this installation. Set `APACE_TASK_DIR` to a private directory outside it before issuing tasks if you plan to replace or share the tools.

## Running the tests

From the repository root, pass C2 to [the test launcher](tests/launch.draft). It copies the current sources into a private directory, builds [the runner](tests/run.draft), tools and selected test commands there, then removes the directory. You can rerun a suite immediately after changing a test or one of its helpers. The default suites cover authoring, inspection, APX, verification, examples and [compiler conformance](compiler/conformance/readme.md).

```sh
.build/test "$c"
.build/test "$c" inspect
.build/test "$c" process tools
```

Select individual suites with `author`, `inspect`, `apx`, `verification`, `examples`, `conformance`, `process` or `tools`. One authoring test uses `xargs -0` for a long argument. The examples use OpenSSL 3 or later and local fixtures. They do not deploy a service. The process suite covers native I/O, collections and the [file-based inspector](apps/inspect/readme.md#open-a-file-by-name). On Linux it also needs `readelf`. The [installation tests](tests/tools.draft) move the four commands and their libraries before running them.

The [private edit benchmark](verification/benchmark/readme.md) checks 100 scripted edits against expected outcomes and measures how quickly the verifier decides each one.

[Apache License 2.0 with a runtime library exception](license.md)

<p align="center">
  <img src="docs/assets/apace.svg" width="128" alt="">
</p>

<h1 align="center">Apace</h1>

Apace is an experimental programming language for coding agents. Each function has a [stable ID](docs/graph.md) and a contract that spells out what it expects and what it guarantees.

The goal is to catch changes you didn’t ask for, even when the code and its contract agree. For example, if you ask for a refactor, [a write that exactly fills a buffer](docs/change-examples.md) should still succeed afterward.

## Getting started

The compiler is written in Apace and can compile itself. It supports a subset of the proposed language.

- Build on [Apple silicon](compiler/macos/readme.md) or [Linux x86-64](compiler/readme.md#rebuild-from-source).
- [Write and edit Apace](apps/author/readme.md) with short names, readable source and focused changes.
- [Build a native CLI](compiler/process/readme.md) that reads arguments and files using the experimental process target.
- [Check a function](verification/scalar/readme.md) on every input, including the inspector’s 32-bit range check.
- [Compare two drafts](apps/author/readme.md#see-what-changed) to see which inputs, guarantees and answers changed.
- [Combine concurrent edits](verification/scalar/readme.md#reconcile-a-refactor-with-a-newer-program) and verify a refactor against the latest callers.
- [Verify a bug fix](apps/author/readme.md#verify-a-bug-fix) that lets exact-fit writes succeed and preserves every other case.
- [Replay a verified change with Accord](verification/accord/readme.md) from a local checkpoint.
- [Compile a program to APX 0](compiler/apx/readme.md) and reproduce the reversal image byte for byte.
- [Try `apace-inspect`](apps/inspect/readme.md) to read Mach-O sections, ELF segments and [APX](docs/apx.md) declarations without executing the input.

## Running the tests

From the repository root, pass your native compiler to [the test runner](tests/run.sh). It builds private copies of the tools and removes them when it finishes.

```sh
tests/run.sh "$work/mac0"       # Apple silicon
tests/run.sh "$b/b2"            # Linux x86-64
```

To run individual suites, add one or more of `author`, `inspect`, `apx`, `verification`, `examples` and [`conformance`](compiler/conformance/readme.md). The APX and inspector tests need `xxd`. The inspector also needs `truncate`. The release and service examples need `xxd` and OpenSSL 3 or later on your path. They use local fixtures and do not deploy a service.

Run `tests/run.sh PATH_TO_COMPILER_B process` separately for the native process target, including the [file-based inspector](apps/inspect/readme.md#open-a-file-by-name). It needs the platform assembler and linker, `xxd` and `truncate`.

[Apache License 2.0 with a runtime library exception](license.md)

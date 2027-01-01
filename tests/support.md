# Native test suites

Run `.build/test .build/c2 inspect` from the repository root to build and run one suite from the current sources. The [launcher](launch.draft) starts a private build with the supplied C2. The [runner](run.draft) builds the selected groups from [bootstrap/commands](../bootstrap/commands), including commands invoked by other tests. Use the suite name in the first column for a command that belongs to one suite. For commands shared across suites, use `dev` and include them in the runner's build steps. The [freshness test](freshness.draft) in the tools suite changes a helper after building a passing test and checks that the new failure is reported without overwriting the old executable.

Start a named draft with an Apace header and a `suite` function. The runner appends [support.draft](support.draft), [cli.draft](../apps/cli.draft) and the process library. The support code provides the `run` entry, creates a private workspace, sets `APACE_TASK_DIR` inside it and cleans up afterward. The working directory stays at the repository root. Command-line arguments are available from index 1.

```lisp
(apace 0)
(fn suite (export)
  (contract (in) (out bool) (require true) (ensure true))
  (body
    (let cmd (call cli_add (call t_author (bytes 8192 "list"))
                 (bytes 8192 "docs/fixtures/reverse.apace"))
      (and (call t_run cmd (u32 0))
      (and (call t_is (call t_err) (bytes 8192 ""))
           (call t_has (call t_out) (bytes 8192 "exchange")))))))
```

Use nested `and` calls for a sequence of checks. Assertions return true on success or print a diagnostic and stop the suite immediately. Use `t_check` to add context to an ordinary boolean expression. The suite itself should return true on success.

Text, paths and data blocks have type `(array u8 8192)`. Text and paths end at the first zero byte. Use `(bytes 8192 "…")` for short literals. A command is a `(pair (array u8 8192) u32)`. Start with `(call cli_cmd executable)` or `(call t_author action)` and append arguments with `(call cli_add command argument)`. For a fixed command, `(pair (bytes 8192 "printf\x00%s\x00abc") (u32 3))` packs three arguments. Each command including its terminators must fit one block. See the [command helpers](../apps/cli.md).

| Call | Result |
|---|---|
| `t_check(ok, label)` | Assert a boolean condition. |
| `t_context(message)` | Set a label to print on subsequent failures. Pass an empty string to clear it. |
| `t_usage(message)` | Print a usage error with a newline, clean up and exit with status 2. |
| `t_author(action)` | Command starting with `apps/author/apace-author` and the given action. |
| `t_run(cmd, status)` | Run with empty stdin and assert the expected `u32` status. |
| `t_input(cmd, text, status)` | Run with text on stdin and assert the status. |
| `t_file(cmd, path, status)` | Run with a file on stdin and assert the status. |
| `t_out()`, `t_err()` | Paths to the last command’s captured stdout and stderr. These files are replaced on the next run. |
| `t_path(name)` | Absolute path inside the private workspace. Use a relative name. |
| `t_write(path, text)` | Write text to a new file or replace a previous fixture. |
| `t_bytes(path, data, count)` | Write the first `count` bytes of a block, including zeros. |
| `t_read(path)` | Read the first block, zero-padded if short. |
| `t_size(path)` | File size as `u32`. |
| `t_same(left, right)` | Assert two files have identical bytes. |
| `t_equal(path, data, count)` | Assert the complete file matches exactly `count` bytes of a block. |
| `t_is(path, text)` | Assert exact file contents, including any final newline. |
| `t_has(path, text)` | Assert the file contains this text. |
| `t_contains(text, part)` | Return a boolean substring test without asserting. |
| `t_find(text, part)` | First byte offset of a substring, or `(u32 4294967295)` if absent. |
| `t_slice(text, start, count)` | Copy a byte range into a zero-filled block. |
| `t_replace(text, old, fresh)` | Replace all nonoverlapping occurrences. The search string must be nonempty and the result must fit in one block including its terminator. |

Use `cli_copy` to save a capture under a new name. To run commands outside the checkout, supply absolute tool and input paths before changing directories. The runner reserves `APACE_TEST_WORK`, `APACE_TEST_CONTEXT` and the names `.stdin`, `.stdout` and `.stderr` in the workspace.

## Check JSON reports

For suites reading a JSON report, also append [json.draft](json.draft). `t_json(path)` checks that the file contains one complete JSON object, allowing whitespace around it. The parser checks nested values, string escapes, UTF-8 and number syntax. Assert any extra formatting requirements, such as a final newline, separately.

`t_field(path, name)` performs the same validation and returns the last top-level value for a nonempty key spelled exactly as given in the file. A missing field gives an empty block. Values retain their original spelling, including quotes on strings. For example, to check that the report contains the number 3 in its `preserved` field, use the following expression.

```lisp
(call t_check
  (call cli_eq (call t_field (call t_out) (bytes 8192 "preserved")) (bytes 8192 "3"))
  (bytes 8192 "Expected three preserved functions."))
```

Reports fit in 1 MiB with up to 128 nested container levels below the root. Extracted values fit in 8,191 bytes. Use `t_json` with `t_has` to check a fragment of a larger array.

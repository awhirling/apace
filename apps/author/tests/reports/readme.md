# Planner diff fixtures

[The task suite](../tasks.draft) compares each JSON response byte for byte, including the final newline. The checker executable varies by platform and build. The suite substitutes its digest for `<checker>` and the validated report ID for `<report>`. It also checks that swapping the file and stdin leaves the report unchanged and that attaching a task gives the report a distinct ID.

The two large-count examples exercise contract changes. In [any.json](any.json), 256 newly permitted answers on each of 16,777,216 inputs yield 4,294,967,296 pairs. [partial.json](partial.json) records only witnessed changes because the checker reaches its work limit.

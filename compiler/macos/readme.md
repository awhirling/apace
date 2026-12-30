# Apace B for Apple silicon

The [front end](frontend.apace), [little-endian word operations](words.apace), [memory passes](memory.apace), [layout passes](layout.apace), [optimizer](optimize.apace), [arm64 backend](arm64.apace) and [Mach-O writer](macho.apace) are Apace definitions for compiler B. The compiler reads one canonical Apace stream on stdin and emits a relocatable object on stdout. See the [target notes](../../docs/macos.md) for the calling convention and object layout.

## Compile a program on the Mac

With the native compiler from the rebuild below, run these commands from the repository root. The compiler, the application and all tests are written in Apace. Apple's driver links the object with libSystem and signs the executable locally. No Linux environment is needed after the first build.

```sh
set -eu
umask 077
out=$(mktemp -d /tmp/apace-run.XXXXXXXX)
"$work/mac0" < apps/inspect/inspect.apace > "$out/apace-inspect.o"
xcrun clang -arch arm64 -mmacosx-version-min=11.0 -Wl,-adhoc_codesign "$out/apace-inspect.o" -o "$out/apace-inspect"
codesign --verify --strict "$out/apace-inspect"
"$out/apace-inspect" < bootstrap/seed/0/expander.elf
```

The [inspector](../../apps/inspect/readme.md) runs on macOS and reads Linux x86-64 ELF files. Keep outputs in private directories, discard files on failure and only execute trusted programs.

## Optimizations

The compiler applies [these passes](../../docs/macos.md#optimizations) automatically. On this Apple silicon Mac, the median peak resident size over five compilations fell as follows. Each row uses identical input bytes for the two builds.

| Compiler input | Prior build | With memory passes |
|---|---:|---:|
| [Reverse](../../docs/fixtures/reverse.apace), 851 bytes | 185.47 MiB | 2.80 MiB |
| [Inspector](../../apps/inspect/inspect.apace), 8,522 bytes | 185.48 MiB | 3.11 MiB |
| Previous compiler source, 131,258 bytes | 185.59 MiB | 7.64 MiB |
| Compiler source after memory passes, 140,860 bytes | 185.61 MiB | 7.94 MiB |

The current compiler reserves 133.22 MiB for static frames. The shared type schedule takes 2 MiB. Computing scope ends on demand freed another 2 MiB, and the name index adds just over 16 KiB. Only pages it touches need to become resident. Larger inputs can touch more pages. To repeat a measurement after rebuilding, run `/usr/bin/time -l "$work/mac0" < "$work/mac.apace" > /dev/null` and divide the maximum resident set size by 1,048,576. Use the same source and output destination for both compilers.

The generated inspector has the following sizes in bytes.

| Build | Object | `__text` | Writable frames |
|---|---:|---:|---:|
| With constant bytes, array destinations and local registers | 13,192 | 12,628 | 16,909,288 |
| With frame ordering and loop reuse added | 9,680 | 9,116 | 16,860,820 |
| With memory passes added | 9,672 | 9,108 | 16,860,816 |
| With block caching, short copies and loop registers | 9,584 | 9,020 | 16,860,816 |
| With frame bases, short branches and comparison fusion | 7,932 | 7,368 | 16,860,816 |
| With scalar folding, forwarding and register calls | 6,100 | 5,536 | 16,860,816 |
| With short-circuit branches, range analysis and leaf functions | 5,080 | 4,516 | 16,860,816 |
| With native little-endian reads | 4,932 | 4,368 | 16,860,816 |

Use `wc -c "$work/inspect.o"` and `otool -l "$work/inspect.o"` after the rebuild. Each text section contains 45 inline data words. Subtract them from the word counts to obtain 3,112, 2,234, 2,232, 2,210, 1,797, 1,339, 1,084 and 1,047 instructions. These are static counts. The 16 MiB input limit is unchanged.

All seven leaf functions in the inspector omit their stack frames. The `word` reader checks `p <= len(d) - 4` at entry. After that check, `word` reads four bytes with one `ldr`. The `half` reader uses `ldrh` after its two-byte check. To inspect the emitted code, run `otool -tvV "$work/inspect.o"`.

The inspector skips non-loadable headers without copying its accumulator. Each loadable header stages 103 writes in 824 bytes and commits them in order. Full-output copies remain outside the header loop. The 35-byte error message fits in nine inline words including padding. The error path copies them once and clears the unused suffix.

## Rebuild from Linux B2

Start in an isolated Linux x86-64 environment after the [verified B2 build](../readme.md#rebuild-from-source). Use the same shell with `b` and `work` still set. B has a single canonical source stream with no imports. The following assembly of that stream keeps the pinned Linux source intact. The Mac build replaces the scanner and grammar helpers and omits unused Linux encoding helpers. The substitutions in `compile` select indexed name lookup, shared type scheduling, staging, slot assignment, native word operations, ARM64 row sizing and Mach-O emission. Sort the combined definitions by ID with the stream header first. The input and assembled source checks guard against changes to the splice points.

```sh
set -eu
umask 077
sha256sum -c compiler/macos/sha256sums
LC_ALL=C sed '
/(label keyword) /d
/(label atom) /d
/(label child_role) /d
/(label shape_error) /d
/(label digit_value) /d
/(label padding) /d
/(label row_width) /d
/(label native_width) /d
/(label displacement) /d
/(label word_bytes) /d
/(label compile) / {
 # Scan and classify each token directly in the input.
 s/(let chunk (loop (part (fill u8 129 0)).* (let a (call atom (first chunk) len_token)/(let chunk (call atom input pos used c) (let len_token (second chunk) (let a (first chunk)/
 # Pack signature and body work in postorder at opposite ends of one array.
 s/(use shift_bit /(use typed_role @c68d978bd98d9b5b30701a1894eddc43) (use scheduled_node @0e1ce423e551d7ccd40d8f1f690f3f75) &/
 s/(let inferpass /(let schedule (loop (jobs (pair (pair (u32 0) (u32 0)) (fill u32 524424 (u32 0)))) (index (range nodes)) (let i (at post index) (let role (at roles i) (let front (first (first jobs)) (let back (second (first jobs)) (if (or (eq role 81) (eq role 108)) (next (pair (pair (add front (u32 1)) (second (first jobs))) (put (second jobs) front i))) (if (call typed_role role) (next (pair (pair (first (first jobs)) (add back (u32 1))) (put (second jobs) (sub (sub nodes (u32 1)) back) i))) (next (pair (pair (first (first jobs)) (second (first jobs))) (second jobs))))))))) (finish jobs)) (let signature_end (add defined (first (first schedule))) (let typed_end (add signature_end (second (first schedule))) &/
 s/ (let message (call diagnostic (first graphpass))/)))&/
 s/(eq position (mul nodes (u32 3)))/(eq position typed_end)/
 s/(let first_pass (gt nodes position) (let signatures (gt (mul nodes (u32 2)) position) (let order (if first_pass position (sub position (if signatures nodes (mul nodes (u32 2))))) (let i (at post order)/(let i (call scheduled_node position defined signature_end nodes defns (second schedule))/
 s/(if first_pass (next/(if (gt defined position) (next/
 s/(if (or (eq role 100) (not (eq signatures .* (let parent (at up i) (let owner (at roles parent) (let parent_op/(let parent (at up i) (let owner (at roles parent) (let parent_op/
 s/(sub order (u32 1))/(sub (at rank i) (u32 1))/g
 s/)))) (finish (pair (pair 4 (pair used 8)) infer))/ (finish (pair (pair 4 (pair used 8)) infer))/
 s/(turn_index (range (mul nodes (u32 3)))).* (next measure) (let x (at lhs key)/(turn_index (range typed_end)) (let widths measure (let i (call scheduled_node turn_index defined signature_end nodes defns (second schedule)) (let key (add i (u32 4)) (let family (at families key) (if (eq family 0) (next measure) (let x (at lhs key)/
 s/(next (put measure key span))))))/(next (put measure key span))/
 # Extend slot assignment and select the ARM64 backend.
 s/(use transfer @.*(use displacement @[^)]*)/(use batchable @da640000000000000000000000000037) (use leaf_function @bf322bd468a6128ae4cf5612fdc524f8) (use in_register @b0dde4777ea34c7d521a514af3e7f392) (use loop_storage @da640000000000000000000000000035) (use unchanged @da640000000000000000000000000033) (use trip_count @da640000000000000000000000000036) (use is_append @65a43979ce1dccbd4553e8fb1f2a2c6c) (use place_update @da640000000000000000000000000020) (use borrow_result @e71a047bf8bc8a4c1e9d660aa3402d4c) (use initial_count @b12c288ab1d69899f8f267c907267a6c) (use test_path @9bf444b01c2b8a5723fc8e6e1cb2e36e) (use relocate @da640000000000000000000000000032) (use needs_lowering @9cb768f03d750c6ba2a933ee6073695c) (use commit_array @da640000000000000000000000000039) (use transfer @83b52b38921349efac76696c3e2c08ac) (use lower_byte @da640000000000000000000000000022) (use live_output @9513d89bb8e39cf9799a8906eca56cd9) (use range_fact @f0b174f04cd317b2d98d317546d0bc6c) (use test_jump @1e38544e71f5d5cf84e96cf0062a7ee1) (use literal_row_choice @f23c51af108051fe952f37cd947e5d95) (use scalar @da64000000000000000000000000002a) (use row_marks @ee994c6db443aa1b1e8d9b125991c01d) (use arm_width @da64000000000000000000000000001a) (use next_phase @f11d0304c38c35a3f150a70022dccf57) (use emit_macho @da64000000000000000000000000001f)/
 s/(if (eq op 32) 2 3)/(if (eq op 32) 2 (if (and (eq op 41) (call batchable i (at lhs ty) (at widths ty) ends kinds val link)) 7 3))/
 s/(if (eq tag 3) (if (loop (match_path (pair i i))/(if (or (eq tag 3) (eq tag 7)) (if (loop (match_path (pair i (if (eq tag 7) (add i (u32 4)) i)))/
 s/(let held (add saved /(let held (add (if (eq tag 7) (add saved (mul (call trip_count i ends kinds val) (u32 2))) saved) /
 s/(let append (and (eq phase 9) (or (eq tag 2) (eq tag 4)))/(let append (and (eq phase 9) (or (eq tag 7) (or (eq tag 2) (eq tag 4))))/
 s/(let index_node (at ends (add task (u32 2))) .* (pair task (u32 0)))))/(pair (pair (call commit_array task loop_id parts update_of staged places ends kinds val types lhs widths) 1) (pair task (u32 0)))/
 s/(let base (at tails loop_id) (let words /(let words /
 s/(let after_state (add base words)/(let storage (call loop_storage role loop_id words (if (le (at types loop_id) (u32 4)) (u32 1) (at widths (at types loop_id))) roles kinds link ends places tails) (let after_state (second storage)/
 s/(let copy_state (and (eq op 44) (not (eq (at staged i) 1)))/(let copy_state (and (eq op 44) (not (or (eq (at staged i) 1) (call unchanged (add i (u32 2)) loop_id kinds link))))/
 s/(eq op 44)) base (at places loop_id)/(eq op 44)) (first storage) (at places loop_id)/
 s/(let places (first (second (first (second slotspass))))/(let placement (call relocate (first (second (first (second slotspass)))) (first (second (second (second slotspass)))) nodes roles defns defined (second (first (first (second slotspass)))) link ends) (let places (first placement)/
 s/(let write_here (or (gt tag 0)/(let write_here (or (or (gt tag 0) (call place_update owner operator col tag (at kinds (add i (u32 1)))))/
 s/(put (first (first (second slots))) i start)/(put (first (first (second slots))) i (call initial_count i start high dest entry nodes up roles kinds ends link val starts places))/
 s/(pair (at val b) (pair d (u32 0)))) 9)/(pair (at (first (first (second (second slotspass)))) i) (pair d (u32 0)))) 9)/
 s/(call transfer (mul (at places (add (at ends (add (at ends (add fn_target (u32 6))) (u32 2))) (u32 2))) (u32 4)) d words)/(let source (mul (at places (add (at ends (add (at ends (add fn_target (u32 6))) (u32 2))) (u32 2))) (u32 4)) (if (and (le (u32 1024) words) (call live_output i entry up roles kinds ends link)) (pair (pair 52 source) (pair d (pair (at rhs bytes_type) (u32 0)))) (call transfer source d words)))/
 s/(put (second (first (first slots))) update held)/(put (put (second (first (first slots))) update held) i shared)/
 s/(let limit (if (or write_here (gt alias_node (u32 0)))/(let shared (if write_here (u32 0) (call borrow_result i item_words alias_node nodes up roles kinds link progress)) (let limit (if (or (gt shared (u32 0)) (or write_here (gt alias_node (u32 0))))/
 s/ (next (pair (pair (pair (first (first (first slots))) (second (first (first slots)))) (pair (first (second (first slots))) (second (second (first slots)))))/) (next (pair (pair (pair (first (first (first slots))) (second (first (first slots)))) (pair (first (second (first slots))) (second (second (first slots)))))/
 s/(if (eq op 2) (pair (pair (pair (pair 5 d) (pair (at val i) (pair (u32 0) (u32 0)))) 9) (pair (u32 0) (u32 0)))/(if (eq op 2) (call lower_byte i d up roles kinds ends val places)/
 s/) event) (pair more (first (second cmd)))/) (if (eq code 49) (at rank rd) event)) (pair more (first (second cmd)))/
 s/(u32 470) (fill u32 1048576/(u32 984) (fill u32 1048576/
 s/(call native_width code rb rc)/(call arm_width code ra rb rc rd (or (eq row_count (u32 0)) (eq (at codes (sub row_count (u32 1))) 1)))/
 s/(sub file_bytes (u32 149))/(sub file_bytes (u32 172))/
 s/(let adapter (sub file_bytes .* (let message (call diagnostic (first lowerpass))/(call emit_macho kinds ends val file_bytes (mul high (u32 4)) (mul (at places entry) (u32 4)) (at rhs input_type) (at rhs bytes_type) (at targets (add entry (u32 1))) row_count offsets targets codes aa bb cc dd used)))))))))) (let message (call diagnostic (first lowerpass))/
 s/ (let message (call diagnostic (first slotspass))/) (let message (call diagnostic (first slotspass))/
 s/(call emit_macho kinds ends val file_bytes (mul high (u32 4)) (mul (at places entry) (u32 4)) (at rhs input_type) (at rhs bytes_type) (at targets (add entry (u32 1))) row_count offsets targets codes aa bb cc dd used)/(let written (call emit_macho kinds ends val file_bytes (mul high (u32 4)) (mul (at places entry) (u32 4)) (at rhs input_type) (at rhs bytes_type) (at targets (add entry (u32 1))) row_count offsets targets codes aa bb cc dd used) (first written))/
 s/(call transfer (if (eq op 28) sa (add sa (mul (if (le (at lhs ta) (u32 4)) (u32 1) (at widths (at lhs ta))) (u32 4)))) d words)/(let source (if (eq op 28) sa (add sa (mul (if (le (at lhs ta) (u32 4)) (u32 1) (at widths (at lhs ta))) (u32 4)))) (if (and (le (u32 1024) words) (call live_output i entry up roles kinds ends link)) (pair (pair 52 source) (pair d (pair (at rhs bytes_type) (u32 0)))) (call transfer source d words)))/
 s/(let write_here (or (or (gt tag 0)/(let write_here (or (or (or (gt tag 0) (and (eq owner 82) (and (eq operator 26) (and (eq col (u32 2)) (and (eq (at kinds i) 0) (and (eq (at kinds (add i (u32 1))) 26) (call is_append (at link (add parent (u32 2))) kinds ends link val)))))))/
 s/(let fn_target (at link a) (let arg/(let fn_target (at link a) (if (and (gt words (u32 0)) (call is_append fn_target kinds ends link val)) (if (eq phase 0) (pair (pair (if (eq (at borrowed b) 1) (pair (pair 29 sb) (pair d (pair words (u32 0)))) (call transfer sb d words)) 1) (pair (u32 0) (u32 0))) (pair (pair (pair (pair 53 sc) (pair d (pair (sub words (u32 1)) (u32 0)))) 9) (pair (u32 0) (u32 0)))) (let arg/
 s/ (if (eq op 27) (pair (pair (pair (pair 9 sa)/) (if (eq op 27) (pair (pair (pair (pair 9 sa)/
 s/(let cmd (if (and (eq role 109)/(let cmd (if (and (eq role 80) (and (not (eq (at up (at up parent)) entry)) (call in_register col ta (at borrowed a)))) (pair (pair (pair (pair 55 sa) (pair (sub col (u32 1)) (pair (u32 0) (u32 0)))) 0) (pair (u32 0) (u32 0))) (if (and (eq role 109)/
 s/(pair (pair 1 (u32 0)) (pair (u32 0) (pair (u32 0) (u32 0))))/(if (le (at types (at up parent)) (u32 4)) (pair (pair 1 (mul (at places (add (at ends (add parent (u32 2))) (u32 2))) (u32 4))) (pair (u32 0) (pair (u32 1) (u32 0)))) (pair (pair 1 (u32 0)) (pair (u32 0) (pair (u32 0) (u32 0)))))/
 s/(pair (pair 4 (add fn_target (u32 1))) (pair (u32 0) (pair (u32 0) (u32 0)))) 2) (pair (u32 0) (u32 0)))/(if (le (at types i) (u32 4)) (pair (pair 4 (add fn_target (u32 1))) (pair d (pair (u32 1) (u32 0)))) (pair (pair 4 (add fn_target (u32 1))) (pair (u32 0) (pair (u32 0) (u32 0))))) (if (le (at types i) (u32 4)) 9 2)) (pair (u32 0) (u32 0)))/
 s/(pair (pair (if (eq (at borrowed (add param (u32 2))) 1)/(pair (pair (if (call in_register (at ordinal param) (at types (add param (u32 2))) (at borrowed (add param (u32 2)))) (pair (pair 54 (mul (at places arg) (u32 4))) (pair (sub (at ordinal param) (u32 1)) (pair (if (and (eq (at borrowed (add param (u32 2))) 1) (eq (at borrowed arg) 0)) (u32 1) (u32 0)) (u32 0)))) (if (eq (at borrowed (add param (u32 2))) 1)/
 s/ 1) (pair (at ends arg) (at ends param))/) 1) (pair (at ends arg) (at ends param))/
 s/ (let item (first (first cmd))/) (let item (let raw (first (first cmd)) (let initial (first (first raw)) (if (or (and (eq initial 6) (eq (at kinds a) 22)) (and (and (eq initial 5) (eq op 22)) (or (eq (at roles parent) 12) (eq (at roles parent) 13)))) (pair (pair 0 (u32 0)) (pair (u32 0) (pair (u32 0) (u32 0)))) (if (or (and (le 17 initial) (le initial 25)) (and (eq initial 5) (and (eq role 82) (and (le 35 parent_op) (le parent_op 40))))) (call literal_row_choice raw i op parent parent_op col kinds ends val types rhs) raw))))/
 s/(let rd (second (second (second item)))/(let rd (bor (second (second (second item))) (if (and (eq role 82) (and (eq tag 0) (or (and (eq code 4) (eq rc (u32 1))) (and (eq more 9) (call scalar code rc))))) (call row_marks code (at roles parent) parent_op col) (u32 0)))/
 s/(let item (let raw (first (first cmd)) (let initial (first (first raw))/(let item (let raw (first (first cmd)) (let initial (first (first raw)) (if (and (gt path (u32 0)) (or (eq phase 9) (eq initial 9))) (if (or (eq op 27) (or (eq op 33) (eq op 34))) (pair (pair 0 (u32 0)) (pair (u32 0) (pair (u32 0) (u32 0)))) (call test_jump path d))/
 s/(eq initial 6) (eq (at kinds a) 22)/(eq initial 6) (or (gt (band (at emitflags a) (u32 3758096383)) (u32 0)) (eq (at kinds a) 22))/
 s/raw)))) (let more (second (first cmd))/raw))))) (let more (second (first cmd))/
 s/(call row_marks code (at roles parent) parent_op col)/(call row_marks code (at roles parent) parent_op col path)/
 s/(pair (put (first (second (first slots))) i high) (second (second (first slots))))) (pair (pair (first (first (second slots))) (second (first (second slots)))/(pair (put (first (second (first slots))) i high) (second (second (first slots))))) (pair (pair (first (first (second slots))) (put (second (first (second slots))) i (convert u32 (call leaf_function i (at ends i) kinds)))/
 s/(put (first (second (first slots))) type_node high)/(put (first (second (first slots))) type_node (if (and (eq role 80) (and (not (eq fn_now entry)) (and (eq (at emitflags fn_now) (u32 1)) (call in_register (at ordinal i) (at types type_node) (if indirect 1 0))))) (add (u32 536870911) (at ordinal i)) high))/
 s/(gt dest (u32 67108864))/(and (gt dest (u32 67108864)) (not (and (le (u32 536870912) dest) (and (le dest (u32 536870919)) (and (gt alias_node (u32 0)) (eq dest (at places alias_node)))))))/
 s/(call in_register col ta (at borrowed a))/(and (le sa (u32 268435456)) (call in_register col ta (at borrowed a)))/
 s/(if (le (at types (at up parent)) (u32 4)) (pair (pair 1 (mul (at places (add (at ends (add parent (u32 2))) (u32 2))) (u32 4))) (pair (u32 0) (pair (u32 1) (u32 0)))) (pair (pair 1 (u32 0)) (pair (u32 0) (pair (u32 0) (u32 0)))))/(let leaf (at emitflags (at up parent)) (if (le (at types (at up parent)) (u32 4)) (pair (pair 1 (mul (at places (add (at ends (add parent (u32 2))) (u32 2))) (u32 4))) (pair leaf (pair (u32 1) (u32 0)))) (pair (pair 1 (u32 0)) (pair leaf (pair (u32 0) (u32 0))))))/
 s/(pair (u32 984) (fill u32 1048576 (u32 0)))/(pair (u32 984) (pair (fill u32 1048576 (u32 0)) (fill u32 524424 (u32 0))))/
 s/(let offsets (second (second (second (first lower))))/(let limits (second (second (second (second (first lower))))) (let offsets (first (second (second (second (first lower)))))/
 s/(let offsets (second (second (second (first (second lowerpass)))))/(let offsets (first (second (second (second (first (second lowerpass))))))/
 s/(let item (let raw (first (first cmd))/(let numeric (and (eq role 82) (and (eq phase 0) (and (le (u32 3) (at types i)) (le (at types i) (u32 4))))) (let fact (if numeric (call range_fact i op kinds roles up ends link limits val types rhs) (pair false (u32 4294967295))) (let item (let raw (first (first cmd))/
 s/(pair total (put (second (second (second (first lower)))) row_count (sub file_bytes (u32 172))))/(pair total (pair (put (first (second (second (second (first lower))))) row_count (sub file_bytes (u32 172))) (put (second (second (second (second (first lower))))) i (if numeric (bnot (second fact)) (at limits i)))))/
 s/ (finish (pair (pair 4 (pair used 2)) lower))/)))) (finish (pair (pair 4 (pair used 2)) lower))/
 s/(let code (first (first item))/(let code (let kind (first (first item)) (if (and (eq kind 10) (gt (first (second item)) (bnot (at limits b)))) 0 (if (and (eq kind 32) (first fact)) 13 (if (and (first fact) (eq op 31)) (if (le 30 kind) (add kind 28) (add kind 30)) kind))))/
 s/(let rd (bor (second (second (second item)))/(let rd (bor (if (and (first fact) (and (not (eq op 31)) (or (and (le 20 code) (le code 25)) (and (le 40 code) (le code 43))))) (bor (second (second (second item))) (u32 536870912)) (second (second (second item))))/
 s/(pair (fill u32 524424 (u32 0)) (fill u8 524424 0)) (pair (u32 0) (pair (u32 0) (u32 0)))))) (which (range nodes)) (let borrowed/(pair (fill u32 524424 (u32 0)) (fill u32 524424 (u32 0))) (pair (u32 0) (pair (u32 0) (u32 0)))))) (which (range nodes)) (let borrowed/
 s/(put (second (first (second slots))) i (if (and write_here (not (eq tag 3))) 1 0))/(put (second (first (second slots))) i (bor (if (and write_here (not (eq tag 3))) (u32 536870912) (u32 0)) (if (eq (at types i) (u32 2)) (if (or (eq owner 12) (eq owner 13)) (if (eq (at kinds i) 22) (u32 0) (if (eq owner 13) (u32 1073741893) (if (eq (at up (at up parent)) entry) (u32 1073741891) (u32 1073741892)))) (if (and (eq operator 25) (and (eq col (u32 1)) (or (eq owner 82) (eq owner 96)))) (at ends i) (let inherited (band (at emitflags parent) (u32 3758096383)) (if (eq inherited (u32 0)) (u32 0) (call test_path operator parent (eq col (u32 1)) inherited))))) (u32 0))))/
 s/(let emit_it (eq (at emitflags i) 1)/(let path (band (at emitflags i) (u32 3758096383)) (let emit_it (gt (band (at emitflags i) (u32 536870912)) (u32 0))/
 s/(let rc (first (second (second item)))/(let rc (if (and (eq code 13) (eq (first (first item)) 32)) (u32 1) (first (second (second item))))/
 # Metadata still records its target. Skip empty expression continuations.
 s/(let i (at post event) (let role (at roles i) /&(if (not (call needs_lowering role (at kinds i))) (if (le (u32 1048576) row_count) (stop (pair (pair 4 (pair (at loc i) 2)) lower)) (next (pair (pair (pair (add event (u32 1)) (pair 0 (u32 0))) (pair (pair (u32 0) row_count) (pair file_bytes (pair (first (second (second (second (first lower))))) (second (second (second (second (first lower))))))))) (pair (pair (pair (put (first (first (first (second lower)))) i row_count) (second (first (first (second lower))))) (pair (first (second (first (second lower)))) (second (second (first (second lower)))))) (pair (pair (first (first (second (second lower)))) (second (first (second (second lower))))) (pair (first (second (second (second lower)))) (second (second (second (second lower)))))))))) /
 s/(next (pair (pair (pair (if (eq more 0)/(let resume_phase (call next_phase more path tag code number parent_op) (next (pair (pair (pair (if (eq resume_phase 0)/
 s/(pair more (first (second cmd)))/(pair resume_phase (first (second cmd)))/
 s/ (finish (pair (pair 4 (pair used 2)) lower))/))&/
 # Skip bookkeeping on operators and ordinary expressions.
 s/(let fail_code /(if (eq want 92) (next (pair (pair (put (first (first grammar)) i want) (second (first grammar))) (pair (first (second grammar)) (second (second grammar))))) (let fail_code /
 s/(if (and (eq want 91) /(if (eq want 82) (next (pair (pair (put (first (first grammar)) i want) (second (first grammar))) (pair (first (second grammar)) (second (second grammar))))) (if (and (eq want 91) /
 s/ (finish (pair (if (eq (at arity (u32 0))/)) (finish (pair (if (eq (at arity (u32 0))/
 # Index visible names by length and first byte. Search sorted definition IDs.
 s/(use typed_role /(use live_head @d9913eb0272f6e05529e62284bf88e5e) (use name_key @915ba5ee664075f5c50130d4bf58d7d4) (use definition_index @1698f1b5e1eaa448ac79a2cbcb2a56ef) (use typed_role /
 s/(names (pair (pair (u32 0) (pair (fill u32 524424 (u32 0)) (fill u32 524424 (u32 0))))/(names (pair (pair (fill u32 4128 (u32 0)) (fill u32 524424 (u32 0)))/
 s/(let previous (first (second (first names))) (let expires (second (second (first names)))/(let previous (second (first names))/
 s/(let trimmed (loop (prior active).* (finish (u32 0))) (let block /(if (or (eq role 92) (or (eq role 91) (or (and (eq role 81) (not (eq k 1))) (and (eq role 82) (and (or (eq k 0) (or (eq k 2) (or (eq k 22) (or (eq k 23) (eq k 47))))) (and (eq part 14) (not (eq (at kinds (add parent (u32 1))) 24)))))))) (next (pair (pair (first (first names)) (second (first names))) (pair (first (second names)) (pair (first (second (second names))) (second (second (second names))))))) (let block /
 s/(let live (if block item_binding (if opens binding trimmed)) (let declaration /(let declaration /
 s/(let found (if (or declaration refname) (loop (sym live)/(let pool (if (or declaration refname) (call live_head (at active (call name_key i input loc val)) i roles up ends previous) (u32 0)) (let found (if (or declaration refname) (loop (sym (if opens binding pool))/
 s/(eq sym binding)) trimmed (at previous sym)/(eq sym binding)) pool (at previous sym)/
 s/(loop (unused (u32 0)) (j (range defined)).* (finish (u32 0))) (u32 0)) (if (and declaration /(call definition_index input here defns defined loc) (u32 0)) (if (and declaration /
 s/(next (pair (pair (if (or (eq role 83).* (at ends fun))))) (pair (put (first (second names)) /(if (and refname (and (eq role 82) (not opens))) (next (pair (pair (first (first names)) (second (first names))) (pair (put (first (second names)) i (if (eq (at roles found) 112) found (add found (u32 1)))) (pair fun part)))) (let publishes (or (eq role 83) (or (eq role 85) (eq role 112))) (let insert (if publishes i (if (eq role 98) (u32 0) binding)) (let bucket (if (eq insert (u32 0)) (u32 0) (call name_key insert input loc val)) (let second_key (if block (call name_key item_binding input loc val) (u32 0)) (let prior (if publishes pool (if (eq insert (u32 0)) (u32 0) (call live_head (at active bucket) i roles up ends previous))) (let prior_item (if block (if (eq bucket second_key) insert (call live_head (at active second_key) i roles up ends previous)) (u32 0)) (next (pair (pair (put (put (first (first names)) bucket insert) second_key item_binding) (put (put (second (first names)) insert prior) item_binding prior_item)) (pair (put (first (second names)) /
 s/ (finish (pair (pair 0 (pair (u32 0) 0)) names)/)))))) (finish (pair (pair 0 (pair (u32 0) 0)) names)/
 # Skip metadata in type scheduling, staging and slot assignment.
 s/(call typed_role role)/(and (not (eq role 92)) (call typed_role role))/
 s/(let role (at roles i) (let op (if (eq (at kinds i) 0) /(let role (at roles i) (if (eq role 82) (let op (if (eq (at kinds i) 0) /
 s/(and (eq role 82) (and (gt update (u32 0)) (not (eq (at staged update) 2))))/(and (gt update (u32 0)) (not (eq (at staged update) 2)))/
 s/)))))) (finish (pair (pair 0 (pair (u32 0) 0)) staging)/ (next (pair (first staging) (pair (first (second staging)) (second (second staging)))))))))))) (finish (pair (pair 0 (pair (u32 0) 0)) staging)/
 s/(let i (add which (u32 1)) (let role (at roles i) /&(if (eq role 92) (next (pair (pair (pair (first (first (first slots))) (second (first (first slots)))) (pair (first (second (first slots))) (second (second (first slots))))) (pair (pair (first (first (second slots))) (second (first (second slots)))) (pair (first (second (second slots))) (pair (first (second (second (second slots)))) (second (second (second (second slots))))))))) /
 s/ (finish (pair (pair 0 (pair (u32 0) 0)) slots)/) (finish (pair (pair 0 (pair (u32 0) 0)) slots)/
 # Recognize bounded byte readers and four consecutive little-endian writes.
 s/(use lower_byte /(use packed_read @47bceb1916b838cae03ea7cef3d168f8) (use packed_store @1b4eea221acb1f36a7c6c7b768a9dff2) (use lower_byte /
 s/(use range_fact /(use store_step @f6aaece843b15b1b43eb09dbecfefcd8) (use range_fact /
 s/(not (call needs_lowering role (at kinds i)))/(and (not (eq role 82)) (not (call needs_lowering role (at kinds i))))/
 s/(let append (and (eq phase 9) (or (eq tag 7) (or (eq tag 2) (eq tag 4))))/(let append (or (and (eq phase 11) (eq tag 2)) (and (eq phase 9) (or (eq tag 7) (or (eq tag 2) (eq tag 4)))))/
 s/(call commit_array task loop_id parts update_of staged places ends kinds val types lhs widths)/(if (eq (at parts task) 5) (let pos (mul (at places task) (u32 4)) (pair (pair 11 (add pos (u32 4))) (pair pos (pair (mul (at places (at up task)) (u32 4)) (u32 4))))) &)/
 s/(if (and (eq role 92) (eq op 43))/(if (and (eq role 92) (not (eq op 43))) (call packed_read parent (eq op 41) kinds roles up ends link limits val types lhs rhs places borrowed) (if (and (eq role 92) (eq op 43))/
 s/(if (gt (at link i) (u32 0)) (if emit_it /(if (gt (at link i) (u32 0)) (if (and (eq parent_op 32) (and (eq col (u32 2)) (and (le (u32 4) (at rhs (at types parent))) (call packed_store i parent up kinds ends link val)))) (pair (pair (pair (pair 10 (mul (at places (at link i)) (u32 4))) (pair (sub (at rhs (at types parent)) (u32 3)) (pair (u32 0) (u32 0)))) 10) (pair i (sub parent (u32 6)))) (if emit_it /
 s/ (if (eq op 2) (call lower_byte /) (if (eq op 2) (call lower_byte /
 s/(if (eq tag 2) (pair (pair (pair (pair 10 sb)/(if (le 10 phase) (call store_step phase i argument d words (eq tag 2) link places borrowed) (if (eq tag 2) (pair (pair (pair (pair 10 sb)/
 s/ (pair (pair (pair (pair 0 (u32 0)) (pair (u32 0) (pair (u32 0) (u32 0)))) 0) (pair (u32 0) (u32 0)))))))))))) (let numeric /) (pair (pair (pair (pair 0 (u32 0)) (pair (u32 0) (pair (u32 0) (u32 0)))) 0) (pair (u32 0) (u32 0))))))))))))) (let numeric /
 # Keep the full store check. Resume at the enclosing expression and commit saved stores in order.
 s/(and (eq kind 10) (gt (first (second item)) /(and (and (eq kind 10) (not (eq more 10))) (gt (first (second item)) /
 s/(call next_phase more path tag code number parent_op)/(if (le 60 code) 9 (call next_phase more path tag code number parent_op))/
 s/(if (eq code 49) (at rank rd) event))/(if (eq code 49) (at rank rd) (if (le 60 code) (at rank parent) (if (eq more 10) (at rank (second (second cmd))) event))))/
 s/update tail) (u32 0)) i))/update tail) (u32 0)) (if (eq phase 11) argument i)))/
 s/(if append update (u32 0)) i)/(if append update (u32 0)) (if (eq phase 11) argument i))/
}
' compiler/b.apace > "$work/base.apace"
LC_ALL=C sort "$work/base.apace" compiler/macos/frontend.apace compiler/macos/arm64.apace compiler/macos/macho.apace \
    compiler/macos/optimize.apace compiler/macos/layout.apace compiler/macos/memory.apace \
    compiler/macos/words.apace > "$work/mac.apace"
printf '%s  %s\n' 7e180a719d0e15047bc9933ea0e9f631cd33985c9d905c9bae38febe47c9610c "$work/mac.apace" | sha256sum -c -
"$b/b2" < "$work/mac.apace" > "$work/cross"
printf '%s  %s\n' ac00bb1f6528d93801d3917aea8fe3c97bb492730da4c33740fe2d051300c2fd "$work/cross" | sha256sum -c -
chmod 700 "$work/cross"
"$work/cross" < "$work/mac.apace" > "$work/mac0.o"
"$work/cross" < docs/fixtures/reverse.apace > "$work/reverse.cross.o"
"$work/cross" < apps/inspect/inspect.apace > "$work/inspect.cross.o"
```

On the Mac, set `work` to a fresh private directory and transfer `mac.apace`, `mac0.o`, `reverse.cross.o` and `inspect.cross.o` there. Start at the repository root. Keep the same paths for a shared private build directory.

```sh
set -eu
umask 077
printf '%s  %s\n' 7e180a719d0e15047bc9933ea0e9f631cd33985c9d905c9bae38febe47c9610c "$work/mac.apace" | shasum -a 256 -c -
printf '%s  %s\n' d7006580bdf04740a7d245d37a928f542121b5fe78636d7ad53a00a8c37a4ea5 "$work/mac0.o" | shasum -a 256 -c -
link_apace_mac() {
    xcrun clang -arch arm64 -mmacosx-version-min=11.0 -Wl,-adhoc_codesign "$1.o" -o "$1"
    codesign --verify --strict "$1"
    test "$(lipo -archs "$1")" = arm64
}
link_apace_mac "$work/mac0"
"$work/mac0" < "$work/mac.apace" > "$work/mac1.o"
cmp "$work/mac0.o" "$work/mac1.o"
link_apace_mac "$work/mac1"
"$work/mac1" < "$work/mac.apace" > "$work/mac2.o"
cmp "$work/mac1.o" "$work/mac2.o"
link_apace_mac "$work/mac2"
"$work/mac2" < docs/fixtures/reverse.apace > "$work/reverse.o"
cmp "$work/reverse.cross.o" "$work/reverse.o"
"$work/mac2" < apps/inspect/inspect.apace > "$work/inspect.o"
cmp "$work/inspect.cross.o" "$work/inspect.o"
```

The three compiler objects match in all 165,916 bytes. This is a development fixed point under the [seed trust assumptions](../../bootstrap/seed/0/readme.md). The checks compare objects before host linking. The local run used Apple silicon, macOS 27.2.1, SDK 27.0 and linker 27037.1. The deployment target is 11.0. Older OS releases have not been tested.

## Target checks

Continue in the same Mac shell. [Branches](tests/branches.apace) checks a slot at offset 65,536 and both directions of a 2 MiB transfer, including the conditional skip and branch PC. It also checks the first out-of-range word on each side of the signed 19-bit displacement and the encoding of a short conditional branch. The test uses zero-length input and output. [Exits](tests/exits.apace) selects normalized status, length, contract, multiplication and bounds failures by input byte.

```sh
LC_ALL=C sort compiler/macos/tests/branches.apace compiler/macos/arm64.apace \
    compiler/macos/layout.apace compiler/macos/memory.apace > "$work/branches.apace"
"$work/mac0" < "$work/branches.apace" > "$work/branches.o"
"$work/mac0" < compiler/macos/tests/exits.apace > "$work/exits.o"
for name in reverse inspect branches exits
do
    link_apace_mac "$work/$name"
done
"$work/branches" < /dev/null
printf ba > "$work/expected"
printf ab | "$work/reverse" > "$work/output"
cmp "$work/expected" "$work/output"
"$work/inspect" < bootstrap/seed/0/expander.elf > "$work/output"
cmp apps/inspect/tests/expander.txt "$work/output"
for code in 0 1 64 66 67 68 69 70 71
do
    printf '%02x' "$code" | xxd -r -p > "$work/input"
    if test "$code" = 64; then printf x >> "$work/input"; fi
    rc=0
    "$work/exits" < "$work/input" > "$work/output" 2> "$work/error" || rc=$?
    test "$rc" = "$code"
    case "$code" in
        0) cmp "$work/input" "$work/output"
           test ! -s "$work/error" ;;
        1) cmp "$work/input" "$work/error"
           test ! -s "$work/output" ;;
        *) test ! -s "$work/output"
           test ! -s "$work/error" ;;
    esac
done
rc=0
"$work/exits" <&- > "$work/output" 2> "$work/error" || rc=$?
test "$rc" = 65
test ! -s "$work/output"
test ! -s "$work/error"
```

[Registers](tests/registers.apace) checks promotion, adjacent reuse, the branch barrier and the resulting byte offsets. It checks that a scalar return can reuse the result of a call on fallthrough and reloads the result if another branch reaches the return. It distinguishes comparisons consumed only by a branch from live booleans and conditions at a join. [Updates](tests/updates.apace) builds a 16 MiB array with repeated literal writes and a dynamic final update. Allocating a separate buffer per update would exceed B’s storage cap. [Aliases](tests/aliases.apace) exercises borrowed input, a conditional initializer, a private call and both dynamic and constant bounds failures.

```sh
LC_ALL=C sort compiler/macos/tests/registers.apace compiler/macos/arm64.apace \
    compiler/macos/layout.apace compiler/macos/memory.apace compiler/macos/optimize.apace > "$work/registers.apace"
"$work/mac0" < "$work/registers.apace" > "$work/registers.o"
"$work/mac0" < compiler/macos/tests/updates.apace > "$work/updates.o"
"$work/mac0" < compiler/macos/tests/aliases.apace > "$work/aliases.o"
for name in registers updates aliases
do
    link_apace_mac "$work/$name"
done
"$work/registers" < /dev/null
printf '\017' | "$work/updates" > "$work/output"
printf 'compiler checks!\000\000\000\000' > "$work/expected"
cmp "$work/expected" "$work/output"
printf '\000' | "$work/aliases" > "$work/output"
printf '\002' | "$work/aliases" >> "$work/output"
printf 'BACEEaABEe' > "$work/expected"
cmp "$work/expected" "$work/output"
for code in 5 6
do
    rc=0
    printf "\\00$code" | "$work/aliases" > "$work/output" 2> "$work/error" || rc=$?
    test "$rc" = 71
    test ! -s "$work/output"
    test ! -s "$work/error"
done
```

[Layout](tests/layout.apace) checks frame order, equal sizes, an empty frame, an intervening type declaration and an offset inside a 16 MiB frame. [Accumulation](tests/accumulate.apace) checks unchanged iterations, repeated byte indices, word writes, reads of the original state, a loop that needs earlier writes and a `stop` that swaps two values. Input 1 fails the last byte index before a later division by zero. Input 2 reaches that division.

```sh
LC_ALL=C sort compiler/macos/tests/layout.apace compiler/macos/arm64.apace \
    compiler/macos/layout.apace compiler/macos/memory.apace > "$work/layout.apace"
"$work/mac0" < "$work/layout.apace" > "$work/layout.o"
link_apace_mac "$work/layout"
"$work/layout" < /dev/null
"$work/mac0" < compiler/macos/tests/accumulate.apace > "$work/accumulate.o"
link_apace_mac "$work/accumulate"
printf '\000' | "$work/accumulate" > "$work/output"
printf ABCDEFGH > "$work/expected"
cmp "$work/expected" "$work/output"
for key in 1 2
do
    rc=0
    printf "\\00$key" | "$work/accumulate" > "$work/output" 2> "$work/error" || rc=$?
    if test "$key" = 1; then test "$rc" = 71; else test "$rc" = 70; fi
    test ! -s "$work/output"
    test ! -s "$work/error"
done
```

[Memory](tests/memory.apace) checks a borrowed pair and its projection, separate results from two calls, fresh zeros on repeated loop entry, an exit using an alias of the state and a guarantee that reads beyond the reported prefix. [Partial clearing](tests/partial.apace) reuses dirty scratch space from a condition as the beginning of a larger zeroed array. [Output](tests/output.apace) exercises short, empty, oversized and full results with an unaligned capacity.

```sh
for name in memory partial output
do
    "$work/mac0" < "compiler/macos/tests/$name.apace" > "$work/test-$name.o"
    link_apace_mac "$work/test-$name"
done
"$work/test-memory" < /dev/null > "$work/actual"
printf ABCDEFGH | cmp - "$work/actual"
"$work/test-partial" < /dev/null > "$work/actual"
printf 'A\000\000' | cmp - "$work/actual"
for key in 0 1 2 3 4
do
    rc=0
    printf "\\00$key" | "$work/test-output" > "$work/actual" 2> "$work/error" || rc=$?
    case "$key" in
        0) test "$rc" = 0
           printf ABC | cmp - "$work/actual" ;;
        1) test "$rc" = 1
           test ! -s "$work/actual"
           printf ABC | cmp - "$work/error" ;;
        2) test "$rc" = 0
           test ! -s "$work/actual" ;;
        3) test "$rc" = 66
           test ! -s "$work/actual" ;;
        4) test "$rc" = 0
           { printf ABC; dd if=/dev/zero bs=4095 count=1 2>/dev/null; printf Z; } > "$work/expected"
           cmp "$work/expected" "$work/actual" ;;
    esac
    if test "$key" != 1; then test ! -s "$work/error"; fi
done
```

[Widths and registers](tests/speed.apace) compares the size calculation against all 63 row encodings. It also checks the exact encodings of a leaf return, a register addition and a branch on equality. It covers both branch widths, prologues, short copies, literal pools through 64 words, the 64-row lookahead limit and loops with and without calls or nesting. It checks frame selection, the first and last base registers, large immediates and the fallback for unselected regions. [Appends](tests/append.apace) checks nested writes, preserved input and tail words, a full buffer, a different precondition and a failing guarantee.

```sh
LC_ALL=C sort compiler/macos/tests/speed.apace compiler/macos/arm64.apace \
    compiler/macos/layout.apace compiler/macos/memory.apace compiler/macos/optimize.apace > "$work/speed.apace"
"$work/mac0" < "$work/speed.apace" > "$work/speed.o"
link_apace_mac "$work/speed"
"$work/speed" < /dev/null
"$work/mac0" < compiler/macos/tests/append.apace > "$work/append.o"
link_apace_mac "$work/append"
for key in 0 1 2 3
do
    rc=0
    printf "\\00$key" | "$work/append" > "$work/actual" 2> "$work/error" || rc=$?
    case "$key" in
        0) test "$rc" = 0
           printf A | cmp - "$work/actual" ;;
        1|2) test "$rc" = 68
             test ! -s "$work/actual" ;;
        3) test "$rc" = 69
           test ! -s "$work/actual" ;;
    esac
    test ! -s "$work/error"
done
```

[Scalar calls and literals](tests/scalars.apace) exercises a nine-parameter call with nested calls, a borrowed array and a pair. The success path also checks a computed record index and arithmetic on both sides of the 4,095 immediate limit. The remaining inputs check private contracts, overflow, underflow and which fault occurs first when both an index and an addition fail.

```sh
"$work/mac0" < compiler/macos/tests/scalars.apace > "$work/scalars.o"
link_apace_mac "$work/scalars"
for key in 0 1 2 3 4 5 6 7 8 9 10 11
do
    rc=0
    printf "\\$(printf '%03o' "$key")A" | "$work/scalars" > "$work/actual" 2> "$work/error" || rc=$?
    case "$key" in
        0) test "$rc" = 0
           printf A | cmp - "$work/actual" ;;
        1) test "$rc" = 68 ;;
        2) test "$rc" = 69 ;;
        8) test "$rc" = 71 ;;
        *) test "$rc" = 70 ;;
    esac
    if test "$key" != 0; then test ! -s "$work/actual"; fi
    test ! -s "$work/error"
done
```

[Control flow](tests/flow.apace) tries all 16 combinations of four boolean inputs, compares a stored boolean with a branch result and passes eight arguments to a leaf. The other inputs exercise contracts, skipped and taken faults, a changing loop state, a zero-length array and cases where a disjunction or a narrowing conversion still needs a check.

```sh
"$work/mac0" < compiler/macos/tests/flow.apace > "$work/flow.o"
link_apace_mac "$work/flow"
: > "$work/answers"
for key in 0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 \
           16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31
do
    rc=0
    printf "\\$(printf '%03o' "$key")ABCD" | "$work/flow" > "$work/actual" 2> "$work/error" || rc=$?
    test ! -s "$work/error"
    if test "$key" -lt 16; then
        test "$rc" = 0
        cat "$work/actual" >> "$work/answers"
    else
        test ! -s "$work/actual"
        case "$key" in
            16) test "$rc" = 67 ;;
            17) test "$rc" = 68 ;;
            18) test "$rc" = 69 ;;
            19|21|24|26|30|31) test "$rc" = 70 ;;
            *) test "$rc" = 71 ;;
        esac
    fi
done
printf BABBBBBBBAAABABA | cmp - "$work/answers"
```

The [front-end test](tests/frontend.apace) checks all 88 keyword codes and the remaining [token cases](tests/tokens.txt) with a newline and again at end of input. It covers similar spellings, 128- and 129-byte names, identifiers containing invalid bytes, definition IDs, integer overflow and leading zeroes. Its loop matches an optional record and calls a later definition. It also checks operand roles and arity errors for pair, array and binary operations, the byte literal boundary, all 1,024 entries of a sorted ID table and a missing ID on either side. Sort by ID so the record and functions stay in canonical order.

```sh
LC_ALL=C sort -k2,2 compiler/macos/tests/frontend.apace compiler/macos/frontend.apace > "$work/frontend-tests.apace"
"$work/mac0" < "$work/frontend-tests.apace" > "$work/frontend-tests.o"
link_apace_mac "$work/frontend-tests"
"$work/frontend-tests" < compiler/macos/tests/tokens.txt > "$work/output" 2> "$work/error"
test ! -s "$work/output"
test ! -s "$work/error"
```

[Little-endian reads and writes](tests/words.apace) compares ordinary and staged stores at every valid byte offset in an eight-byte array. The next component of the staged pair must still see the old byte. A different shift must keep its original result. The test also uses colliding names, reuses the loop names after their scope ends, and exercises a reader without a proven bound. Input 5 fails a staged store, 6 fails an unproven read, 7 fails the reader contract and 8 fails an ordinary store.

```sh
"$work/mac0" < compiler/macos/tests/words.apace > "$work/packed.o"
link_apace_mac "$work/packed"
: > "$work/answers"
for key in 0 1 2 3 4 5 6 7 8
do
    rc=0
    printf "\\$(printf '%03o' "$key")" | "$work/packed" > "$work/actual" 2> "$work/error" || rc=$?
    test ! -s "$work/error"
    case "$key" in
        0|1|2|3|4) test "$rc" = 0
                   cat "$work/actual" >> "$work/answers" ;;
        7) test "$rc" = 68 ;;
        *) test "$rc" = 71 ;;
    esac
    if test "$key" -gt 4; then test ! -s "$work/actual"; fi
done
printf '%s' ABCDXXXX XABCDXXX XXABCDXX XXXABCDX XXXXABCD | cmp - "$work/answers"
```

Run the [inspector tests](../../apps/inspect/tests/readme.md) for full-size streams. For broader parity, compile the [B fixtures](../readme.md#rebuild-from-source) with both `cross` and `mac2`, compare each pair of objects and run the linked native versions with the same inputs. Keep the seven compiler diagnostic comparisons unchanged apart from compiler paths.

## Measuring compilation speed

Run the same inputs through each compiler. These measurements used a warm-up, then the median of 21 wall times per compiler, alternating the order of the two builds. They include process startup. Peak resident memory and retired instructions are medians from five separate runs with `/usr/bin/time -l`.

### Name resolution, grammar checks and native word operations

The prior build used the 190,005-byte source. Each row compares the same input on this Mac.

| Input | Prior time | Current time | Prior instructions | Current instructions | Current peak |
|---|---:|---:|---:|---:|---:|
| Reverse | 1.95 ms | 1.94 ms | 12.2 M | 12.1 M | 2.80 MiB |
| Inspector | 2.59 ms | 2.58 ms | 20.9 M | 19.6 M | 3.17 MiB |
| Prior compiler, 190,005 bytes | 14.68 ms | 13.29 ms | 270.7 M | 230.6 M | 9.36 MiB |
| Current compiler, 197,414 bytes | 15.15 ms | 13.73 ms | 280.5 M | 238.8 M | 9.81 MiB |

The new source took 9.4% less time to compile and used 14.9% fewer instructions. The previous compiler peaked at 9.94 MiB on this input. Small-input timings were nearly unchanged. The compiler object grew from 161,244 to 165,916 bytes. Its Mach-O writer now uses four native word stores for the matched byte sequences. To see those stores, run `otool -tvV "$work/mac0.o"` and look for `str w9, [x12, w10, uxtw]`.

### Earlier token scanning, type scheduling and lowering

This comparison used the 192,504-byte build and the 190,005-byte build. Both emitted identical objects for each input below.

| Input | Prior time | Current time | Prior instructions | Current instructions | Current peak |
|---|---:|---:|---:|---:|---:|
| Reverse | 2.15 ms | 2.17 ms | 12.6 M | 12.2 M | 2.75 MiB |
| Inspector | 2.86 ms | 2.67 ms | 24.3 M | 20.8 M | 3.14 MiB |
| Prior compiler, 192,504 bytes | 19.34 ms | 15.86 ms | 353.8 M | 278.1 M | 9.80 MiB |
| Compiler after scheduling changes, 190,005 bytes | 18.96 ms | 15.49 ms | 344.5 M | 270.4 M | 9.55 MiB |

On the 190,005-byte source, compilation took 18.3% less time and retired 21.5% fewer instructions. The prior build used 9.52 MiB of resident memory on this input. These measurements depend on the host and its load.

### Earlier control-flow changes

The following measurements compare the 179,002-byte build with the 192,504-byte build after short-circuit lowering, range analysis and leaf register allocation.

| Input | Earlier time | Current time | Earlier instructions | Current instructions | Current peak |
|---|---:|---:|---:|---:|---:|
| Reverse | 1.95 ms | 1.92 ms | 12.7 M | 12.6 M | 2.77 MiB |
| Inspector | 2.68 ms | 2.71 ms | 25.3 M | 24.3 M | 3.20 MiB |
| Earlier compiler, 179,002 bytes | 18.57 ms | 17.03 ms | 360.3 M | 330.8 M | 9.30 MiB |
| Compiler after control-flow changes, 192,504 bytes | 19.94 ms | 18.22 ms | 385.5 M | 354.1 M | 9.70 MiB |

Compiling the 192,504-byte source took 8.6% less time on this Mac. Its peak resident size was 9.45 MiB with the earlier compiler. The two small inputs took nearly the same time in both builds.

On the 179,002-byte input, the number of consecutive `cset w9`, `str w9`, `cbz w9` or `cbnz w9` sequences fell from 752 to 160. This is a static count. Expressions that must produce an observable boolean still materialize it.

### Repeat the measurements

After rebuilding, run this in zsh from the repository root. For a comparison, set `prior` to a previously verified native compiler before running it. Keep the input paths fixed. The self-build and target checks verify the output separately.

```sh
set -eu
zmodload zsh/datetime
timings=$(mktemp -d "$work/timings.XXXXXXXX")
for source_file in docs/fixtures/reverse.apace apps/inspect/inspect.apace "$work/mac.apace"
do
    compilers=("$work/mac0")
    if [[ -n ${prior:-} && "$prior" != "$work/mac0" ]]; then compilers+=("$prior"); fi
    for tool in "${compilers[@]}"
    do
        "$tool" < "$source_file" > /dev/null
    done
    for n in {1..21}
    do
        for tool in "${compilers[@]}"
        do
            start_time=$EPOCHREALTIME
            "$tool" < "$source_file" > /dev/null
            elapsed=$(( (EPOCHREALTIME - start_time) * 1000 ))
            if [[ "$tool" = "$work/mac0" ]]; then label=current; else label=prior; fi
            print -r -- "$elapsed" >> "$timings/$label"
        done
        compilers=("${(@Oa)compilers}")
    done
    for tool in "${compilers[@]}"
    do
        if [[ "$tool" = "$work/mac0" ]]; then label=current; else label=prior; fi
        printf '%s %s %.2f ms, ' "$source_file" "$label" "$(sort -n "$timings/$label" | sed -n '11p')"
        : > "$timings/$label"
        for n in {1..5}
        do
            /usr/bin/time -l "$tool" < "$source_file" > /dev/null 2> "$timings/run"
            awk '/maximum resident set size/{print $1}' "$timings/run" >> "$timings/rss"
            awk '/instructions retired/{print $1}' "$timings/run" >> "$timings/count"
        done
        sort -n "$timings/rss" | awk 'NR == 3 {printf "%.2f MiB, ", $1/1048576}'
        sort -n "$timings/count" | awk 'NR == 3 {print $1, "instructions"}'
        : > "$timings/rss"
        : > "$timings/count"
    done
done
```

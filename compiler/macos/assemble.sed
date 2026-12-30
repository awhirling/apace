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
 s/(let write_here (or (gt tag 0)/(let write_here (or (or (gt tag 0) (and (eq operator 32) (call place_update owner operator col tag (at kinds (add i (u32 1))))))/
 s/(put (first (first (second slots))) i start)/(put (first (first (second slots))) i (let form (if (eq (at kinds i) 0) (at kinds (add i (u32 1))) 0) (if (eq form 41) high (if (eq form 30) (call initial_count i dest entry callers up roles kinds ends val starts places) start))))/
 s/(pair (at val b) (pair d (u32 0)))) 9)/(pair (at (first (first (second (second slotspass)))) i) (pair d (u32 0)))) 9)/
 s/(call transfer (mul (at places (add (at ends (add (at ends (add fn_target (u32 6))) (u32 2))) (u32 2))) (u32 4)) d words)/(let source (mul (at places (add (at ends (add (at ends (add fn_target (u32 6))) (u32 2))) (u32 2))) (u32 4)) (if (and (le (u32 1024) words) (call live_output i entry up roles kinds ends link)) (pair (pair 52 source) (pair d (pair (at rhs bytes_type) (u32 0)))) (call transfer source d words)))/
 s/(put (second (first (first slots))) update held)/(put (put (second (first (first slots))) update held) i shared)/
 s/(let limit (if (or write_here (gt alias_node (u32 0)))/(let shared (if write_here (u32 0) (if (eq (at roles alias_node) 82) (at progress alias_node) (if (le (u32 1024) item_words) (call borrow_result i parent callers roles kinds link) (u32 0)))) (let limit (if (or (gt shared (u32 0)) (or write_here (gt alias_node (u32 0))))/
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
 # Role 86 identifies an actual call. Function nodes never hold a local name
 # link, so use their 'previous' entries to index the sole call or a duplicate.
 s/(if (and refname (and (eq role 82) (not opens)))/(if (eq role 86) (let callee (at link (add found (u32 1))) (next (pair (pair (first (first names)) (put (second (first names)) callee (if (eq (at previous callee) (u32 0)) parent (u32 4294967295)))) (pair (put (first (second names)) i callee) (pair fun part))))) &/
 s/ (finish (pair (pair 0 (pair (u32 0) 0)) names)/)&/
 s/(let link (first (second (second namespass)))/& (let callers (second (first (second namespass)))/
 s/ (let message (call diagnostic (first namespass))/)&/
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

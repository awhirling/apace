# Only the reviewed planner fixtures. The test entry calls the same ID.
s/(export plan_write)/(export)/
# B has scalar equality. Compare an option by its tag and its payload.
# Widen first, because the specification's sum can reach 510.
s/(eq result (if (le (sum sent count) size) (some (add sent count)) none))/(let total (add (convert u32 sent) (convert u32 count)) (match result (none (gt total (convert u32 size))) ((some n) (and (le total (convert u32 size)) (eq total (convert u32 n))))))/
s/(eq result (if (gt size (sum sent count)) (some (add sent count)) none))/(let total (add (convert u32 sent) (convert u32 count)) (match result (none (le (convert u32 size) total)) ((some n) (and (gt (convert u32 size) total) (eq total (convert u32 n))))))/
s/(eq result (some (add sent count)))/(match result (none false) ((some n) (eq n (add sent count))))/
s/(ge count (sub size sent))/(not (gt (sub size sent) count))/
s/(eq (call test size sent count) none)/(match (call test size sent count) (none true) ((some n) false))/

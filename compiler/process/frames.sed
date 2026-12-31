# Compiler C checks the call graph before emission. Reuse each completed
# function's edge cursor as a link in callee-first order, with the tail in
# caller[0]. Return the list alongside the ordinary cycle diagnostic.
/(label check_cycles) / {
    s/(out (pair u8 (pair u32 u8)))/(out (pair (pair u8 (pair u32 u8)) (array u32 524424)))/
    s/(first result)/(first (first result))/g
    s/(stop (pair 0 (pair (u32 0) 0)))/(stop (pair (pair 0 (pair (u32 0) 0)) next_edge))/
    s/(stop (pair 2 (pair (at loc use_id) 0)))/(stop (pair (pair 2 (pair (at loc use_id) 0)) next_edge))/
    s/(finish (pair 2 (pair used 0)))/(finish (pair (pair 2 (pair used 0)) (second (second (second graph)))))/
    s/(put (first (second graph)) visiting 2) (pair (first (second (second graph))) (second (second (second graph))))/(put (first (second graph)) visiting 2) (pair (put (first (second (second graph))) (u32 0) visiting) (put (put (second (second (second graph))) (at caller (u32 0)) visiting) visiting (u32 0)))/
}
/(label compile) / {
    s/(first graphpass)/(first (first graphpass))/
    s/(call failure graphpass)/(call failure (first graphpass))/
    s/(call emit_program used /(call emit_program (second graphpass) used /
}

# Individual values and projections fit 256 MiB. A frame can use the
# entire 512 MiB call-chain budget. Preserve the ARM64 local-register tag.
/(label frame_words) /s/117440512/67108864/g
/(label \(linux_\)\{0,1\}allocate_slots) / {
    s/(gt end_slot max_words)/(gt end_slot (u32 134217728))/
    s/(gt limit max_words)/(gt limit (u32 134217728))/g
    s/(or (gt limit (u32 134217728)) /(or (or (gt limit (u32 134217728)) (gt (second source_path) max_words)) /
    s/(gt dest max_words)/(gt dest (u32 134217728))/
    # Save the previous function's word count and reset both local cursors.
    s/(put (first (second (first slots))) i high)/(put (first (second (first slots))) fn_now high)/
    s/(pair (first (second (second slots))) (pair (first (second (second (second slots)))) i))/(pair (u32 0) (pair (u32 0) i))/
}

# Include the final frame, then resolve local offsets before lowering.
/(label emit_program) / {
    s/(in (used u32)/(in (order (array u32 524424)) (used u32)/
    s/(use failure @/(use process_layout @a078f304ca4a4c2e3ed817056d990341) &/
    s/(if (eq (first (first slotspass)) 0) (let borrowed /(if (eq (first (first slotspass)) 0) (let layout (call process_layout nodes defined roles ends link order (put (first (second (first (second slotspass)))) (second (second (second (second (second slotspass))))) (first (second (second (second slotspass)))))) (if (eq (first (second layout)) (u32 0)) (let borrowed /
    s/(let places (first (second (first (second slotspass))))/(let places (first layout)/
    s/(let high (first (second (second (second slotspass))))/(let high (second (second layout))/
    s/(call failure (first slotspass))/(call failure (pair 4 (pair (at loc (first (second layout))) 8))))) (call failure (first slotspass))/
}

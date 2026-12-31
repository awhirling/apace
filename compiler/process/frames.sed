# Both targets use the same checked graph and slot representation.
/(label compile) / {
    s/(use diagnostic @/(use process_layout @a078f304ca4a4c2e3ed817056d990341) &/
    # Reuse the finished DFS entries as an ordered list. Keep its tail
    # in caller[0]. The next edge of a closed function is no longer live.
    s/(put (first (second graph)) visiting 2) (pair (first (second (second graph))) (second (second (second graph))))/(put (first (second graph)) visiting 2) (pair (put (first (second (second graph))) (u32 0) visiting) (put (put (second (second (second graph))) (at caller (u32 0)) visiting) visiting (u32 0)))/
    # On entry to a function, save the previous function's word count
    # at its definition node. Start both local cursors at zero.
    s/(put (first (second (first slots))) i high)/(put (first (second (first slots))) fn_now high)/
    s/(pair (first (second (second slots))) (pair (first (second (second (second slots)))) i))/(pair (u32 0) (pair (u32 0) i))/
    # Include the final frame, then resolve every local offset before lowering.
    s/(if (eq (first (first slotspass)) 0) (let borrowed /(let layout (if (eq (first (first slotspass)) 0) (call process_layout nodes defined roles ends link (second (second (second (second graphpass)))) (put (first (second (first (second slotspass)))) (second (second (second (second (second slotspass))))) (first (second (second (second slotspass)))))) (pair (fill u32 524424 (u32 0)) (pair (u32 0) (u32 0)))) (if (and (eq (first (first slotspass)) 0) (eq (first (second layout)) (u32 0))) (let borrowed /
    s/(let places (first (second (first (second slotspass))))/(let places (first layout)/
    s/(let high (first (second (second (second slotspass))))/(let high (second (second layout))/
    s/(call diagnostic (first slotspass))/(call diagnostic (if (eq (first (first slotspass)) 0) (pair 4 (pair (at loc (first (second layout))) 8)) (first slotspass)))/
    s/ (let message (call diagnostic (first stagingpass))/) (let message (call diagnostic (first stagingpass))/
}

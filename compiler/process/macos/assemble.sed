# Keep C's ordinary entry checks and require the exact canonical import.
/(label compile) / {
    s/(use failure @/(use process_entry @e1d6c63db64fe7539a19595c04a15458) &/
    s/(eq (at rhs inside) (u32 4))/(and & (call process_entry source length (at rhs input_type) (at rhs bytes_type)))/
}
# Keep code layout, branch sizing and row validation from the pinned compiler.
/(label emit_macho) / {
    s/(use adapter @da64000000000000000000000000001b)/(use adapter @8ac8d114e38a1308daf0bf5e6402f99e)/
    s/(use object_tail @da64000000000000000000000000001d)/(use object_tail @bde3b8b3b3763c623ef880fb2ac595e9)/
    s/(use literal_word @da640000000000000000000000000023)/& (use process_word @f4d4052f2e40b542f542bb2072dcf641)/
    s/(let word (at (first current) 0)/(let word (call process_word row positions (at (first current) 0))/
}
# Count and select 16 KiB regions, including the one-past-end index.
/(label hot_pages) / { s/28673/32769/g; s/469762048/536870912/; }
/(label page_flags) /s/28673/32769/g
/(label page_map) /s/28673/32769/g
/(label allocate) /s/28673/32769/g

# Shared process frames replace the ordinary size-based frame order.
/(label emit_program) / {
    s/(let placement (call relocate (first (second (first (second slotspass)))) (first (second (second (second slotspass)))) nodes roles defns defined (second (first (first (second slotspass)))) link ends) (let places (first placement)/(let places (first (second (first (second slotspass))))/
    s/) (call failure (first slotspass))/ (call failure (first slotspass))/
}
/(label lower_rows) /s/(le sa max_bytes)/(gt (u32 536870912) sa)/
/(label allocate_slots) / {
    # A sibling can overwrite the previous callee after its return.
    s/(let shared (if write_here (u32 0) (if (eq (at roles alias_node) 82) (at progress alias_node) (if (le (u32 1024) item_words) (call borrow_result i parent callers roles kinds link) (u32 0))))/(let shared (u32 0)/
    # Only run is guaranteed a fresh zeroed frame.
    s/(call initial_count i dest entry callers up roles kinds ends val starts places)/(if (eq fn_now entry) & (at val (add i (u32 3))))/
}

# Reserve the exact first function as the Linux import and a zero-capacity run.
/(label compile) / {
    s/(use failure @/(use process_import @9551cbdd56c0a534d74f3efa895a903d) &/
    s/(eq (at rhs inside) (u32 4))/(and & (and (eq (at rhs input_type) (u32 0)) (and (eq (at rhs bytes_type) (u32 0)) (call process_import source length))))/
}
# Keep C's private code, local branches and exit paths intact.
/(label linux_emit_elf) / {
    s/(use failure @/(use process_image @cab55e4dc21b79cbcb66c2b356a5ee13) (use process_table @0d4649fb8ce581944e1838e503229b1e) &/
    s/(eq (second walk) file_bytes)/(and & (le (call process_table adapter) (u32 16776639)))/
    s/(pair 0 (pair (first walk) file_bytes))/(call process_image (first walk) adapter (mul high (u32 4)) (mul (at places entry) (u32 4)) (at offsets (at targets (add entry (u32 1)))))/
}

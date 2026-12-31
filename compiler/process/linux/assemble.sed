/(label compile) / {
  # Reserve the exact first function as a platform import and a zero-capacity run.
  s/(use diagnostic @/(use process_image @cab55e4dc21b79cbcb66c2b356a5ee13) (use process_import @9551cbdd56c0a534d74f3efa895a903d) (use process_table @0d4649fb8ce581944e1838e503229b1e) &/
  s/(eq (at rhs inside) (u32 4))/(and & (and (eq (at rhs input_type) (u32 0)) (and (eq (at rhs bytes_type) (u32 0)) (call process_import input used))))/
  # Allow 512 MiB of private frames in total. The 256 MiB bound on any
  # one value and the overflow sentinel for a projection stay unchanged.
  s/(gt end_slot (u32 67108864))/(gt end_slot (u32 134217728))/
  s/(gt limit (u32 67108864))/(gt limit (u32 134217728))/g
  s/(gt dest (u32 67108864))/(or (gt dest (u32 134217728)) (gt (second source_path) (u32 67108864)))/
  # Leave the private code, frame layout, local branches and exit paths intact.
  s/(eq (second walk) file_bytes)/(and & (le (call process_table adapter) (u32 16776639)))/
  s/(pair 0 (pair (first walk) file_bytes))/(call process_image (first walk) adapter (mul high (u32 4)) (mul (at places entry) (u32 4)) (at offsets (at targets (add entry (u32 1)))))/
}

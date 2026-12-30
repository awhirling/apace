# Keep the ordinary grammar and entry checks, then require the process ABI.
/(label compile) / {
    s/(use emit_macho @da64000000000000000000000000001f)/& (use process_entry @e1d6c63db64fe7539a19595c04a15458)/
    s/(eq (at rhs inside) (u32 4))/(and & (call process_entry input used (at rhs input_type) (at rhs bytes_type)))/
}
# Keep layout, branch sizing and row validation from the pinned compiler.
/(label emit_macho) / {
    s/(use adapter @da64000000000000000000000000001b)/(use adapter @8ac8d114e38a1308daf0bf5e6402f99e)/
    s/(use object_tail @da64000000000000000000000000001d)/(use object_tail @bde3b8b3b3763c623ef880fb2ac595e9)/
    s/(use literal_word @da640000000000000000000000000023)/& (use process_word @f4d4052f2e40b542f542bb2072dcf641)/
    s/(let word (at (first current) 0)/(let word (call process_word row positions (at (first current) 0))/
}

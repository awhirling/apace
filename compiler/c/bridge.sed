# One capacity-only compiler between Linux B2 and C0. Only change the
# word ceiling and overflow sentinel in these two frozen definitions.
# The byte count in array_words is a limit. The identical number in the
# ELF adapter is an address and must stay unchanged.
/(label array_words) / {
    s/(u32 268435456)/(u32 469762048)/g
    s/(u32 67108864)/(u32 117440512)/g
    s/(u32 67108865)/(u32 117440513)/g
}
/(label compile) / {
    s/(u32 67108864)/(u32 117440512)/g
    s/(u32 67108865)/(u32 117440513)/g
}

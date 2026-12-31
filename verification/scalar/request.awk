# A closure puts the target first, followed by its helpers in dependency
# order. Keep a leaf as one definition. Match the batch encoding exactly.
FNR == 1 { side++ }
{
    rows[side]++
    body[side] = body[side] $0 "\n"
    if (FNR > 1) calls = 1
    if (index($0, "(loop ")) loops = 1
}
END {
    if (side != (both ? 2 : 1)) exit 2
    printf "(%s%s)\n", keywords, (loops ? " call loop range next stop finish" : calls ? " call" : "")
    for (i = 1; i <= side; i++)
        if (rows[i] == 1) printf "%s", body[i]
        else printf "(\n%s)\n", body[i]
}

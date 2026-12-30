# Only the parameter and result types select the batch. The worker must
# still see unsupported bodies, oversized signatures and invalid helpers.
NR == 1 { if ($0 != "(apace 0)") exit 2; next }
$1 == "(type" { next }
{
    start = index($0, " (contract ")
    end = index($0, " (require ")
    if ($1 != "(fn" || !start || end <= start) exit 2
    signature = substr($0, start, end - start)
    scalar = signature ~ /^ \(contract \(in( \([^ ]+ (bool|u8|u32)\))*\) \(out (bool|u8|u32)\)$/
    print $2, substr($4, 1, length($4)-1), "scalar", (scalar ? "compare" : "excluded")
}

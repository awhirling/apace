BEGIN {
    print "(apace 0)"
    for (i = 1; i <= depth; i++) {
        printf "(fn @%032x (label f%d) ", i, i
        if (i == depth) {
            printf "(export run) (contract (in (data (array u8 0)) (used u32)) (out (pair u8 (pair (array u8 0) u32))) (require (eq used (u32 0))) (ensure true)) "
        } else {
            printf "(export) (contract (in) (out u8) (require true) (ensure true)) "
        }
        if (i == 1) print "(body 0))"
        else {
            printf "(body (use inner @%032x) ", i-1
            print (i == depth ? "(pair (call inner) (pair data used))))" : "(call inner)))")
        }
    }
}

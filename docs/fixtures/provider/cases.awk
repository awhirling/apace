# Compare with a flat sequence in dequeue order. All nine byte markers differ.
function rotate(bytes, n) {
    return substr(bytes, 2*n+1) substr(bytes, 1, 2*n)
}
function state(head, size, closed, watch, cells) {
    return sprintf("%02x%02x%02x%02x%s", head, size, closed, watch, cells)
}
function cases(h, n, c, w,    q, order, k, p, out, flat, wake, ready) {
    ready = c || n < 3
    if (w == 2 && ready || w == 3 && !ready) return
    q = state(h, n, c, w, cells)
    order = rotate(cells, h)
    for (k=1; k<=6; k++) {
        if (w) out = "-"
        else if (c) out = q "02"
        else if (n == 3) out = state(h, n, c, 1, cells) "01"
        else {
            p = (n+k > 3 ? 3-n : k)
            flat = substr(order, 1, 2*n) substr(data, 1, 2*p) substr(order, 2*(n+p)+1)
            out = state(h, n+p, c, 0, rotate(flat, 3-h)) sprintf("00%02x000000", p)
        }
        print q "57" substr(data, 1, 2*k), out
    }
    wake = (w == 2 ? 3 : w)
    print q "44", (n ? state((h+1)%3, n-1, c, wake, cells) substr(order, 1, 2) : q)
    print q "43", state(h, n, 1, wake, cells)
    print q "41", (w == 1 ? state(h, n, c, ready ? 3 : 2, cells) : "-")
    print q "4e", (w == 3 ? state(h, n, c, 0, cells) : "-")
}
BEGIN {
    cells = "a1b2c3"
    data = "00ff01800a55"
    for (head=0; head<3; head++)
        for (size=0; size<=3; size++)
            for (closed=0; closed<=1; closed++)
                for (watch=0; watch<=3; watch++)
                    cases(head, size, closed, watch)
}

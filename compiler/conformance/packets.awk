# Emit one batch of seven-byte inputs and their fourteen-byte responses.
# All integers fit exactly in binary64, including the generator products.
function advance() {
    return state = state * 16807 % 2147483647
}
function word(file, n) {
    printf "%c%c%c%c", n % 256, int(n / 256) % 256, int(n / 65536) % 256, int(n / 16777216) > file
}
BEGIN {
    state = batch
    max = 4294967295
    for (i = 0; i <= 32; i++) power[i] = 2 ^ i
    for (a = 0; a < 256; a++) {
        for (b = 0; b < 256; b++) {
            delta = a + 256 * b
            x = 2 * advance()
            tag = advance() % 256
            x += tag % 2
            kind = (a + b + batch) % 16
            if (kind == 0) x = 0
            if (kind == 1) x = max
            if (kind == 2) x = 2147483648
            if (kind == 3) x = 2147483647
            if (kind == 4) x = max - delta
            if (kind == 5) x = max - delta - 1
            if (kind == 6 && delta) x = max - delta + 1

            printf "%c%c", a, b > input
            word(input, x)
            printf "%c", tag > input

            marker = a + b
            if (marker > 255) marker -= 255
            if (b && !(a % b)) marker = int(a / b)
            prefix = tag % 3
            for (j = 0; j < prefix; j++) printf "%c", marker > output
            word(output, x + delta > max ? max : x + delta)
            left = a % 32
            word(output, (x % power[32 - left]) * power[left])
            word(output, int(x / power[b % 32]))
            for (j = prefix; j < 2; j++) printf "%c", marker > output
        }
    }
}

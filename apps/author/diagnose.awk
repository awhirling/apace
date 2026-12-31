# Explain a rejection against the original bytes. Never decide whether a
# program is valid. A nonzero exit keeps the compiler's primary diagnostic.
BEGIN {
    parens = (reason == "Unmatched parenthesis.")
    words = " apace fn label export contract in out require ensure body use bool u8 u32 array pair result true false let if call not and or add sub mul eq le gt first second fill at put loop range next stop finish "
    words = words "option none some match par fold ge between sum product all buffer view region len load store borrow split join unpack same effects quiet requested reply issue resume done forward "
}

function note(line, col, text, message,    start, indent) {
    start = col > 32 ? col - 32 : 1
    indent = substr(text, start, col - start)
    gsub(/[^\t]/, " ", indent)
    printf "%s:%d:%d: %s\n%s\n%s^\n", ENVIRON["APACE_LABEL"], line, col, message, substr(text, start, 88), indent
}

# Only report name positions. In particular, the step and finish are not
# loop bindings, and (some true) in an expression introduces no name.
function name_slot(d,    parent) {
    parent = op[d-1]
    if (n[d] == 1)
        return parent == "in" || (parent == "loop" && n[d-1] <= 3) ||
               (parent == "record" && op[d-2] == "shape") || (parent == "make" && n[d-1] > 2)
    if (n[d] == 2)
        return op[d] ~ /^(label|use|let|call)$/ ||
               (op[d] == "some" && n[d-1] == 1 && op[d-2] == "match" && n[d-2] > 2)
    return n[d] == 3 && op[d] == "field"
}

function literal(word, kind) {
    if (word ~ /^0[0-9]/) return "Remove leading zeros from this number."
    if (word+0 > 255 && kind == "u8") return "A u8 literal cannot exceed 255."
    if (word+0 > 4294967295) return "A u32 literal cannot exceed 4294967295."
    if (word+0 > 255 && kind == "body") return "A bare byte cannot exceed 255. Write (u32 " word ") for a word."
    return ""
}

{
    # Spaces, escapes and parentheses in a byte literal count toward its
    # column but cannot introduce a binding or open a nested list.
    for (i = 1; i <= length($0); ) {
        c = substr($0, i, 1)
        if (c ~ /[[:space:]]/) { ++i; continue }
        if (c == ")") {
            if (!depth) {
                if (parens) {
                    note(NR, i, $0, reason " Unexpected ')'.")
                    reported = 1
                }
                exit
            }
            --depth
            ++i
            continue
        }
        ++n[depth]
        if (c == "(") {
            ++depth
            if (depth <= 2) edit = ""
            op[depth] = ""
            n[depth] = 0
            line[depth] = NR
            column[depth] = i++
            continue
        }
        if (c == "\"") {
            while (++i <= length($0)) {
                c = substr($0, i, 1)
                if (c == "\\") ++i
                else if (c == "\"") { ++i; break }
            }
            continue
        }
        start = i
        while (i <= length($0) && substr($0, i, 1) !~ /[()[:space:]"]/) ++i
        token = substr($0, start, i - start)
        # A rejected binding such as (let u32) in a parameter list cannot
        # turn its type into a second binding, or its children into a loop.
        if (n[depth] == 1 && (parens || !name_slot(depth))) op[depth] = token
        if (parens) {
            # A second edit nested directly inside a completed set points
            # to a missing ')' before the edit, not at the start of change.
            if (depth == 3 && n[depth] == 1 && token ~ /^(set|add)$/ &&
                op[1] == "change" && op[2] == "set" && n[2] == 4) {
                note(NR, start, $0, reason " Close '" edit "' before this edit.")
                reported = 1
                exit
            }
            if (op[1] == "change" && n[depth] == 2) {
                if (depth == 2 && op[2] == "set") edit = "set " token
                if (depth == 3 && op[2] == "add") edit = "add " token
            }
        } else if (index(words, " " token " ") && name_slot(depth)) {
            note(NR, start, $0, "\"" token "\" is reserved. Choose a different name.")
            if (offset + start - 1 == pos) reported = 1
        } else if (offset + start - 1 == pos && token ~ /^[0-9]+$/) {
            hint = literal(token, op[depth])
            if (hint) {
                note(NR, start, $0, hint)
                reported = 1
            }
        }
    }
    if (parens && NF) { last = NR; text = $0 }
    offset += length($0) + 1
}

END {
    if (parens && depth && !reported && op[depth]) {
        message = reason (depth == 1 ? " Missing ')'." : " Missing " depth " closing parentheses.")
        message = message " '" op[depth] "' opened at " line[depth] ":" column[depth] "."
        if (edit) message = message " Last edit was '" edit "'."
        note(last, length(text) + 1, text, message)
        reported = 1
    }
    exit !reported
}

# 113 little-endian words: status, failure, signature, witness, nine counts.
# Each count is eleven base-100,000,000 limbs. Never round-trip it through a float.
{
    if (blocked) {
        # Keep the original proof and snapshot, attaching each caller by ID.
        if (NF != 116 || split($2, parts, /[.]/) != 2 ||
            (parts[1] != "base" && parts[1] != "draft") ||
            ($4 == 0 && $5 == 0)) { broken = 1; exit 2 }
        caller = $1
        helper_side = parts[1]
        target = parts[2]
        label = $3
        base = helper_side == "base" ? left_snapshot : right_snapshot
        n = bad = 0
    }
    for (i = (blocked ? 4 : 1); i <= NF; i++) {
        if ($i !~ /^[0-9]+$/) bad = 1
        word[n++] = $i
        if (keys && n == 113) {
            if ((getline key < keys) != 1 || split(key, fields) != 2) {
                broken = 1
                exit 2
            }
            target = fields[1]
            label = fields[2]
            if (!proofs) print target
            render()
            if (!json) print ""
            n = bad = 0
        }
    }
    if (blocked) {
        print caller
        render()
        if (!json) print ""
    }
}
function count(k,    i, part, s) {
    for (i = 10; i >= 0; i--) {
        part = word[14 + 11*k + i]
        if (part >= 100000000) bad = 1
        s = s sprintf("%08d", part)
    }
    sub(/^0+/, "", s)
    return length(s) ? s : "0"
}
function commas(s,    suffix) {
    while (length(s) > 3) {
        suffix = "," substr(s, length(s)-2) suffix
        s = substr(s, 1, length(s)-3)
    }
    return s suffix
}
function scalar(type, v) {
    return type == 1 ? (v ? "true" : "false") : sprintf("%.0f", v)
}
function witness(    s) {
    s = "\"input\":[" input "]"
    if (failure == 3 || failure == 8 || failure >= 14)
        s = s ",\"result\":" possible
    if (failure == 5 || failure == 10)
        s = s ",\"returned\":" (failure == 5 ? before : after)
    if (failure >= 11) {
        if (failure != 12) s = s ",\"before\":" before
        if (failure != 11) s = s ",\"after\":" after
    }
    return s
}
function machine() {
    if (helper_side) printf "{\"target\":\"%s\",\"label\":\"%s\",\"snapshot\":\"%s\",\"checker\":\"%s\"", target, label, base, checker
    else printf "{\"version\":1,\"target\":\"%s\",\"label\":\"%s\",\"base\":\"%s\",\"checker\":\"%s\"", target, label, base, checker
    if (both) printf ",\"draft\":\"%s\"", draft
    printf ",\"guarantee\":\"%s\"", guarantee
    if (both) printf ",\"guarantee_after\":\"%s\"", wording("draft")
    if (error) {
        printf ",\"status\":\"unknown\",\"reason\":\"%s\"}", unavailable[error]
        return
    }
    printf ",\"status\":\"%s\",\"checked\":%s", failure ? "refuted" : "established", totals[0]
    if (valid) {
        printf ",\"admitted\":%s", totals[1]
        if (both) {
            printf ",\"admitted_after\":%s,\"lost\":%s,\"gained\":%s", totals[2], totals[3], totals[4]
            printf ",\"returned\":%s,\"added_pairs\":%s,\"removed_pairs\":%s", totals[5], totals[6], totals[7]
        }
    }
    if (failure) {
        printf ",\"reason\":\"%s\"", reasons[failure]
        if (!valid && !helper_side) printf ",\"side\":\"%s\"", side
        if (!empty) {
            printf ",\"%s\":%s", pair_case ? "failing_pairs" : "failing_inputs", totals[8]
            printf ",\"example\":{%s}", witness()
        }
    }
    printf "}"
}
function human(    example, reason, k) {
    if (error) {
        print "No verdict. " messages[error]
        return
    }
    printf "%s · %s %s checked\n", label, commas(totals[0]), (totals[0] == "1" ? "input" : "inputs")
    if (!failure) {
        if (both) print "Admission, allowed results and answers are unchanged."
        else {
            printf "No faults for %s admitted %s. ", commas(totals[1]), (totals[1] == "1" ? "input" : "inputs")
            print (guarantee == "literal_true" ? "The guarantee permits every result." : "The stated guarantee holds.")
        }
        return
    }
    example = "(" input ")"
    if (!valid) {
        reason = reasons[failure]
        if (both) printf "%s  ", (side == "draft" ? "Draft" : "Base")
        if (empty) print "No input satisfies the requirement."
        if (reason == "require_fault") print "The requirement fails to evaluate at " example "."
        if (reason == "post_fault") print "The guarantee fails to evaluate at " example " for result " possible "."
        if (reason == "body_fault") print "The body fails to evaluate at " example "."
        if (reason == "ensure") print "The guarantee rejects the returned value " (side == "base" ? before : after) " at " example "."
        return
    }
    for (k = 3; k <= 7; k++) if (totals[k] != "0")
        printf "%s  %s\n", descriptions[k], commas(totals[k])
    if (failure == 11) print "Example  " example "  " before " -> outside"
    if (failure == 12) print "Example  " example "  outside -> " after
    if (failure == 13) print "Example  " example "  " before " -> " after
    if (failure >= 14) print "Example  " example "  " possible (failure == 14 ? " newly permitted" : " no longer permitted")
}
# Record the spelling of the guarantee. An arbitrary expression might
# also be a tautology. We make no claim about its strength.
function read_contracts(which,    file,line,fields,rc) {
    if (loaded[which]) return
    file = (directory ? directory "/" : "") which ".canon"
    while ((rc = getline line < file) > 0)
        if (index(line, " (ensure true)) (body ")) {
            split(line, fields, " ")
            literal[which,fields[2]] = 1
        }
    close(file)
    if (rc < 0) { broken = 1; exit 2 }
    loaded[which] = 1
}
function wording(which) {
    read_contracts(which)
    return literal[which,target] ? "literal_true" : "expression"
}
BEGIN {
    split("signature interface expression work_limit token_limit checker_error", unavailable)
    messages[1] = "Select a scalar function with at most eight arguments."
    messages[2] = "The draft has a different signature."
    messages[3] = "An expression is unsupported or exceeds the checker’s capacity."
    messages[4] = "The checker reached its work limit."
    messages[5] = "The selected source exceeds the checker’s input limit."
    messages[6] = "The checker returned an invalid response."
    split("require_fault empty_domain post_fault body_fault ensure require_fault empty_domain post_fault body_fault ensure lost gained returned added removed", reasons)
    descriptions[3] = "Inputs lost"
    descriptions[4] = "Inputs gained"
    descriptions[5] = "Answers changed"
    descriptions[6] = "Newly allowed input and result pairs"
    descriptions[7] = "No longer allowed input and result pairs"
    both = length(draft) != 0
}
function render(    i, kind, sig) {
    input = ""
    error = word[0] + 0
    failure = word[1] + 0
    sig = word[2] + 0
    valid = !failure || failure >= 11
    side = failure <= 5 ? "base" : "draft"
    empty = failure == 2 || failure == 7
    pair_case = failure == 3 || failure == 8 || failure >= 14
    for (i = 0; i < 9; i++) totals[i] = count(i)
    for (i = 0; i < 8; i++) {
        kind = sig % 4
        if (kind) input = input (i ? ", " : "") scalar(kind, word[3+i])
        sig = int(sig/4)
    }
    possible = scalar(sig, word[11])
    before = scalar(sig, word[12])
    after = scalar(sig, word[13])
    if (n != 113 || bad || error > 5 || failure > (both ? 15 : 5) || (!error && (!sig || sig > 3 || totals[0] == "0"))) error = 6
    if (error == 6 && (blocked || keys)) { broken = 1; exit 2 }
    if (proofs) {
        if (!error && !failure) print target, "established"
        else {
            printf "%s blocked", target
            for (i = 0; i < n; i++) printf " %s", word[i]
            print ""
        }
        return
    }
    if (helper_side && !error && !failure) exit 0
    # The batch adapter removes this private line before publishing a report.
    guarantee = wording(helper_side ? helper_side : "base")
    if (annotate) print (error || helper_side ? "unknown" : (failure ? "refuted" : "established")), guarantee
    if (json) {
        if (helper_side)
            printf "{\"version\":1,\"target\":\"%s\",\"status\":\"unknown\",\"reason\":\"helper\",\"side\":\"%s\",\"helper\":", caller, helper_side
        machine()
        print (helper_side ? "}" : "")
    } else {
        if (helper_side) printf "No verdict on %s. Check the %s helper %s (%s).\n", caller, helper_side, label, target
        human()
    }
    return (error || failure) ? 1 : 0
}
END {
    if (broken) exit 2
    if (blocked) exit (broken ? 2 : 0)
    if (!keys) exit render()
    if (broken || n || (getline key < keys) != 0) exit 2
}

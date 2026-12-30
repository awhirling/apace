# Present the native checker's rows. Only names are read from source, at
# offsets supplied by the checker. Names in the planner grammar are ASCII.
BEGIN {
    split("gained lost added removed returned", keys)
    split(decision, verdict)
}
NR == FNR { source = source $0 "\n"; next }
function token(pos,    name) {
    name = substr(source, pos + 1)
    sub(/[^@_0-9a-z].*$/, "", name)
    if (name == "") bad = 1
    return name
}
function number(n,    s, tail) {
    s = sprintf("%.0f", n)
    while (length(s) > 3) {
        tail = "," substr(s, length(s) - 2) tail
        s = substr(s, 1, length(s) - 3)
    }
    return s tail
}
function option(n) { return n == 257 ? "outside" : n == 256 ? "none" : "some(" n ")" }
function quoted(s) { return s == "" ? "null" : "\"" s "\"" }
function coord(n) { return int(n/65536) ", " int(n/256)%256 ", " n%256 }
function bit(n, i) { return int(n/i)%2 }
function formula(bits) {
    if (bit(bits,1)) return "none"
    if (bit(bits,2)) return "some(" x ")"
    if (bit(bits,4)) return "some(" y ")"
    if (bit(bits,8)) return "some(" z ")"
    if (bit(bits,16)) return "some(" y " + " z ")"
    return ""
}
# The checker certifies unions of four disjoint regions, including the
# complement. Zero means that no single formula was established.
function condition(mask,    sum, parts, s, k) {
    sum = y " + " z
    if (!mask) return ""
    if (mask == 15) return "all inputs"
    if (mask == 3) return sum " <= " x
    if (mask == 7) return y " <= " x
    if (mask == 12) return sum " > " x
    if (mask == 14) return sum " >= " x
    parts[1] = sum " < " x
    parts[2] = sum " = " x
    parts[4] = y " <= " x " and " sum " > " x
    parts[8] = y " > " x
    for (k=1; k<=8; k*=2) if (bit(mask,k)) s = s (s ? " or " : "") parts[k]
    return s
}
function finding(k,    status, n, permission) {
    n = count[k]
    permission = k == "added" || k == "removed"
    status = complete ? "complete" : n ? "partial" : "unknown"
    printf "\"%s\":{\"coverage\":\"%s\",\"%s\":%d", k, status, complete ? "inputs" : "witnessed_inputs", n
    if (permission) printf ",\"%s\":%.0f", complete ? "pairs" : "witnessed_pairs", n * factor[k]
    if (n) {
        printf ",\"when\":%s", quoted(region[k])
        printf ",\"before_formula\":%s,\"after_formula\":%s", quoted(lhs[k]), quoted(rhs[k])
        printf ",\"example\":{\"input\":[%s],\"before\":%s,\"after\":%s", coord(idx[k]), quoted(old[k]), quoted(now[k])
        if (permission) printf ",\"result\":%s", quoted(choice[k])
        printf "}"
    }
    printf "}"
}
function machine(    i, k, id) {
    printf "{\"version\":1,\"report\":\"%s\",\"base\":\"%s\",\"draft\":\"%s\",\"checker\":\"%s\"", report, base, draft, checker
    printf ",\"policy\":\"exact\",\"coverage\":\"%s\"", coverage
    if (task != "_") printf ",\"task\":\"%s\",\"decision\":%s", task, quoted(decision)
    if (error) {
        printf ",\"diagnostic\":%s", quoted(error)
        if (interface) printf ",\"before\":%s,\"after\":%s", quoted(previous), quoted(replacement)
        print "}"
        return
    }
    printf ",\"target\":\"%s\",\"export\":\"%s\",\"arguments\":[\"%s\",\"%s\",\"%s\"]", target, public_name, x, y, z
    printf ",\"checked\":%d,\"remaining\":%d", checked, 16777216-checked
    if (complete) printf ",\"admitted_before\":%d,\"admitted_after\":%d,\"common\":%d,\"changed\":%d", original, candidate, common, changed
    else printf ",\"diagnostic\":\"check_limit\",\"witnessed_changes\":%d", changed
    printf ",\"allowed_before\":\"%s\",\"allowed_after\":\"%s\"", old_open ? "any" : "singleton", new_open ? "any" : "singleton"
    printf ",\"affected_callers\":["
    for (i=1; i<=ncallers; i++) {
        id = order[i]
        printf "%s{\"id\":\"%s\",\"before\":%s,\"after\":%s}", (i==1 ? "" : ","), id, quoted(caller[0,id]), quoted(caller[1,id])
    }
    printf "],\"findings\":{"
    for (i=1; i<=5; i++) {
        if (i>1) printf ","
        finding(keys[i])
    }
    print "}}"
}
function scope(k) { return region[k] ? " (" region[k] ")" : "" }
function witness(k) { return "(" coord(idx[k]) ")  " old[k] " -> " now[k] }
function describe(k,    n, qty, form, side, rule) {
    n = count[k]
    if (!n) return
    qty = (complete ? "" : "at least ") number(n) (n == 1 ? " input" : " inputs")
    if (k == "gained" || k == "lost") {
        side = k == "gained" ? "Now accepts" : "No longer accepts"
        form = k == "gained" ? rhs[k] : lhs[k]
        rule = (k == "gained" ? new_open : old_open) ? "any result allowed" : "only " (form ? form : "the returned result") " allowed"
        printf "%s %s%s, %s.\n", side, qty, scope(k), rule
    } else if (k == "returned") {
        side = !old_open && !new_open ? "Required and returned results" : "Returned results"
        printf "%s changed for %s%s.\n", side, qty, scope(k)
        if (lhs[k] && rhs[k]) print "  " lhs[k] " -> " rhs[k]
    } else {
        printf "The contract allows %d %s results for %s%s.\n", factor[k], (k == "added" ? "more" : "fewer"), qty, scope(k)
        printf "  (%s)  %s %s permitted\n", coord(idx[k]), choice[k], (k == "added" ? "newly" : "no longer")
        return
    }
    print "  Example  " witness(k)
}
function explain(message,    fields, reason, input) {
    split(message, fields)
    reason = fields[2]
    input = "(" fields[3] ", " fields[4] ", " fields[5] ")"
    if (reason == "expected") return "For " input ", expected " option(fields[7]) " but got " option(fields[8]) "."
    if (reason == "result") return "The answer changed outside the task at " input "."
    if (reason == "domain") return "The draft accepts the wrong set of inputs, including a mismatch at " input "."
    if (reason == "call_require") return "A call violated its precondition at " input "."
    if (reason == "ensure") return "A guarantee failed at " input "."
    if (reason == "baseline") return "The original failed at " input "."
    if (reason == "overflow" || reason == "underflow") return "Arithmetic " reason " at " input "."
    if (reason == "postcondition") return "The checker cannot compare this guarantee."
    if (reason == "check_limit") return "The checker reached its work limit."
    if (reason == "token_limit" || reason == "input_limit") return "The programs exceed the checker's input limit."
    if (reason == "empty_domain") return "A function accepts no inputs."
    return message
}
function human(    i, id, names, same) {
    if (interface) {
        print "The public interface changed. Compare matching exports."
        print "  " previous " -> " replacement
    } else if (error) {
        print "No verified comparison. " explain(error)
    } else {
        printf "%s(%s, %s, %s) · exact\n", public_name, x, y, z
        if (complete) {
            printf "%s inputs checked. %s changed.\n", number(checked), number(changed)
            same = original + candidate - common - changed
            if (!changed) print "Admission, allowed results and answers are unchanged."
            else {
                if (!count["gained"] && !count["lost"]) print "Both versions accept the same inputs."
                if (!count["added"] && !count["removed"] && count["returned"]) print "Allowed results are unchanged on shared inputs."
                if (!count["returned"] && (count["added"] || count["removed"])) print "Returned results are unchanged on shared inputs."
            }
        } else {
            printf "Incomplete comparison. Checked %s inputs. %s remain unchecked.\n", number(checked), number(16777216-checked)
            print "The checker reached its work limit. Only confirmed differences are shown."
        }
        describe("gained")
        describe("lost")
        # With two singleton guarantees, added, removed and returned are
        # the same inputs. Show the replacement once.
        if (old_open || new_open) {
            describe("added")
            describe("removed")
        }
        describe("returned")
        if (complete && changed && same) print number(same) " admitted inputs are unchanged."
        for (i=1; i<=ncallers; i++) {
            id = order[i]
            names = names (i>1 ? ", " : "") (caller[1,id] ? caller[1,id] : caller[0,id])
        }
        if (names) print "Affected callers  " names
    }
    if (task != "_") {
        if (verdict[1] == "established") print (verdict[2] == "repair" ? "All requested changes verified." : "Exact preservation verified.")
        else print "Task check failed. " explain(decision)
    }
}
FNR == 1 && $1 ~ /^(invalid|refuted|unknown)$/ && $0 ~ /^[a-z_0-9 ]+$/ { error=$0; next }
FNR == 1 && $1 == "interface" && NF == 5 {
    interface = 1
    error = "interface"
    previous = token($3) " " token($2)
    replacement = token($5) " " token($4)
    next
}
{
    if (error || done) bad = 1
    for (j=2; j<=NF; j++) if ($j !~ /^[0-9]+$/) bad = 1
}
FNR == 1 && $1 == "diff" && NF == 8 {
    header=1
    checked=$2; original=$3; candidate=$4; common=$5; changed=$6
    old_open=($7==2); new_open=($8==2)
    complete=(checked==16777216)
    next
}
FNR == 2 && $1 == "export" && NF == 6 {
    target=token($2); public_name=token($3)
    x=token($4); y=token($5); z=token($6)
    next
}
FNR >= 3 && FNR <= 7 && $1 == keys[FNR-2] && NF == 10 {
    k=$1
    count[k]=$2; region[k]=condition($3); idx[k]=$4
    old[k]=option($5); now[k]=option($6)
    lhs[k]=formula($7); rhs[k]=formula($8)
    choice[k]=option($9); factor[k]=$10
    next
}
FNR >= 8 && $1 == "caller" && NF == 4 {
    id=token($3)
    if (!(id in seen)) { seen[id]=1; order[++ncallers]=id }
    caller[$2,id]=token($4)
    next
}
FNR >= 8 && $1 == "end" && NF == 1 { done=1; next }
{ bad=1 }
END {
    if (bad || (!error && (!header || !done))) {
        print "Incomplete diff response." > "/dev/stderr"
        exit 1
    }
    coverage = complete ? "complete" : changed ? "partial" : "unknown"
    if (json) machine()
    else human()
    if (!complete || (task != "_" && verdict[1] != "established")) exit 1
}

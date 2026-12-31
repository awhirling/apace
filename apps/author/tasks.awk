# Decode one task header or one complete verdict. The input task is the
# reader's canonical first line. Attachments are never part of a rule.
function option(n) { return n == 256 ? "none" : "some(" n ")" }
function explain() {
    if ($1 == "refuted" && $2 == "call_require" && NF == 8 && op == "rebase")
        printf "A call violates its precondition for input (%s, %s, %s). %s inputs fail.\n", $3, $4, $5, $8
    else if ($1 == "refuted" && $2 == "expected" && NF == 8)
        printf "For input (%s, %s, %s), expected %s but got %s.\n", $3, $4, $5, option($7), option($8)
    else if ($2 == "empty_case") print "A repair case selects no inputs."
    else if ($2 == "no_change") print "A repair case already holds for every selected input."
    else if ($2 == "overlap") printf "Two cases select input (%s, %s, %s).\n", $3, $4, $5
    else if ($2 == "case_domain")
        printf "Check input (%s, %s, %s). Use replace for existing inputs and extend for new ones.\n", $3, $4, $5
    else if ($2 == "case_fault") printf "The task expression failed on input (%s, %s, %s).\n", $3, $4, $5
    else print
}
action == "extract" {
    if (NR == 1) {
        if (!sub(/^.* \(preserve exports exact\)/, "")) exit 1
        if ($0 == ")") next
        if ($0 !~ /^ \((replace|extend) /) exit 1
        print "(intent" $0
    }
    next
}
action == "profile" {
    if ($1 == "(fn" && !/ \(out \(option u8\)\) \(require /) stream = 1
    next
}
END {
    if (!NR) exit 1
    if (action == "extract") exit
    if (action == "profile") {
        print (stream ? "stream" : "planner")
        exit
    }
    if (NR != 1) exit 1
    if (action == "stream") {
        if ($0 !~ /^\{.*\}$/) exit 1
        state = !rc ? "established" : (/"refuted":[1-9]/ ? "refuted" : "unknown")
        printf "{\"task\":\"%s\",\"scope\":\"authorized\",\"decision\":\"%s\",%s\n", version, state, substr($0,2)
        exit
    }
    if (action == "single" || action == "baseline") {
        if (action == "single" && /^established [1-9][0-9]* [0-9]+$/) exit
        if (action == "baseline" && /^established exact [1-9][0-9]* [0-9]+$/) exit
        print
        if (action == "baseline" && /^refuted /) print "Conflict. The starting behavior changed."
        exit 1
    }
    if ($1 == "established" && $2 == action && NF == (action == "exact" ? 4 : 5)) {
        for (i = 3; i <= NF; i++) if ($i !~ /^[0-9]+$/) exit 1
        if (op == "verify" || op == "rebase") print
        exit
    }
    if (op == "diff" && /^(refuted|unknown|invalid) [a-z_]+( [0-9]+)+$/) exit
    explain()
    exit 1
}

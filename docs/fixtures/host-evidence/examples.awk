# Focused paths through the same graph. Review the committed cursor, quota,
# adapter phase, drained count, queue size and watch after each group.
function check(commands,summary,    i,n,seq,a,actual) {
    n=split(commands,seq," ")
    for (i=1; i<=n; i++) {
        insist(seq[i] in known,"command")
        state=transition(state,seq[i])
        insist(enabled && (!length(request) || host_step(request)==wanted),"host result")
        invariant()
    }
    split(q,a," ")
    actual=ledger() " | " phase[pc+1] " | " drained " " a[2] " " a[4]
    insist(actual==summary,actual)
}
END {
    state=initial
    turn="start publish report return claim commit"
    empty="drain drain drain"
    check("start publish pause move timeout return","1 1 0 0 0 6 0 0 0 | pending | 0 3 0")
    check("report duplicate move","1 1 0 0 0 0 3 1 3 | recorded | 0 3 0")
    check("claim commit unfit reopen","1 0 0 0 3 0 3 0 0 | open | 0 3 0")
    check("start publish drain report claim","1 0 0 0 3 0 3 2 0 | inline_wait | 1 2 3")
    check("return claim commit pause move","2 0 0 0 3 0 3 0 0 | parked | 1 2 3")
    check("stale_wake start wake other_start","2 0 0 0 3 0 3 0 0 | open | 1 2 0")
    check(turn " " empty,"2 0 0 0 4 0 4 0 0 | open | 4 0 0")
    check("start publish drain drain","2 0 0 0 4 2 4 0 0 | entering | 6 0 0")
    check("return report claim commit","2 0 0 1 0 0 6 0 0 | open | 6 0 0")
    check(turn " " empty " " turn " " empty,"2 0 0 2 0 0 12 0 0 | open | 12 0 0")

    state=initial
    check("start revoke publish return report claim commit","1 0 1 0 3 0 3 0 0 | open | 0 3 0")
    check("start return claim commit","1 0 1 0 3 0 3 0 0 | failed | 0 3 0")
    state=initial
    check(turn " start publish report close wake","1 0 0 0 3 0 3 2 0 | inline | 0 3 0")
    check("return claim commit " turn " " empty,"1 0 0 0 3 0 3 0 0 | failed | 3 0 0")
}

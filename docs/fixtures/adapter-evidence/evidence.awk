# One APV 3 attempt per file. Never let a partial attempt choose the domain.
BEGIN {
    header="(apv 3 (source " digest ") (entry " entry ") (model callback_write 0))"
    simple["deny"]=1; simple["return"]=2; simple["claim"]=6
    simple["commit"]=7; simple["fail"]=8; simple["move"]=9
    simple["timeout"]=10; simple["revoke"]=11
    byte="(0|[1-9][0-9]?|1[0-9][0-9]|2[0-4][0-9]|25[0-5])"
    bits=" [01] [01] [01]"
    event="\\((submit [0-5]( " byte ")+|report" bits " [01]( " byte ")*|wake" bits \
          "|deny|return|claim|commit|fail|move|timeout|revoke)\\)"
    trace="^\\(evidence 0 \\(counterexample \\(trace 0 \\(events( " event \
          ")+\\) \\(observed( " byte ")+\\)\\)\\)\\)$"
}

# The state map is an induction hypothesis. Join proofs only within one map.
function simulation(line,    part,enc,list,n,i,seen,k,id) {
    if (line !~ /^\(evidence 0 \(by \(simulation 0 \(states( ([0-9]|1[01]))+\) \(check( [a-z_]+)+\)\)\)\)$/) return
    sub(/^.*\(states /,"",line)
    sub(/\)\)\)\)$/,"",line)
    split(line,part,/\) \(check /)
    if (split(part[1],enc," ")!=12 || enc[1]!=0) return
    for (i=1; i<=12; i++) if (seen[enc[i]]++) return
    n=split(part[2],list," ")
    for (i=1; i<=n; i++) {
        if (!(list[i] in rank) || rank[list[i]]<=k) return
        k=rank[list[i]]
    }
    id=mapping[part[1]]
    if (!id) {
        id=mapping[part[1]]=++maps
        for (i=1; i<=12; i++) codeOf[id,phase[i]]=enc[i]
    }
    for (i=1; i<=n; i++) attempt[id,list[i]]=1
}

# Witnesses compare external actions. A wrong proposed state number can never
# refute the source. The driver constructs decoder inputs from the notice.
function compare_step(cmd) {
    reference(logical,cmd)
    if (!implementation(physical,cmd)) return -1
    physical=nextCode
    logical=successor
    return observed==expected ? 0 : 1
}
function witness(line,    part,events,count,a,i,j,m,n,data,cmd,held,diff) {
    sub(/^.*\(events \(/,"",line)
    sub(/\)\)\)\)$/,"",line)
    split(line,part,/\)\) \(observed /)
    if (split(part[2],a," ")!=9) return
    count=split(part[1],events,/\) \(/)
    if (count>16) return
    logical="open"; physical=0
    for (i=1; i<=count; i++) {
        m=split(events[i],a," ")
        if (a[1]=="submit") {
            if (m!=8) return
            cmd="0 " a[2] " 0 0 0 0 0 " substr(events[i],10)
        } else if (a[1]=="report") {
            n=m-5
            if (n>6) return
            data=""
            for (j=6; j<=m; j++) data=data (j==6 ? "" : " ") a[j]
            cmd="3 0 " a[2] " " a[3] " " a[4] " " a[5] " " n " " zeros
        } else if (a[1]=="wake") cmd="5 0 " a[2] " " a[3] " " a[4] " 0 0 " zeros
        else cmd=simple[a[1]] " 0 " zeros " 0 0 0 0 0"
        diff=compare_step(cmd)
        if (!diff && expected ~ /^2 /)
            diff=compare_step("4 " held " 0 0 0 0 " n " " lanes(data))
        if (diff) {
            if (diff==1 && i==count && observed==part[2] && !counter)
                counter="refuted " i " " a[1]
            return
        }
        if (expected ~ /^1 /) held=6-a[2]
        if (expected ~ /^3 /) held=0
    }
}
function finish_file() {
    if (lines!=2 || first!=header) return
    if (second ~ trace) witness(second)
    else simulation(second)
}
FNR==1 { finish_file(); first=$0 }
FNR==2 { second=$0 }
{ lines=FNR }
END {
    finish_file()
    derive()
    if (total!=1800) exit 2
    best=0
    for (i=1; i<=maps; i++) {
        covered=0
        for (j=1; j<=12; j++) {
            p=phase[j]
            if (attempt[i,p] && !failed[i,p]) covered+=rows[p]
        }
        if (covered>best) best=covered
    }
    if (best==total && counter) print "conflict"
    else if (counter) print counter
    else print (best==total ? "established" : "unknown"),best "/" total
}

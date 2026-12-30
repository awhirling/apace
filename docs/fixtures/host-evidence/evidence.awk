# The domain is the checker's private output from closure.awk, never a file
# provided by an evidence producer. Counts describe work, they cannot set it.
BEGIN {
    byte="(0|[1-9][0-9]?|1[0-9][0-9]|2[0-4][0-9]|25[0-5])"
    trace="^\\(evidence 0 \\(counterexample \\(trace 0 \\(events( [a-z_]+)+\\) " \
          "\\(observed( " byte ")+\\)\\)\\)\\)$"
    if ((getline line < domain)!=1 || split(line,info," ")!=4) exit 2
    for (j=1; j<=groups; j++) {
        if ((getline line < domain)!=1 || split(line,parts," ")!=2 || parts[1]!=group[j]) exit 2
        required[j]=parts[2]+0
    }
}
function check_attempt(line,    a,k,i,n,last) {
    if (line !~ /^\(evidence 0 \(by \(closure 0 \(states [1-9][0-9]*\) \(cases( \([a-z]+ [1-9][0-9]*\))+\)\)\)\)$/) return
    gsub(/[()]/,"",line)
    n=split(line,a," ")
    if (a[7]!=info[1] || length(a[7])>5) return
    for (i=9; i<=n; i+=2) {
        k=dispatch[a[i]]
        if (group[k]!=a[i] || k<=last || length(a[i+1])>5) return
        last=k
    }
    for (i=9; i<=n; i+=2) {
        k=dispatch[a[i]]
        if (a[i+1]==required[k]) selected[k]=1
    }
}
function witness(line,    x,seq,a,n,i,state,actual,k) {
    sub(/^.*\(events /,"",line)
    sub(/\)\)\)\)$/,"",line)
    split(line,x,/\) \(observed /)
    n=split(x[1],seq," ")
    if (n>64 || split(x[2],a," ")!=10) return
    state=initial
    for (i=1; i<=n; i++) {
        if (!(seq[i] in known)) return
        state=transition(state,seq[i])
        if (!enabled) return
        if (!length(request)) continue
        actual=host_step(request)
        if (actual==wanted) continue
        if (i==n && actual==x[2]) {
            k=dispatch[seq[i]]
            refuted[k]=1
            if (!counter) counter="refuted " i " " seq[i]
        }
        return
    }
}
function finish_file() {
    if (lines!=2 || first!=header) return
    if (second ~ trace) witness(second)
    else check_attempt(second)
}
function check_domain(    i,j,k,line,a,frame,want,count,covered,conflict,missing) {
    while ((getline line < domain)==1) {
        if (split(line,a," ")!=24) exit 2
        k=a[11]+1
        count[k]++
        if (!selected[k] || failed[k]) continue
        frame=a[1]; want=a[15]
        for (i=2; i<=14; i++) frame=frame " " a[i]
        for (i=16; i<=24; i++) want=want " " a[i]
        if (host_step(frame)!=want) failed[k]=1
    }
    for (j=1; j<=groups; j++) {
        if (count[j]!=required[j]) exit 2
        if (selected[j] && !failed[j]) {
            covered+=count[j]
            if (refuted[j]) conflict=1
        } else if (!missing) missing=group[j]
    }
    if (conflict) print "conflict"
    else if (counter) print counter
    else if (missing) print "unknown",covered+0 "/" info[4],missing
    else print "established",covered "/" info[4]
}
FNR==1 { finish_file(); first=$0 }
FNR==2 { second=$0 }
{ lines=FNR }
END {
    finish_file()
    check_domain()
}

# One APV 2 file is a unit of syntax. Publish attempts only after its final line.
BEGIN {
    header="(apv 2 (source " digest ") (entry " entry ") (model queue_write 0))"
    countKeys=split("advance 1|advance 2|advance 3|blocked|closed|drain byte|drain empty|close|arm|consume|refuse|framing",keys,/\|/)
    for (i=1; i<=countKeys; i++) rank[keys[i]]=i
    command["write"]=87; command["drain"]=68; command["close"]=67
    command["arm"]=65; command["consume"]=78
    byte="(0|[1-9][0-9]?|1[0-9][0-9]|2[0-4][0-9]|25[0-5])"
    origin="^\\(origins 0 \\(queue (prior|tail)( b[0-5])*\\) " \
           "\\(watch (stay|due|notify|check|clear)\\) \\(reply( (first|" byte "))*\\)\\)$"
    event="\\((write( " byte ")+|drain|close|arm|consume)\\)"
    trace="^\\(trace 0 \\(events( " event ")+\\) \\(returned( " byte ")+\\)\\)$"
}
function parse(line,    k,p,r,t,a,b,i,m,parts) {
    k=line
    if (!sub(/^\(evidence 0 \(for \(/,"",k)) return 0
    sub(/\).*/,"",k)
    if (!(k in rank) || rank[k]<=last) return 0
    last=rank[k]
    p="(evidence 0 (for (" k ")) ("
    if (index(line,p)!=1 || substr(line,length(line)-1)!="))") return 0
    r=substr(line,length(p)+1,length(line)-length(p)-2)
    if (sub(/^by /,"",r)) {
        if (r!="(reject 0)" && r !~ origin) return 0
        rule[last]=r
        if (r ~ origin) {
            t=r; sub(/\).*/,"",t)
            if (split(t,a," ")>7) return 0
            sub(/^.*\(reply/,"",r)
            sub(/\)\)$/,"",r)
            if (split(r,a," ")>5) return 0
        }
    } else if (sub(/^counterexample /,"",r) && r ~ trace) {
        sub(/^\(trace 0 \(events \(/,"",r)
        sub(/\)\)$/,"",r)
        split(r,b,/\)\) \(returned /)
        m=split(b[1],a,/\) \(/)
        if (m>16) return 0
        for (i=1; i<=m; i++) if (split(a[i],parts," ")>7) return 0
        m=split(b[2],a," ")
        if (m<7 || m>12) return 0
        events[last]=b[1]; answer[last]=b[2]
    } else return 0
    return 1
}
function finish_file(    i,k) {
    for (i=1; i<=countKeys; i++) {
        k=keys[i]
        if (!bad && rule[i]!="") proof[k,++proposals[k]]=rule[i]
        if (!bad && events[i]!="" && witness(k,events[i],answer[i])) refuted[k]=1
        rule[i]=events[i]=answer[i]=""
    }
}
FNR==1 {
    finish_file()
    last=0
    bad=($0!=header)
    next
}
!bad && (FNR>countKeys+1 || !parse($0)) { bad=1 }
END {
    finish_file()
    derive()
    if (total!=2828) exit 2
    for (i=1; i<=countKeys; i++) {
        k=keys[i]
        proven=0
        for (j=1; j<=proposals[k]; j++)
            if (!failed[k] && !wrong[k,j]) proven=1
        if (proven) covered+=rows[k]
        else if (!missing) missing=k
        if (refuted[k] && !counter) counter=k
        if (refuted[k] && proven) conflict=1
    }
    if (conflict) print "conflict"
    else if (counter) print "refuted",counter
    else if (missing) print "unknown",covered+0 "/" total,missing
    else print "established",covered "/" total
}

# Only the observer knows how many bytes reached the peer. Recovery sees
# a host checkpoint and, in the hypothetical durable case, a lookup result.
function play(events,    n,i,seq) {
    n=split(events,seq," ")
    for (i=1; i<=n; i++) {
        insist(seq[i] in known,"event")
        state=transition(state,seq[i])
        insist(enabled && (!length(request) || host_step(request)==wanted),"host decision")
        invariant()
    }
}

# Try every offset on the same empty stream. Appending the guessed suffix
# uses the actual Apace queue, outside the APV 4 rules for a pending offer.
function guess(offset,seen,skip,    n,stream,i) {
    q=emptyQueue
    stream=origins(0,seen)
    n=3-skip
    if (n) {
        insist(provider("87 " origins(offset+skip,n))=="0 " n " 0 0 0","retry")
        for (i=0; i<n; i++) stream=stream " " provider("68")
    }
    insist((stream==origins(0,offset+3))==(offset+skip==seen),"guess")
    if (offset+skip<seen) duplicates++
    if (offset+skip>seen) omissions++
}

# Hypothesis: one indivisible publication stores both the queue change and
# this receipt. A second submission with the same key cannot write again.
function submit(id,bytes) {
    if (id in receipts)
        return index(receipts[id],id "|" bytes "|")==1 ? receipts[id] : "unknown"
    insist(offer==bytes,"durable intent")
    play("publish")
    return receipts[id]=id "|" bytes "|released|" pending
}
function lookup(id,fenced,completeHistory) {
    if (!fenced || !completeHistory) return "unknown"
    return id in receipts ? receipts[id] : "never"
}
function checkpoint(id,bytes) {
    return ledger() "|" pc "|" (pc==0 ? "-|-" : id "|" bytes)
}

# Only open, pending and recorded cuts. Every queue was fully drained.
# Derive the observer count from trusted progress before comparing it
# with the peer's actual transcript. Never use that transcript as input.
function restore(saved,answer,    s,h,a,b,extra,bytes,wire) {
    split(saved,s,/[|]/); split(s[1],h," ")
    bytes=wire="-"
    if (s[2]==2) {
        if (answer=="never") bytes=s[4]
        else {
            if (split(answer,a,/[|]/)!=4 || a[1]!=s[3] || a[2]!=s[4] ||
                a[3]!="released" || a[4]!~/^0 [1-3] 0 0 0$/) return ""
            split(a[4],b," "); extra=b[2]+0
            if (extra>h[6]) return ""
            wire=a[4]
        }
    } else if (s[2]!=5 && s[2]!=0) return ""
    return s[1] "|" s[2] "|" emptyQueue "|" (h[7]+extra) "|" bytes "|" wire
}
function recover(saved,answer,observedCount,line,    s,id,bytes,receipt,frozen) {
    state=restore(saved,answer)
    insist(length(state),"recovery")
    load_state(state)
    insist(drained==observedCount,"peer transcript")
    invariant()
    if (pc==2) {
        split(saved,s,/[|]/); id=s[3]; bytes=s[4]
        receipt=(answer=="never" ? submit(id,bytes) : answer)
        frozen=state
        insist(submit(id,bytes)==receipt && state==frozen,"duplicate submission")
        insist(submit(id,"wrong")=="unknown" && state==frozen,"conflicting submission")
        play("report")
    }
    if (pc==5) play("duplicate claim commit")
    if (head==line) play(turn)
    play(drainAll)
    insist(head==line+1 && !cursor && !held && spent==6*head && drained==spent,"finished head")
    recoveries++
}
function scenario(line,p,    id,bytes,intent,seen,answer,skip,recorded,committed) {
    state=initial
    if (line) play(turn " " drainAll " " turn " " drainAll)
    play(turn)
    # Free p cells. For zero progress, delay publication past the crash.
    if (p) for (skip=0; skip<p; skip++) play("drain")
    play("start return")
    id="client/owner1/work" line "/attempt2"
    delete receipts[id]
    bytes=offer
    intent=checkpoint(id,bytes)
    if (!p) surviving[line]=intent
    insist(intent==surviving[line],"identical host record")
    if (p) submit(id,bytes)
    play(drainAll)
    seen=drained
    insist(seen==6*line+3+p && checkpoint(id,bytes)==intent,"hidden progress")
    for (skip=0; skip<=3; skip++) guess(6*line+3,seen,skip)
    insist(!length(restore(intent,lookup(id,1,0))) &&
           !length(restore(intent,lookup(id,0,1))),"uncertain")
    answer=lookup(id,1,1)
    if (p) {
        insist(!length(restore(intent,"other" answer)) &&
               !length(restore(intent,id "|wrong|released|" pending)) &&
               !length(restore(intent,id "|" bytes "|released|0 4 0 0 0")) &&
               !length(restore(intent,id "|" bytes "|held|" pending)),"mismatched receipt")
        play("report")
        recorded=checkpoint(id,bytes)
        play("claim commit")
        committed=checkpoint(id,bytes)
        recover(recorded,"unknown",seen,line)
        recover(committed,answer,seen,line)
    }
    recover(intent,answer,seen,line)
}
END {
    emptyQueue="0 0 0 0 0 0 0"
    turn="start return publish report claim commit"
    drainAll="drain drain drain"
    for (line=0; line<=1; line++) for (p=0; p<=3; p++) scenario(line,p)
    insist(duplicates==12 && omissions==12 && recoveries==20,"totals")
    print "32 guesses produced 12 duplicates and 12 omissions. All 20 modeled recoveries passed."
}

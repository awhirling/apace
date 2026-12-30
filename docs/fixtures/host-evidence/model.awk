# The reference state has host fields, the adapter phase, the physical
# queue, a count of checked drains and one offer or frozen publication.
FILENAME==ARGV[2] || FILENAME==ARGV[3] { if (FNR>1) definition($0); next }

BEGIN {
    groups=split("start report commit pause reopen move revoke claim wake",group," ")
    for (j=1; j<=groups; j++) {
        dispatch[group[j]]=j
        if (j!=2 && j!=9) dispatch["other_" group[j]]=j
    }
    dispatch["unfit"]=dispatch["other_unfit"]=6
    dispatch["stale_report"]=dispatch["duplicate"]=2
    dispatch["stale_wake"]=9
    events=split("start publish return report claim commit pause move unfit reopen revoke " \
        "drain close wake timeout stale_report duplicate stale_wake other_start other_claim " \
        "other_commit other_pause other_move other_unfit other_reopen other_revoke",eventName," ")
    for (j=1; j<=events; j++) known[eventName[j]]=1
    initial="1 0 0 0 0 0 0 0 0|0|0 0 0 0 0 0 0|0|-|-"
}
function insist(ok,what) {
    if (!ok) {
        print "Broken composition at " what ": " before " / " event > "/dev/stderr"
        exit 2
    }
}
function ledger() {
    return owner " " paused " " revoked " " head " " cursor " " held " " spent " " status " " progress
}
function load_state(state,    a,b) {
    split(state,a,/[|]/)
    prior=a[1]; pc=a[2]+0; q=a[3]; drained=a[4]+0; offer=a[5]; pending=a[6]
    split(prior,b," ")
    owner=b[1]+0; paused=b[2]+0; revoked=b[3]+0; head=b[4]+0; cursor=b[5]+0
    held=b[6]+0; spent=b[7]+0; status=b[8]+0; progress=b[9]+0
}
function save_state() {
    return ledger() "|" pc "|" q "|" drained "|" offer "|" pending
}
function origins(first,n,    s,j) {
    for (j=0; j<n; j++) s=s (j ? " " : "") "m" (first+j)
    return s
}
# Reachability starts at the empty queue. Check the stream even if the peer
# has drained the whole new prefix before the host receives the answer.
function invariant(    a,b,j,n,w,p,active,watch) {
    split(q,a," "); n=a[2]+0; w=a[4]+0
    active=(pc==1 || pc==2)
    watch=(pc==4 || pc==6 || pc==8 || pc==9)
    insist(head<=2 && cursor<6 && (head<2 || (!cursor && pc==0)),"backlog")
    insist(spent==6*head+cursor+progress && held+spent<=12,"quota")
    insist(held==(active ? 6-cursor : 0),"hold")
    insist((offer!="-")+(pending!="-")==active,"pending place")
    if (offer!="-") insist(offer==origins(spent,held),"pinned suffix")
    insist((status!=0)==(pc>=3 && pc<=8) && (progress>0)==(status==1),"completion")
    insist(!watch || status==2 || pc==9,"watch owner")
    insist(w==(pending=="1" ? 1 : watch ? (a[3] || n<3 ? 3 : 2) : 0),"watch")
    split(pending,b," ")
    p=(pending!="-" && b[1]==0 ? b[2]+0 : 0)
    insist(p<=held && n<=3 && drained+n==spent+p,"publication")
    for (j=0; j<n; j++)
        insist(a[5+(a[1]+j)%3]=="m" (drained+j),"destination byte")
}
# Replay the actual B queue and controller on symbolic message positions.
# Their APV 2 and 3 claims are separate prerequisites for the composition.
function provider(cmd,    frame,out,a,b,n,i,result) {
    frame=q " " cmd
    if (!(frame in queues)) {
        entry=queue
        queues[frame]=run(frame,split(frame,b," "))
    }
    out=queues[frame]
    insist(split(out,a,":")==3 && a[1]==0 && a[3]>=7 && a[3]<=12,"queue command")
    n=a[3]+0
    split(a[2],b," ")
    q=b[1]
    for (i=2; i<=7; i++) q=q " " b[i]
    for (i=8; i<=n; i++) result=result (i==8 ? "" : " ") b[i]
    return result
}
function control(cmd,action,    key) {
    key=pc " " cmd
    if (!(key in afterCode)) {
        entry=adapter
        reference(phase[pc+1],cmd)
        insist(implementation(pc,cmd) && observed==expected &&
               nextCode==rank[successor]-1,"adapter step")
        afterCode[key]=nextCode+0
        actions[key]=observed
    }
    insist(actions[key]==action " " zeros,"adapter action")
    pc=afterCode[key]
}
function simple(e,action) { control(e " 0 0 0 0 0 0 " zeros,action " 0 0") }
function begin_turn(    cmd,data) {
    if (revoked) {
        control("1 0 0 0 0 0 0 " zeros,"3 4 0")
        status=4
        return 2
    }
    # APV 1 gives site zero, this exact range and a saved copy of cursor.
    held=6-cursor
    data=origins(6*head,6)
    cmd="0 " cursor " 0 0 0 0 0 " data
    entry=adapter
    insist(implementation(pc,cmd) && nextCode==1 &&
           observed=="1 0 " held " " lanes(origins(spent,held)),"send")
    pc=nextCode+0
    offer=origins(spent,held)
    return 1
}
function settle(    a,n,code,count) {
    n=split(pending,a," ")
    code=a[1]+1
    count=(code==1 ? a[2]+0 : 0)
    control("3 0 1 1 1 1 " n " " zeros,"2 0 " n)
    control("4 " held " 0 0 0 0 " n " " lanes(pending),"3 " code " " count)
    arg=code; aux=count
    status=code; progress=count; spent+=count; held=0; pending="-"
    if (code==2) { provider("65"); return 4 }
    return 3
}
function finish_turn(    r) {
    # The APV 1 resume has already consumed this saved cursor and reply.
    r=cursor+progress
    arg=(r==6 ? 0 : r)
    aux=(r==6 ? 0 : status<=2 ? 1 : 2)
    if (aux==0) head++
    cursor=arg; status=progress=0
    simple(aux==2 ? 8 : 7,0)
    return aux==2 ? 7 : 6
}
# Each command runs at most one host decision. A bridge-only edge has no
# request, but must still be followed when deriving the reachable states.
function unavailable(state) { enabled=0; return state }
function transition(state,e,    old,who,k,what,action,a,out) {
    before=state; event=e; request=""; enabled=1
    load_state(state)
    old=pc
    if (e=="drain") {
        out=provider("68")
        if (length(out)) {
            insist(out=="m" drained,"drain")
            drained++
        }
    } else if (e=="close") provider("67")
    else if (e=="return") {
        if (pc!=1 && pc!=3 && pc!=4) return unavailable(state)
        simple(2,0)
    } else if (e=="timeout") simple(10,0)
    else if (e=="publish") {
        if (offer=="-") return unavailable(state)
        pending=provider("87 " offer)
        offer="-"
    } else {
        k=dispatch[e]
        what=group[k]
        arg=aux=action=0
        who=(e~/^other_/ ? 3-owner : owner)
        if (what=="report") {
            who=0
            if (e=="report") {
                if (pending=="-") return unavailable(state)
                action=settle()
            } else if (e=="duplicate") {
                if (!status || status==4) return unavailable(state)
                control("3 0 1 1 1 1 " (status==1 ? 5 : 1) " " zeros,"0 0 0")
            } else control("3 0 1 1 0 1 5 " zeros,"0 0 0")
        } else if (what=="wake") {
            who=0
            if (e=="wake") {
                split(q,a," ")
                if (a[4]!=3) return unavailable(state)
                control("5 0 1 1 1 0 0 " zeros,"6 0 0")
                provider("78"); arg=1; action=9
            } else control("5 0 1 1 0 0 0 " zeros,"0 0 0")
        } else if (what=="move") {
            arg=(e~/unfit$/ ? 0 : 1)
            if (who==owner && owner==1 && paused && !revoked && arg && (pc==0 || pc==9)) {
                simple(9,7)
                owner=2; paused=0; action=8
            }
        } else if (who==owner) {
            if (what=="start" && pc==0 && !paused && head<2) action=begin_turn()
            if (what=="claim" && (pc==5 || pc==6)) { simple(6,5); action=5 }
            if (what=="commit" && (pc==7 || pc==8)) action=finish_turn()
            if (what=="pause") paused=1
            if (what=="reopen") paused=0
            if (what=="revoke") { simple(11,0); revoked=1 }
        }
        request=prior " " old " " (k-1) " " who " " arg " " aux
        wanted=ledger() " " action
    }
    return save_state()
}
function host_step(frame,    r,a,b,j,s) {
    entry=host
    r=run(frame,14)
    if (split(r,a,":")!=3 || a[1]!=0 || a[3]!=10 || split(a[2],b," ")!=14) return ""
    s=b[1]
    for (j=2; j<=10; j++) s=s " " b[j]
    return s
}

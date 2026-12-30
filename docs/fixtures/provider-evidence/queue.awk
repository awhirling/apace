# The reference model operates on logical byte strings, independent of the
# provider's head placement. Strings have one leading space per byte.
function fifo(q,    i,s) {
    s=""
    for (i=0; i<q[2]; i++) s=s " " q[5+(q[1]+i)%3]
    return s
}
function valid_control(h,n,c,w) {
    return h<3 && n<=3 && c<=1 && (w<=1 || w==((c || n<3) ? 3 : 2))
}
function observe(result,    a,q,m,i,reply) {
    returned=state=""
    if (result=="unknown") return "unknown"
    split(result,a,":")
    if (a[1]==1 && a[3]==0) return "reject"
    if (a[1]!=0 || !numeric(a[3]) || a[3]+0<7 || a[3]+0>12) return "invalid"
    m=split(a[2],q," ")
    if (m!=12) return "invalid"
    for (i=1; i<=a[3]+0; i++) {
        if (i<=7) state=state (i==1 ? "" : " ") q[i]
        else reply=reply " " q[i]
    }
    returned=state reply
    for (i=1; i<=4; i++) if (!numeric(q[i])) return "invalid"
    if (!valid_control(q[1],q[2],q[3],q[4])) return "invalid"
    return q[3] "|" q[4] "|" fifo(q) "|" reply
}

# Derive the group and required observation from the old state and command.
function reference(frame,used,    a,n,c,w,cmd,s,p,i,r) {
    split(frame,a," ")
    n=a[2]+0; c=a[3]+0; w=a[4]+0; cmd=a[8]+0
    s=fifo(a)
    key="refuse"
    if (cmd==87 && w==0) {
        if (c) { key="closed"; r=" 2" }
        else if (n==3) { key="blocked"; w=1; r=" 1" }
        else {
            p=(used-8<3-n ? used-8 : 3-n)
            key="advance " p
            for (i=0; i<p; i++) s=s " " a[9+i]
            r=" 0 " p " 0 0 0"
        }
    } else if (cmd==68) {
        key=n ? "drain byte" : "drain empty"
        if (n) {
            r=" " a[5+a[1]]
            s=substr(s,length(r)+1)
            if (w==2) w=3
        }
    } else if (cmd==67) {
        key="close"; c=1
        if (w==2) w=3
    } else if (cmd==65 && w==1) {
        key="arm"; w=(c || n<3) ? 3 : 2
    } else if (cmd==78 && w==3) {
        key="consume"; w=0
    } else return "reject"
    return c "|" w "|" s "|" r
}

# Interpret the proposed byte origins and watch update on this entire row.
function predict(rule,frame,used,    t,a,s,r,i,w,mode) {
    if (rule=="(reject 0)") return "reject"
    split(frame,a," ")
    gsub(/[()]/,"",rule)
    split(rule,t," ")
    s=fifo(a)
    if (t[4]=="tail") {
        if (!a[2]) return "undefined"
        s=substr(s,length(a[5+a[1]])+2)
    }
    for (i=5; t[i]!="watch"; i++) {
        if (9+substr(t[i],2)>used) return "undefined"
        s=s " " a[9+substr(t[i],2)]
    }
    w=a[4]+0
    mode=t[i+1]
    if (mode=="due") w=1
    if (mode=="clear") w=0
    if (mode=="notify" && w==2) w=3
    if (mode=="check") w=(a[3] || a[2]<3) ? 3 : 2
    for (i+=3; i in t; i++) {
        if (t[i]=="first" && !a[2]) return "undefined"
        r=r " " (t[i]=="first" ? a[5+a[1]] : t[i])
    }
    return (a[8]==67 ? 1 : a[3]) "|" w "|" s "|" r
}
function row(frame,used,malformed,    expected,actual,i) {
    if (malformed) { key="framing"; expected="reject" }
    else expected=reference(frame,used)
    rows[key]++
    total++
    if (!proposals[key] || failed[key]) return
    actual=observe(run(frame,used))
    if (actual!=expected) { failed[key]=1; return }
    for (i=1; i<=proposals[key]; i++)
        if (predict(proof[key,i],frame,used)!=expected) wrong[key,i]=1
}
function derive(    h,n,c,w,base,i,s,ok) {
    for (i=0; i<8; i++) {
        row(s,i,1)
        s=s (i ? " " : "") "free" i
    }
    for (h=0; h<=3; h++) for (n=0; n<=4; n++)
    for (c=0; c<=2; c++) for (w=0; w<=4; w++) {
        base=(h==3 ? "hi3" : h) " " (n==4 ? "hi4" : n) " " \
             (c==2 ? "hi2" : c) " " (w==4 ? "hi4" : w) " x y z "
        ok=valid_control(h,n,c,w)
        if (ok) {
            row(base "68",8,0); row(base "67",8,0)
            row(base "65",8,0); row(base "78",8,0)
        }
        row(base (ok ? "other" : "opcode"),8,1)
        s=""
        for (i=0; i<6; i++) {
            s=s " b" i
            if (ok) row(base "87" s,9+i,0)
            row(base (ok ? "nonwrite" : "opcode") s,9+i,1)
        }
    }
}

# Start every negative replay at the empty stream. Never inject private state.
function witness(group,events,answer,    q,a,b,i,count,frame,used,expected,actual) {
    q="0 0 0 0 0 0 0"
    count=split(events,a,/\) \(/)
    for (i=1; i<=count; i++) {
        used=7+split(a[i],b," ")
        frame=q " " command[b[1]] substr(a[i],length(b[1])+1)
        expected=reference(frame,used)
        if (expected=="reject") return 0
        actual=observe(run(frame,used))
        if (i==count)
            return key==group && returned==answer && actual!=expected
        if (actual!=expected || key=="closed") return 0
        q=state
    }
    return 0
}

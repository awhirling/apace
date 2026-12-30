# Obligations for callback_write 0. The reference uses named phases. The
# implementation's phase byte is related to them only by a checked simulation.
BEGIN {
    split("open entering pending inline inline_wait recorded recorded_wait claimed claimed_wait parked failed isolated",phase," ")
    for (i=1; i<=12; i++) rank[phase[i]]=i
    returned["entering"]="pending"
    returned["inline"]="recorded"
    returned["inline_wait"]="recorded_wait"
    claim["recorded"]="claimed"
    claim["recorded_wait"]="claimed_wait"
    commit["claimed"]="open"
    commit["claimed_wait"]="parked"
    wake["inline_wait"]="inline"
    wake["recorded_wait"]="recorded"
    wake["claimed_wait"]="claimed"
    wake["parked"]="open"
    zeros="0 0 0 0 0 0"
}
function lanes(s,    k,a) {
    k=split(s,a," ")
    for (; k<6; k++) s=s (k ? " " : "") "0"
    return s
}
function expect_step(p,action,status,n,data) {
    successor=p
    expected=(action+0) " " (status+0) " " (n+0) " " lanes(data)
}
# A command excludes the private phase byte. Payload is supplied only to
# submit or to a decoder invoked after a matching inspect decision.
function reference(p,cmd,    v,e,matched,i,s,after) {
    split(cmd,v," ")
    e=v[1]+0
    matched=(v[3] && v[4] && v[5])
    expect_step(p)
    if (e==0 && p=="open") {
        for (i=8+v[2]; i<=13; i++) s=s (length(s) ? " " : "") v[i]
        expect_step("entering",1,0,6-v[2],s)
    } else if (e==1 && p=="open") expect_step("inline",3,4)
    else if (e==2 && p in returned) expect_step(returned[p])
    else if (e==3 && matched && (p=="entering" || p=="pending")) {
        if (v[6] && (v[7]==1 || v[7]==5)) expect_step(p,2,0,v[7])
        else expect_step("isolated",4)
    } else if (e==4) {
        after=(p=="entering" ? "inline" : "recorded")
        if (v[7]==1 && v[8]==1) expect_step(after "_wait",3,2)
        else if (v[7]==1 && v[8]==2) expect_step(after,3,3)
        else if (v[7]==5 && v[8]==0 && v[10]==0 && v[11]==0 && v[12]==0 &&
                 numeric(v[9]) && v[9]+0>=1 && v[9]+0<=v[2]+0) expect_step(after,3,1,v[9])
        else expect_step("isolated",4)
    } else if (e==5 && matched && p in wake) expect_step(wake[p],6)
    else if (e==6 && p in claim) expect_step(claim[p],5)
    else if (e==7 && p in commit) expect_step(commit[p])
    else if (e==8 && p in commit) expect_step("failed")
    else if (e==9 && (p=="open" || p=="parked")) expect_step(p,7)
}
function implementation(code,cmd,    r,a,frame,words) {
    frame=code " " cmd
    if (!(frame in cache)) cache[frame]=run(frame,14)
    r=cache[frame]
    if (split(r,a,":")!=3 || a[1]!=0 || a[3]!=10 || split(a[2],words," ")!=10) return 0
    nextCode=words[1]
    observed=substr(a[2],length(nextCode)+2)
    return 1
}
function row(p,cmd,    i) {
    rows[p]++
    total++
    reference(p,cmd)
    for (i=1; i<=maps; i++) {
        if (!attempt[i,p] || failed[i,p]) continue
        if (!implementation(codeOf[i,p],cmd) || observed!=expected || nextCode!=codeOf[i,successor])
            failed[i,p]=1
    }
}
function decoder(p,n,    pre,i) {
    pre="4 " n " 0 0 0 0 "
    for (i=0; i<=3; i++) row(p,pre "1 " lanes(i==3 ? "hi3" : i))
    # Wrong tag, then first nonzero high count byte, then all high bytes zero.
    row(p,pre "5 hi1 lo x y z 0")
    row(p,pre "5 0 lo hi1 y z 0")
    row(p,pre "5 0 lo 0 hi1 z 0")
    row(p,pre "5 0 lo 0 0 hi1 0")
    for (i=0; i<=7; i++) row(p,pre "5 0 " (i==7 ? "hi7" : i) " 0 0 0 0")
}
function derive(    i,p,e,s,a,b,t,r,n,bits) {
    for (i=1; i<=12; i++) {
        p=phase[i]
        for (s=0; s<6; s++) row(p,"0 " s " 0 0 0 0 0 m0 m1 m2 m3 m4 m5")
        for (e=1; e<=11; e++)
            if (e!=3 && e!=4 && e!=5) row(p,e " 0 " zeros " 0 0 0 0 0")
        for (a=0; a<=1; a++) for (b=0; b<=1; b++) for (t=0; t<=1; t++) {
            bits=a " " b " " t
            row(p,"5 0 " bits " 0 0 " zeros)
            for (r=0; r<=1; r++) for (n=0; n<=6; n++)
                row(p,"3 0 " bits " " r " " n " " zeros)
        }
        if (p=="entering" || p=="pending") for (n=1; n<=6; n++) decoder(p,n)
    }
}

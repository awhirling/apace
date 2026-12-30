# Independent concrete checks on the pinned adapter and queue. The APV
# checker does not rely on these samples. Keep both programs as data.
FILENAME==ARGV[2] { if (FNR>1) definition($0); next }
function require_case(ok,label) {
    if (!ok) { print "Mismatch at " label > "/dev/stderr"; exit 1 }
}
function step(cmd,want,    old) {
    old=pc
    require_case(implementation(pc,cmd) && observed==want " " zeros,old " / " cmd)
    pc=nextCode
}
function simple_step(event,action) {
    step(event " 0 0 0 0 0 0 " zeros,action " 0 0")
}
function callback(n,size,bytes,action) {
    step("3 0 1 1 0 1 " size " " zeros,"0 0 0")
    step("3 0 1 1 1 1 " size " " zeros,"2 0 " size)
    step("4 " n " 0 0 0 0 " size " " lanes(bytes),action)
    step("3 0 1 1 1 1 " size " " zeros,"0 0 0")
}
function sweep(    n,t,k,data,want,size,good,bad) {
    for (n=1; n<=6; n++) for (t=0; t<256; t++) for (k=-1; k<=8; k++) {
        size=(k<0 ? 1 : 5)
        data=t (k<0 ? "" : (k==8 ? " 255 255 255 255" : " " k " 0 0 0"))
        want="4 0 0"
        if (k<0 && (t==1 || t==2)) want="3 " (t+1) " 0"
        if (!t && k>0 && k<=n) want="3 1 " k
        pc=2
        callback(n,size,data,want)
        if (pc==11) bad++
        else good++
    }
    require_case(good==33 && bad==15327,"callback totals")
}
function provider(cmd,    adapter,out,r,q,i) {
    adapter=entry; entry=queue
    out=run(state " " cmd,7+split(cmd,q," "))
    entry=adapter
    require_case(split(out,r,":")==3 && r[1]==0 && r[3]+0>=7,"provider " cmd)
    split(r[2],q," ")
    state=q[1]; answer=""
    for (i=2; i<=7; i++) state=state " " q[i]
    for (i=8; i<=r[3]+0; i++) answer=answer (i==8 ? "" : " ") q[i]
    if (cmd=="68") drained=drained " " answer
}
function submit(suffix,    a,j,cmd) {
    cmd="0 " cursor " 0 0 0 0 0 111 107 61 49 50 10"
    require_case(implementation(pc,cmd) && nextCode==1,"submit")
    pc=nextCode
    split(observed,a," ")
    hold=a[3]
    require_case(observed=="1 0 " (6-cursor) " " lanes(suffix),"offer bytes")
    cmd="87"
    for (j=1; j<=hold; j++) cmd=cmd " " a[3+j]
    provider(cmd)
    pending=answer
}
function settle(p,    size,tmp) {
    size=split(pending,tmp," ")
    callback(hold,size,pending,(p ? "3 1 " p : "3 2 0"))
    spent+=p; hold=0
    if (!p) provider("65")
}
function finish() {
    simple_step(6,5)
    simple_step(6,0)
    simple_step(7,0)
    cursor=spent
}
function handover() {
    state="0 0 0 0 0 0 0"
    pc=cursor=spent=0
    submit("111 107 61 49 50 10")
    simple_step(2,0)
    simple_step(10,0)
    simple_step(9,0)
    require_case(pc==2 && hold==6 && !spent,"delay")
    settle(3)
    require_case(spent==3 && !cursor,"before commit")
    finish()
    submit("49 50 10")
    provider("68")                    # drain after blocking but before arm
    settle(0)
    require_case(state=="1 2 0 3 111 107 61","latched")
    simple_step(6,0)                  # cannot reenter the start phase
    simple_step(2,0)
    finish()
    simple_step(9,7)
    step("5 0 1 0 1 0 0 " zeros,"0 0 0")
    require_case(pc==9,"parked after transfer")
    step("5 0 1 1 1 0 0 " zeros,"6 0 0")
    provider("78")
    submit("49 50 10")
    settle(1)
    simple_step(2,0)
    finish()
    provider("68"); provider("68"); provider("68")
    submit("50 10")
    settle(2)
    simple_step(2,0)
    finish()
    provider("68"); provider("68")
    require_case(drained==" 111 107 61 49 50 10" && spent==6 && !hold && pc==0,"stream")
}
END {
    handover()
    sweep()
    print "Queue handover and 15,360 callback cases passed with stale and duplicate notifications."
}

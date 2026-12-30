# Read only the domain and worker calls collected by the reference traversal.
# A request is kind, length and fourteen bytes. A result is status, length
# and the published prefix padded to twelve bytes. The tags 244..255 stand
# for the twelve distinct message positions in the adapter and queue frames.
function octet(x) {
    if (x ~ /^m([0-9]|1[01])$/) return 244+substr(x,2)
    if (x !~ /^[0-9]+$/ || x+0>255) exit 2
    return x+0
}
function lane(a,n,width,    j,s) {
    for (j=1; j<=width; j++) s=s (j<=n ? hex[octet(a[j])] : "00")
    return s
}
function send(kind,n,a) {
    if (n<8 || n>14) exit 2
    print hex[kind] hex[n] lane(a,n,14)
    count[kind]++
}
function receive(name,n,b,    path) {
    path=work "/" name ".hex"
    print "00" hex[n] lane(b,n,12) > path
}
BEGIN {
    variants=split("base charge early repeat revoke wake",name," ")
    for (i=0; i<256; i++) hex[i]=sprintf("%02x",i)
}
# One header and nine decision group counts precede the host domain.
NR==FNR && FNR<=10 { next }
NR==FNR {
    if (NF!=24) exit 2
    for (i=1; i<=14; i++) a[i]=$i
    send(0,14,a)
    for (v=1; v<=variants; v++) {
        for (i=1; i<=10; i++) b[i]=$(14+i)
        # The first fourteen fields follow the input table in host-evidence.md.
        # Field 24 is the reference action. Each edit changes only its own
        # decision, so errors never propagate to later inputs.
        if (name[v]=="charge" && $11==1 && $13) b[7]=$7+$6
        if (name[v]=="early" && $11==5 && $10==5 && $1==1 && $12==1 && $2 && !$3 && $13) {
            b[1]=2; b[2]=0; b[10]=8
        }
        if (name[v]=="repeat" && $24==6 && !$14) b[4]=$4
        if (name[v]=="revoke" && $24==2 && $3) { b[6]=6-$5; b[8]=0; b[10]=1 }
        if (name[v]=="wake" && $24==9 && $1==2) b[10]=0
        receive(name[v],10,b)
        for (i=1; i<=10; i++) if (b[i]!=$(14+i)) { differences[v]++; break }
    }
    next
}
{
    if (split($0,p,":")!=5 || p[1]!~/^[12]$/ || p[3]!=0) exit 2
    send(p[1],split(p[2],a," "),a)
    if (split(p[4],b," ")<p[5] || p[5]<7 || p[5]>12) exit 2
    for (v=1; v<=variants; v++) receive(name[v],p[5],b)
}
END {
    if (count[0]!=31904 || count[1]!=136 || count[2]!=661) exit 2
    if (differences[2]!=560 || differences[3]!=41 || differences[4]!=48 ||
        differences[5]!=20 || differences[6]!=144) exit 2
}

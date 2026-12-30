# Reference evaluation shared by the queue and adapter fixtures. Each driver
# pins its B streams and checks their types. Interpret the source as data.
function read_node(    n,k) {
    n=++nodes
    if (token[pos]!="(") { op[n]=token[pos++]; return n }
    pos++
    op[n]=token[pos++]
    for (k=1; token[pos]!=")"; k++) {
        if (pos>nt) exit 2
        child[n,k]=read_node()
    }
    arity[n]=k-1
    pos++
    return n
}
function definition(line,    n,f,c,b,i,t) {
    gsub(/\(/,"( ",line)
    gsub(/\)/," )",line)
    nt=split(line,token," ")
    pos=1
    n=read_node()
    if (pos!=nt+1 || op[n]!="fn") exit 2
    f=op[child[n,1]]
    c=child[n,4]
    b=child[n,5]
    inputs[f]=child[c,1]
    pre[f]=child[child[c,3],1]
    post[f]=child[child[c,4],1]
    for (i=1; i<arity[b]; i++) {
        t=child[b,i]
        target[f,op[child[t,1]]]=op[child[t,2]]
    }
    body[f]=child[b,i]
}

# Free cells and offer positions may be copied but never coerced to numbers.
# hiN covers N..255. The two opcode classes exclude the tested constants.
function unsupported() { gap=1; return 0 }
function numeric(x) { return x ~ /^[0-9]+$/ }
function compare(kind,x,y) {
    if (!numeric(y)) return unsupported()
    if (x ~ /^hi[1-7]$/ && y+0<substr(x,3)+0) return kind=="gt"
    if (kind=="eq" && x=="other" && (y==65 || y==67 || y==68 || y==78)) return 0
    if (kind=="eq" && x=="nonwrite" && y==87) return 0
    if (!numeric(x)) return unsupported()
    if (kind=="eq") return x+0==y+0
    return kind=="gt" ? x+0>y+0 : x+0<=y+0
}
function invoke(f,    r) {
    if (!pre[f] || !expr(pre[f],f)) return unsupported()
    r=expr(body[f],f)
    value[f,"result"]=r
    if (!expr(post[f],f)) return unsupported()
    return r
}
# Each pinned function has its own bindings. No recursion or shadowing.
# Array lanes are space separated. Pairs have scalar or array left elements.
function expr(n,f,    k,a,b,c,x,y,z,i,j,g,p,v,buf,t) {
    if (gap) return 0
    if (!n || ++steps>1024) return unsupported()
    k=op[n]
    if (!arity[n]) {
        if (numeric(k)) return k+0
        if (k=="true") return 1
        if (!((f,k) in value)) return unsupported()
        return value[f,k]
    }
    a=child[n,1]; b=child[n,2]; c=child[n,3]
    if (k=="let") {
        value[f,op[a]]=expr(b,f)
        return expr(c,f)
    }
    if (k=="call") {
        g=target[f,op[a]]
        for (i=1; i<arity[n]; i++)
            value[g,op[child[inputs[g],i]]]=expr(child[n,i+1],f)
        return invoke(g)
    }
    if (k=="loop") {
        p=op[a]; v=op[b]
        value[f,p]=expr(child[a,1],f)
        z=expr(child[child[b,1],1],f)
        if (!numeric(z) || z>7 || op[c]!="next") return unsupported()
        for (j=0; j<z; j++) {
            value[f,v]=j
            value[f,p]=expr(child[c,1],f)
        }
        return expr(child[child[n,4],1],f)
    }
    if (k=="fill") {
        x=expr(c,f); t=x
        for (i=1; i<op[b]+0; i++) t=t " " x
        return t
    }
    if (k=="convert") {
        y=expr(b,f)
        return numeric(y) && y<=255 ? y : unsupported()
    }
    x=expr(a,f)
    if (k=="u32") return x
    if (k=="not") return !x
    if (k=="if") return expr(x ? b : c,f)
    if (k=="and") return x && expr(b,f)
    if (k=="or") return x || expr(b,f)
    if (k=="first") return substr(x,1,index(x,":")-1)
    if (k=="second") return substr(x,index(x,":")+1)
    if (k=="len") return split(x,buf," ")
    y=expr(b,f)
    if (k=="pair") return x ":" y
    if (k=="at" || k=="put") {
        if (k=="put") z=expr(c,f)
        j=split(x,buf," ")
        if (!numeric(y) || y+0>=j) return unsupported()
        if (k=="at") return buf[1+y]
        buf[1+y]=z
        t=buf[1]
        for (i=2; i<=j; i++) t=t " " buf[i]
        return t
    }
    if (k=="eq" || k=="le" || k=="gt") return compare(k,x,y)
    if (!numeric(x) || !numeric(y)) return unsupported()
    # All arithmetic results here must fit a byte, including used minus 8.
    if (k=="sub" && x+0>=y+0) return x-y
    if (k=="add" && x+y<=255) return x+y
    if (k=="rem" && y+0>0) return x%y
    return unsupported()
}
function run(frame,used,    i,r) {
    steps=gap=0
    for (i=used; i<14; i++) frame=frame (i ? " " : "") 0
    value[entry,op[child[inputs[entry],1]]]=frame
    value[entry,op[child[inputs[entry],2]]]=used
    r=invoke(entry)
    return gap ? "unknown" : r
}
FILENAME==ARGV[1] { if (FNR>1) definition($0); next }

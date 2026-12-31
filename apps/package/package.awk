# Local packages with exact ID imports. Generic definitions range over
# the two unsigned word types. Emit and compile every legal application.
#
# The first pass writes one object per digest. The native driver hashes
# these bytes and invokes the second pass with packages=0, leaving this
# reader independent of the host digest utility.
BEGIN {
    stage=ARGV[1] "/"
    ARGC=1
    if (packages) {
        while ((status=getline file < (stage "files"))>0)
            ARGV[ARGC++]=stage file
        if (status<0 || ARGC==1) fail("Missing package inputs.")
    } else {
        bind_names()
        ARGV[ARGC++]=stage "template"
    }
}
function hash(    h) {
    if ((getline h < (stage "hashes"))!=1 || length(h)!=64 || h!~/^[0-9a-f]+$/)
        fail("Incomplete package digest.")
    return h
}
function bind_names(    id,h,key,pin,line,rc) {
    while ((rc=getline id < (stage "ids"))>0) taken[id]=1
    if (rc<0) fail("Missing source IDs.")
    while ((rc=getline key < (stage "instances"))>0) {
        h="@" substr(hash(),1,32)
        if (taken[h]++) fail("Duplicate specialization ID.")
        name[key]=h
    }
    if (rc<0) fail("Missing specialization list.")
    if ((getline line < (stage "direct"))!=1) fail("Missing package root.")
    printf "%s",line > (stage "selected")
    while ((rc=getline pin < (stage "pins"))>0)
        printf " (%s h%s)",pin,hash() > (stage "selected")
    if (rc<0 || (getline line < (stage "hashes"))!=0) fail("Incomplete package pins.")
    print "))" > (stage "selected")
}
!packages {
    while (match($0, /@[0-9a-f]+_u(8|32)(_u(8|32))?/)) {
        key=substr($0,RSTART,RLENGTH)
        if (!(key in name)) fail("Missing specialization ID.")
        $0=substr($0,1,RSTART-1) name[key] substr($0,RSTART+RLENGTH)
    }
    print
    next
}
FNR==1 {
    if (depth) fail("Unclosed list at a file boundary.")
    source=substr(FILENAME,length(stage)+1)
    start[source]=forms+1
}
{
    parse($0)
    last[source]=forms
}
function expect(p,tag,lo,hi) {
    if (head(p)!=tag || arity[p]<lo || (hi && arity[p]>hi)) fail("Expected " tag ".")
}
function identity(k) {
    if (k !~ /^@[0-9a-f]+$/ || length(k)!=33) fail("Invalid ID.")
    return k
}
function identifier(k) {
    if (k !~ /^[a-z_][a-z_0-9]*$/ || length(k)>128) fail("Invalid name.")
    return k
}
function label(p) { expect(p,"label",2,2); identifier(item(p,2)) }
function version(p,    i,n,s) {
    if (arity[p]!=3) fail("Expected a three-part version.")
    for (i=1;i<=3;i++) {
        n=item(p,i)
        if (n!~/^(0|[1-9][0-9]*)$/ || n+0>4294967295) fail("Invalid version.")
        s=s sprintf("%010.0f",n)
    }
    return "v" s
}
function single(file) {
    if (!start[file] || start[file]!=last[file]) fail("Expected one record per manifest or version file.")
    return roots[start[file]]
}
function manifest(i,    p,id,m,j,k,r,n,d,a,b,mod,group,z,h,kind) {
    p=single("m." i)
    expect(p,"package",6,6)
    if (item(p,2)!="0") fail("Unknown package revision.")
    id=pid[i]=identity(item(p,3))
    if (slot[id]) fail("Duplicate package.")
    slot[id]=i
    label(child[p,4])
    if (i>1) {
        z=single("v." i)
        release[id]=version(z)
        pinned[id]=render(z)
    }
    r=child[p,5]
    expect(r,"requires",1)
    for (j=2;j<=arity[r];j++) {
        n=child[r,j]
        expect(n,"need",5,5)
        d=identity(item(n,2))
        if (need[id,d]++) fail("Duplicate dependency.")
        dep[id,++degree[id]]=d
        a=lower[id,d]=version(child[n,3])
        b=upper[id,d]=version(child[n,4])
        if (a>=b) fail("Empty version range.")
        if (i==1) direct[d]=" (" d " " render(child[n,3]) " " render(child[n,4]) ")"
        z=child[n,5]
        expect(z,"imports",2)
        for (k=2;k<=arity[z];k++) {
            h=identity(item(z,k))
            if (imports[id,h]) fail("Duplicate import.")
            imports[id,h]=d
        }
    }
    m=child[p,6]
    expect(m,"modules",2)
    for (j=2;j<=arity[m];j++) {
        mod=child[m,j]
        expect(mod,"module",6,6)
        h=identity(item(mod,2))
        if (modules[id,h]++) fail("Duplicate module.")
        label(child[mod,3])
        for (k=4;k<=6;k++) {
            group=child[mod,k]
            kind=(k==4?"members":(k==5?"share":"expose"))
            expect(group,kind,1)
            for (z=2;z<=arity[group];z++) {
                d=identity(item(group,z))
                if (k==4) {
                    if (owner[d]) fail("Duplicate member " d)
                    owner[d]=id
                    module[d]=h
                } else {
                    if (module[d]!=h || owner[d]!=id || access[d]) fail("Invalid visibility for " d)
                    access[d]=kind
                }
            }
        }
    }
}
function visit(id,    i,d) {
    if (active[id]) fail("Cyclic package requirements.")
    if (visited[id]) return
    active[id]=1
    for (i=1;i<=degree[id];i++) {
        d=dep[id,i]
        if (!slot[d]) fail("Missing dependency " d)
        if (d==pid[1]) fail("Cyclic package requirements.")
        if (release[d]<lower[id,d] || release[d]>=upper[id,d]) fail("Version outside requested range for " d)
        visit(d)
    }
    active[id]=0
    visited[id]=1
}
function definition(p,i,    id,g,k,u,v,j,n) {
    id=identity(item(p,2))
    if (owner[id]!=pid[i] || def[id]) fail("Missing or duplicate membership for " id)
    def[id]=p
    print id > (stage "ids")
    label(child[p,3])
    if (head(p)=="fn") {
        expect(p,"fn",6,6)
        u=child[p,4]
        expect(u,"export",1,2)
        if (access[id]=="expose") fail("Use export to publish a function.")
        if (arity[u]==2) {
            v=identifier(item(u,2))
            if (access[id] || exported[pid[i],v]++) fail("Invalid or duplicate export " v)
            access[id]="export"
            if (i==1 && v=="run") entry=id
        }
        g=child[p,5]
        expect(g,"contract",5,6)
    } else {
        expect(p,"type",4,4)
        g=child[p,4]
        expect(g,"shape",2,3)
    }
    k=child[g,2]
    if (head(k)=="params") {
        expect(k,"params",2,3)
        decl[id]=k
        count[id]=arity[k]-1
        for (j=2;j<=arity[k];j++) {
            n=identifier(item(k,j))
            if (param[id,n]) fail("Duplicate parameter.")
            param[id,n]=j-1
        }
    }
}
function reference(from,to,    pkg) {
    if (!def[to]) fail("Missing definition " to)
    pkg=owner[from]
    if (pkg==owner[to]) {
        if (module[from]!=module[to] && !access[to]) fail("Private module member " to)
    } else {
        if (imports[pkg,to]!=owner[to]) fail("Missing direct import " to)
        if (access[to]!="export" && access[to]!="expose") fail("Private dependency " to)
        used[pkg,to]=1
    }
}
function typename_of(p,id,    k) {
    if (atom[p]=="u8" || atom[p]=="u32") return atom[p]
    expect(p,"param",2,2)
    k=param[id,item(p,2)]
    if (!k) fail("Free type parameter.")
    return arg[k]
}
function expand(p,id,    i,s,d,k,t) {
    if (!arity[p]) {
        d=atom[p]
        if (d~/^@/) {
            reference(id,d)
            if (count[d]) fail("Missing type arguments for " d)
        }
        return d
    }
    if (head(p)=="param") return typename_of(p,id)
    if (head(p)=="of") {
        d=identity(item(p,2))
        reference(id,d)
        if (!count[d] || arity[p]!=count[d]+2) fail("Wrong type arguments for " d)
        s=d
        for (i=3;i<=arity[p];i++) s=s "_" typename_of(child[p,i],id)
        return s
    }
    s="("
    for (i=1;i<=arity[p];i++) {
        k=child[p,i]
        if (k==decl[id]) continue
        if (p==def[id] && i==2) t=concrete
        else if (p==def[id] && i==4 && head(p)=="fn") t=(id==entry?"(export run)":"(export)")
        else t=expand(k,id)
        s=s (i==1?"":" ") t
    }
    return s ")"
}
function specialize(id,level,key,    i,file) {
    if (level<=count[id]) {
        for (i=1;i<=2;i++) {
            arg[level]=(i==1?"u8":"u32")
            specialize(id,level+1,key "_" arg[level])
        }
    } else {
        if (++emitted>1024) fail("Too many concrete definitions.")
        if (key!=id) {
            print key > (stage "instances")
            file=stage "object." (++objects)
            print key > file
            close(file)
        }
        concrete=key
        print expand(def[id],id)
    }
}
# Insertion order in these two small sets does not enter the lock.
function ordered(set,seq,    i,k,n) {
    for (k in set) {
        i=++n
        while (i>1 && seq[i-1]>k) { seq[i]=seq[i-1]; i-- }
        seq[i]=k
    }
    return n+0
}
END {
    if (failed) exit 1
    if (!packages) exit
    if (depth) fail("Incomplete list.")
    for (i=1;i<=packages;i++) manifest(i)
    visit(pid[1])
    for (file in start) if (file~/^s\./) {
        split(file,bits,/[.]/)
        h=roots[start[file]]
        expect(h,"apace",2,2)
        if (item(h,2)!="0") fail("Unknown source revision.")
        for (j=start[file]+1;j<=last[file];j++) definition(roots[j],bits[2])
    }
    for (key in owner) if (!def[key]) fail("Missing member " key)
    if (!entry || count[entry]) fail("The root must export one concrete run function.")
    print "(apace 0)"
    printf "" > (stage "instances")
    num=ordered(def,defs)
    for (i=1;i<=num;i++) specialize(defs[i],1,defs[i])
    for (key in imports) if (!used[key]) fail("Unused import.")
    printf "(lock 0 (root %s) (direct",pid[1] > (stage "direct")
    total=ordered(slot,pkgs)
    for (i=1;i<=total;i++) printf "%s",direct[pkgs[i]] > (stage "direct")
    print ") (selected" > (stage "direct")
    printf "" > (stage "pins")
    for (i=1;i<=total;i++) {
        id=pkgs[i]
        if (id==pid[1]) continue
        if (!visited[id]) fail("Unused dependency " id)
        j=slot[id]
        print id,pinned[id] > (stage "pins")
        file=stage "object." (++objects)
        print render(single("m." j)) > file
        print "(apace 0)" > file
        for (k=1;k<=num;k++) if (owner[defs[k]]==id) print render(def[defs[k]]) > file
        close(file)
    }
}

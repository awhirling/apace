# Frame extended drafts for C, then lower packed byte layouts using its
# typed literals. C owns constant dependencies, arithmetic and specialization.
BEGIN { draft_types=1 }
{ parse($0) }
function name_of(p,    n) {
    n=atom[p]
    if (n !~ /^[a-z_][a-z_0-9]*$/) fail("Expected a declaration name.")
    return n
}
function check_count(p,n) {
    if (arity[p]!=n) fail("Invalid " head(p) " form.")
}
function number(p,    op,a,b,n,limit) {
    op=head(p)
    if (op=="u32") {
        check_count(p,2)
        p=child[p,2]
    }
    limit=4294967295
    if (op=="add" || op=="sub" || op=="mul") {
        check_count(p,3)
        a=number(child[p,2]); b=number(child[p,3])
        n=(op=="add"?a+b:(op=="sub"?a-b:a*b))
    } else {
        if (atom[p] !~ /^(0|[1-9][0-9]*)$/) fail("Expected an unsigned u32 constant.")
        n=atom[p]+0
    }
    if (n<0 || n>limit) fail("Constant out of range for u32.")
    return sprintf("%.0f",n)
}
function layout(p,    n,i,d,f,a,b,j,g) {
    n=name_of(child[p,2])
    if (n in size) fail("Duplicate layout " n ".")
    if (arity[p]<4) fail("Expected a size and fields for layout " n ".")
    size[n]=number(child[p,3])
    for (i=4;i<=arity[p];i++) {
        d=child[p,i]; check_count(d,3)
        f=name_of(child[d,1])
        if ((n,f) in start) fail("Duplicate field " n "." f ".")
        a=number(child[d,2])+0; b=number(child[d,3])+0
        if (!b || a>size[n]+0 || b>size[n]-a) fail("Field " n "." f " is outside its layout or empty.")
        for (j=4;j<i;j++) {
            g=head(child[p,j])
            if (a<start[n,g]+width[n,g] && start[n,g]<a+b)
                fail("Fields " n "." f " and " n "." g " overlap.")
        }
        start[n,f]=a; width[n,f]=b
    }
}
function replace(p,dimension,binding,    op,n,f,i,s,k,v,a,named) {
    if (!arity[p]) return atom[p]
    # A field or parameter named width is not an expression.
    op=binding?"":head(p)
    if (op=="const") {
        fail("Unknown constant " item(p,2) ".")
    }
    if (op=="size_of" || op=="offset" || op=="width" || op=="byte_at" || op=="byte_put") {
        n=name_of(child[p,2])
        if (!(n in size)) fail("Unknown layout " n ".")
        if (op=="size_of") {
            check_count(p,2); v=size[n]
        } else {
            f=name_of(child[p,3])
            if (!((n,f) in start)) fail("Unknown field " n "." f ".")
            if (op=="byte_at" || op=="byte_put") {
                check_count(p,op=="byte_at"?5:6)
                i=number(child[p,5])+0
                if (i>=width[n,f]) fail("Byte outside field " n "." f ".")
                a="(as (array u8 " size[n] ") " replace(child[p,4],0,0) ")"
                s=" " a " (u32 " sprintf("%.0f",start[n,f]+i) ")"
                if (op=="byte_at") return "(at" s ")"
                return "(put" s " " replace(child[p,6],0,0) ")"
            }
            check_count(p,3)
            v=sprintf("%.0f",op=="offset"?start[n,f]:width[n,f])
        }
        return dimension?v:"(u32 " v ")"
    }
    s="("
    for (i=1;i<=arity[p];i++) {
        named=(op=="in" || op=="record" || (op=="make" && i>2) ||
            (op=="loop" && (i==2 || i==3)) || ((op=="unpack" || op=="borrow") && i==2))
        s=s (i==1?"":" ") replace(child[p,i],i==3 && (op=="array" || op=="fill"),named)
    }
    return s ")"
}
END {
    if (failed) exit 1
    if (depth || !forms || render(roots[1])!="(apace 0)") fail("Expected a complete Apace draft.")
    if (prepare) {
        print "(apace 0)"
        for (i=2;i<=forms;i++) {
            op=head(roots[i])
            decl[i]=(op=="const" || op=="template")
            if (decl[i]) print render(roots[i])
        }
        for (i=2;i<=forms;i++) if (!decl[i]) print render(roots[i])
    } else {
        for (i=2;i<=forms;i++) if (head(roots[i])=="layout") layout(roots[i])
        for (i=1;i<=forms;i++) if (head(roots[i])!="layout") print replace(roots[i],0,0)
    }
}

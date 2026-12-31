# Lower small products to scalar proof obligations. Only read complete
# compiler-checked groups. Symbolic values are immutable trees. Every
# scalar operation is bound eagerly, under the original path condition.
{ parse($0) }

function value(k,s,    v) {
    if (++values>4096) fail("Too many values.")
    v=values
    kind[v]=k
    term[v]=s
    return v
}
function addpart(v,x) {
    if (!x || ++lengths[v]>64) fail("Product is too large.")
    part[v,lengths[v]]=x
    return v
}
function scalar(v) {
    if (!length(term[v])) fail("Expected a scalar.")
    return term[v]
}
function parameter(k) {
    if (++inputs>8) fail("More than eight scalar components.")
    if (mode=="replay" && !reading_result)
        return k=="u32"?"(u32 " slot[inputs] ")":slot[inputs]
    parameter_kind[inputs]=k
    params=params " (p" inputs " " k ")"
    return "p" inputs
}
function input(t,    v,i,k,r,n,word,byte) {
    k=atom[t]
    if (k~/^(bool|u8|u32)$/) {
        v=value(k,parameter(k))
        ordinal[v]=inputs
        return v
    }
    if (k~/^@/) {
        r=shape[k]
        if (!r) fail("Unknown record.")
        interface=interface " " k render(r)
        v=value(k)
        for (i=2;i<=arity[r];i++) addpart(v,input(child[child[r,i],2]))
        return v
    }
    k=head(t)
    v=value(k)
    if (k=="array") {
        n=item(t,3)+0
        if (n>64) fail("Array is too large.")
        # Four independent bytes can be represented by one arbitrary
        # word. This also aligns bits of binary codecs for the solver.
        i=0
        if (item(t,2)=="u8") {
            while (i+4<=n) {
                word=parameter("u32")
                for (r=0;r<4;r++) {
                    byte=value("u8","(convert u8 (band (shr " word " " (8*r) ") (u32 255)))")
                    ordinal[byte]=inputs
                    divisor[byte]=256^r
                    addpart(v,byte)
                }
                i+=4
            }
        }
        for (;i<n;i++) addpart(v,input(child[t,2]))
    } else if (k=="pair") {
        addpart(v,input(child[t,2]))
        addpart(v,input(child[t,3]))
    } else if (k=="option") {
        if (!reading_result) option_input=1
        addpart(v,input(boolean))
        addpart(v,input(child[t,2]))
    } else fail("Unknown value type.")
    return v
}
# Keep even discarded or overwritten operands live. A total default
# outside the selected branch prevents off-path arithmetic faults.
function bind(k,s,guard,total,    v,zero) {
    if (++bindings>210) fail("Too many scalar operations.")
    v=value(k,"v" ++serial)
    zero=k=="bool"?"false":(k=="u32"?"(u32 0)":"0")
    if (guard!="true") s="(if " guard " " s " " zero ")"
    names[bindings]=term[v]
    rhs[bindings]=s
    safe[bindings]=total
    return v
}
function close_lets(s,    i) {
    # All eager operands have their own bindings. Only drop an unused
    # operation known to be total, never a bounds check or checked math.
    for (i=bindings;i>0;i--)
        if (!safe[i] || s ~ ("(^|[ (])" names[i] "([ )]|$)"))
            s="(let " names[i] " " rhs[i] " " s ")"
    bindings=0
    return s
}
function path(g,c) {
    return g=="true"?c:scalar(bind("bool","(and " g " " c ")","true",1))
}
function select_value(c,x,y,    v,i) {
    if (x==y) return x
    if (kind[x]!=kind[y]) fail("Incompatible projections.")
    if (length(term[x])) return bind(kind[x],"(if " c " " scalar(x) " " scalar(y) ")","true",1)
    v=value(kind[x])
    if (kind[x]=="option" && (lengths[x]==1 || lengths[y]==1)) {
        addpart(v,select_value(c,part[x,1],part[y,1]))
        if (lengths[x]==2) addpart(v,part[x,2])
        if (lengths[y]==2) addpart(v,part[y,2])
        return v
    }
    if (lengths[x]!=lengths[y]) fail("Incompatible shapes.")
    for (i=1;i<=lengths[x];i++) addpart(v,select_value(c,part[x,i],part[y,i]))
    return v
}
function equal_value(x,y,    i,s) {
    if (kind[x]!=kind[y]) fail("Incompatible results.")
    if (length(term[x])) return "(eq " scalar(x) " " scalar(y) ")"
    if (kind[x]=="option") {
        s=scalar(part[y,1])
        if (lengths[x]==1) return "(not " s ")"
        return "(and (eq " scalar(part[x,1]) " " s ") (or (not " s ") " equal_value(part[x,2],part[y,2]) "))"
    }
    if (lengths[x]!=lengths[y]) fail("Incompatible results.")
    s="true"
    for (i=1;i<=lengths[x];i++) s="(and " s " " equal_value(part[x,i],part[y,i]) ")"
    return s
}
# An invalid index or a failed callee predicate must fault, including
# when the expression's value is never subsequently used.
function demand(g,c) { if (c!="true") bind("u8","(if " c " 0 (div 1 0))",g) }
function call_value(p,f,g,    fn,b,args,i,j,contract,actuals) {
    fn=target[owner[f],item(p,2)]
    if (!fn || f>=32) fail("Unknown call.")
    contract=child[fn,5]
    args=child[contract,2]
    # A nested argument may use the very same next activation.
    for (i=2;i<=arity[args];i++) actuals[i]=expr(child[p,i+1],f,g)
    owner[f+1]=fn
    for (i=2;i<=arity[args];i++) {
        j=child[args,i]
        env[f+1,head(j)]=actuals[i]
    }
    demand(g,scalar(expr(child[child[contract,4],2],f+1,g)))
    b=child[fn,6]
    # product_side checks every callee's guarantee on its full domain.
    # The call site needs the admission check and the actual answer.
    return expr(child[b,arity[b]],f+1,g)
}
function expr(p,f,g,    op,a,b,c,d,x,y,z,v,i,k,n,h,t,m,j) {
    if (!p || ++steps>4096) fail("Expression limit.")
    if (!arity[p]) {
        k=atom[p]
        if (k=="true" || k=="false") return value("bool",k)
        if (k~/^[0-9]+$/) return value("u8",k)
        if (k=="none") return addpart(value("option"),value("bool","false"))
        if (!env[f,k]) fail("Unbound value.")
        return env[f,k]
    }
    op=head(p)
    a=child[p,2]
    b=child[p,3]
    c=child[p,4]
    if (op=="u8" || op=="u32") return value(op,render(p))
    if (op=="as") return expr(b,f,g)
    if (op=="convert") return bind(atom[a],"(convert " atom[a] " " scalar(expr(b,f,g)) ")",g)
    if (op=="call") return call_value(p,f,g)
    if (op=="let") {
        env[f,atom[a]]=expr(b,f,g)
        return expr(c,f,g)
    }
    if (op=="make") {
        v=value(atom[a])
        for (i=3;i<=arity[p];i++) addpart(v,expr(child[child[p,i],2],f,g))
        return v
    }
    if (op=="fill") {
        n=atom[b]+0
        if (n>64) fail("Array is too large.")
        x=expr(c,f,g)
        v=value("array")
        for (i=0;i<n;i++) addpart(v,x)
        return v
    }
    if (op=="loop") {
        t=child[child[b,2],2]
        if (head(t)=="u32" || head(t)=="u8") { n=item(t,2); k=head(t) }
        else { n=atom[t]; k="u8" }
        if (n!~/^[0-9]+$/ || n+0>64 || head(c)!="next") fail("Unsupported loop.")
        n+=0
        env[f,head(a)]=expr(child[a,2],f,g)
        for (i=0;i<n;i++) {
            env[f,head(b)]=value(k,"(" k " " i ")")
            env[f,head(a)]=expr(child[c,2],f,g)
        }
        return expr(child[child[p,5],2],f,g)
    }
    x=expr(a,f,g)
    if (op=="match") {
        if (head(b)=="none") { t=b; b=c; c=t }
        h=scalar(part[x,1])
        y=expr(child[c,2],f,path(g,"(not " h ")"))
        if (lengths[x]==1) return y
        env[f,item(child[b,1],2)]=part[x,2]
        z=expr(child[b,2],f,path(g,h))
        return select_value(h,z,y)
    }
    if (op=="some") return addpart(addpart(value("option"),value("bool","true")),x)
    if (op=="first" || op=="second") return part[x,op=="first"?1:2]
    if (op=="field") {
        i=position[kind[x],atom[b]]
        if (!i) fail("Unknown field.")
        return part[x,i]
    }
    if (op=="len") return value("u32","(u32 " (lengths[x]+0) ")")
    if (op=="if" || op=="and" || op=="or") {
        h=scalar(x)
        y=op=="or"?value("bool","true"):expr(b,f,path(g,h))
        z=op=="and"?value("bool","false"):expr(op=="if"?c:b,f,path(g,"(not " h ")"))
        if (mode=="replay" && op=="and") {
            condition[a]=h
            condition[b]=scalar(y)
        }
        return select_value(h,y,z)
    }
    if (op=="not" || op=="bnot") return bind(kind[x],"(" op " " scalar(x) ")",g,1)
    y=expr(b,f,g)
    if (op=="pair") return addpart(addpart(value("pair"),x),y)
    if (op=="put" || op=="at") {
        n=lengths[x]+0
        if (op=="put") z=expr(c,f,g)
        if (kind[x]!="array" || !n) fail("Unsupported empty array access.")
        h=scalar(y)
        # Resolve in-range constants after evaluating all operands.
        # An out-of-range literal still needs the guarded fault below.
        if (h~/^[0-9]+$/ || h~/^\(u(8|32) [0-9]+\)$/) {
            j=h
            sub(/^\(u(8|32) /,"",j)
            j+=1
            if (j<=n) {
                if (op=="at") return part[x,j]
                v=value("array")
                for (i=1;i<=n;i++) addpart(v,i==j?z:part[x,i])
                return v
            }
        }
        if (kind[y]=="u8") h="(convert u32 " h ")"
        demand(g,"(gt (u32 " n ") " h ")")
        v=op=="put"?value("array"):part[x,1]
        for (i=1;i<=n;i++) {
            t="(eq " h " (u32 " (i-1) "))"
            if (op=="put") addpart(v,select_value(t,z,part[x,i]))
            else if (i>1) v=select_value(t,part[x,i],v)
        }
        return v
    }
    if (op!~/^(eq|le|gt|add|sub|mul|div|rem|band|bor|bxor|shl|shr)$/) fail("Unsupported expression.")
    # On a second attempt, universally quantify equality tests between
    # original input words. The same two immutable leaves always give
    # the same answer, even across the body and the two guarantees.
    if (abstract && op=="eq" && x<=last_input && y<=last_input && x!=y && kind[x]~/^u(8|32)$/) {
        if (x>y) { t=x; x=y; y=t }
        if (!predicate[x,y]) predicate[x,y]=value("bool","e" ++predicates)
        return predicate[x,y]
    }
    t=op~/^(eq|le|gt|band|bor|bxor)$/
    if (t) g="true"
    k=op~/^(eq|le|gt)$/?"bool":kind[x]
    return bind(k,"(" op " " scalar(x) " " scalar(y) ")",g,t)
}

# A prospective result is another free input. On each admitted input the
# response encodes both membership in the guarantee and equality with the
# computed answer. Equality of these maps fixes even a multi-field answer.
# Zero is reserved for a violated guarantee. The scalar checker rejects
# faults anywhere in the strict bindings, including in the free guarantee.
function project(fn,    ctr,args,i,b,req,out,body,actual,test,allowed,same,s) {
    owner[1]=fn
    ctr=child[fn,5]
    args=child[ctr,2]
    for (i=2;i<=arity[args];i++) {
        b=child[args,i]
        interface=interface " " render(child[b,2])
        env[1,head(b)]=input(child[b,2])
    }
    out=child[child[ctr,3],2]
    interface=interface " -> " render(out)
    last_input=values
    source_width=inputs+0
    reading_result=1
    test=input(out)
    if (mode=="replay") { replay(fn,ctr,test); return }
    if (mode=="describe") { describe(ctr,args,test); return }
    if (abstract && (compare || item(child[ctr,4],2)!="true")) exit 1
    req=close_lets(scalar(expr(child[child[ctr,4],2],1,"true")))
    b=child[fn,6]
    body=expr(child[b,arity[b]],1,"true")
    env[1,"result"]=body
    actual=scalar(expr(child[child[ctr,5],2],1,"true"))
    env[1,"result"]=test
    allowed=scalar(expr(child[child[ctr,5],2],1,"true"))
    if (compare) {
        same=equal_value(body,test)
        s=close_lets("(if " actual " (if " same " 3 (if " allowed " 2 1)) 0)")
    } else {
        # A single check needs the free guarantee's definedness only.
        s=close_lets("(if " actual " 1 0)")
    }
    if (abstract) {
        if (!predicates) exit 1
        params=""
        for (i=1;i<=inputs;i++)
            if (s ~ ("(^|[ (])p" i "([ )]|$)")) params=params " (p" i " " parameter_kind[i] ")"
        for (i=1;i<=predicates;i++) params=params " (e" i " bool)"
    }
    print interface > signature
    print "(fn " id " (label projection) (export) (contract (in" params ") (out u8) (require " req ") (ensure (gt result 0))) (body " s "))"
}
END {
    if (failed) exit 1
    if (depth) fail("Incomplete source.")
    boolean=++nodes
    atom[boolean]="bool"
    for (i=1;i<=forms;i++) {
        p=roots[i]
        if (head(p)=="type") {
            r=shape[item(p,2)]=child[child[p,4],2]
            for (j=2;j<=arity[r];j++) position[item(p,2),head(child[r,j])]=j-1
        } else functions[item(p,2)]=p
    }
    for (key in functions) {
        p=functions[key]
        b=child[p,6]
        for (j=2;j<arity[b];j++)
            target[p,item(child[b,j],2)]=functions[item(child[b,j],3)]
    }
    if (!functions[id]) fail("Missing function.")
    if (mode) read_projection()
    project(functions[id])
}

# Elaboration for the process target. forms.awk reads the author's canonical
# records. Emit the ownership trace in evaluation order, alongside the ordinary
# Apace that the process compiler will type-check. No object is compiled until
# the native checker has accepted the complete trace.
FILENAME==ARGV[1] {
    trusted[$2]=$0
    # Keep the result types of I/O helpers, e.g. the array in (first arg).
    # Exclude the trusted forms from the user's ownership trace.
    parse($0)
    if (head(roots[forms])=="fn") output_type[$2]=child[child[child[roots[forms],5],3],2]
    forms--
    library_nodes=nodes
    name=substr($4,1,length($4)-1)
    if (name ~ /^(system|io_request|io_resize|io_store|io_fetch|io_peek|io_poke)$/ ||
        name ~ /^io_(buffer_|peek_with|poke_with)/) raw[$2]=name
    next
}
FILENAME==ARGV[2] {
    name=substr($4,1,length($4)-1)
    runtime[name]=$2
    hidden[$2]=1
    next
}
{
    if ($2 in trusted) {
        if (trusted[$2]!=$0 || seen[$2]++) fail("Modified or duplicated process library definition.")
        next
    }
    parse($0)
    if (depth) fail("Expected complete canonical records.")
}
function error_at(p,message) {
    fail(label[fn] " near " (arity[p]?head(p):atom[p]) ": " message)
}
function expect(p,n) {
    if (arity[p]!=n) error_at(p,"Expected " (n-1) " arguments.")
}
function event(op,x,y,p) {
    printf "%d %d %d\n",op,x,y > trace
    print label[fn] " near " (arity[p]?head(p):atom[p]) > locations
}
function invoke(name,args) {
    if (!(name in runtime)) fail("Missing runtime function " name ".")
    if (!imported[fn,name]++) imports[fn]=imports[fn] " (use " name " " runtime[name] ")"
    return "(call " name " " args ")"
}
function element(k) {
    if (k!="u8" && k!="u32" && k!="bool") fail("Expected u8, u32 or bool vector elements.")
    return k
}
function wide(k) { return k=="u32"?"true":"false" }
function mark(p,kind,k,id) { form[p]=kind; type_of[p]=k; owner[p]=id }
function inherit(p,q) {
    mark(p,form[q],type_of[q],owner[q])
    group[p]=group[q]
}
# A right-nested pair of successors is linear until it is unpacked. Each
# position retains the original allocation identity and element type.
function append_owner(p,id,k,    j) {
    j=++count_owner[p]
    if (j>16) error_at(p,"At most 16 vector owners can be returned together.")
    form[p]="owners"; group[p]=p
    origin[p,j]=id; element_of[p,j]=k
}
function same_group(a,b,    i) {
    a=group[a]; b=group[b]
    if (count_owner[a]!=count_owner[b]) return 0
    for (i=1;i<=count_owner[a];i++) if (origin[a,i]!=origin[b,i]) return 0
    return 1
}
function bind(p,kind,k,id,    name) {
    name=atom[p]
    if (name !~ /^[a-z_][a-z_0-9]*$/ || active[name]) error_at(p,"Expected a fresh binding.")
    active[name]=p
    mark(p,kind,k,id)
    if (kind=="vector" || kind=="slice") event(3,id,p,p)
}
function leave(p) {
    if (form[p]=="vector") event(10,owner[p],p,p)
    delete active[atom[p]]
}
function scalar(p,    s) {
    s=expression(p)
    if (form[p]) error_at(p,"An owner or a loan cannot be copied, projected or stored here.")
    return s
}
function index_arg(p,    s) {
    s=scalar(p)
    return s ~ /^[0-9]+$/ ? "(u32 " s ")" : "(convert u32 " s ")"
}
function encode(s,k) {
    if (k=="bool") return "(if " s " (u32 1) (u32 0))"
    if (k=="u8") return "(convert u32 (as u8 " s "))"
    return "(as u32 " s ")"
}
function read_binding(p,    b) {
    b=active[atom[p]]
    if (!form[b]) error_at(p,"Expected a collection binding.")
    if (form[b]!="loan") event(5,owner[b],b,p)
    return b
}
function consume(p,    s) {
    s=expression(p)
    if (form[p]!="vector") error_at(p,"Expected an owned vector.")
    return s
}
# Literal or saturated dynamic limits give a tighter upper bound. Unknown
# input is safe too, but may need a larger budget than the caller issued.
function ceiling(p,    q,a,b) {
    if (!arity[p]) {
        if (atom[p] ~ /^(0|[1-9][0-9]*)$/ && atom[p]+0<=4294967295) return atom[p]+0
        q=active[atom[p]]
        if (q in upper) return upper[q]
    }
    if (head(p)=="min" && arity[p]==3) {
        a=ceiling(child[p,2]); b=ceiling(child[p,3])
        return a<b?a:b
    }
    if (head(p)=="u32" && arity[p]==2 && item(p,2) ~ /^(0|[1-9][0-9]*)$/ && item(p,2)+0<=4294967295)
        return item(p,2)+0
    if ((head(p)=="len" || head(p)=="limit") && arity[p]==2) {
        if (arity[child[p,2]]) {
            q=child[p,2]
            track_array(q,q)
        } else q=active[item(p,2)]
        a=(form[q] && (owner[q] in capacity))?capacity[owner[q]]:4294967295
        if ((q in extent) && extent[q]<a) a=extent[q]
        if (head(p)=="len" && (("len:" q) in upper) && upper["len:" q]<a) a=upper["len:" q]
        return a
    }
    return 4294967295
}
# A scalar or a read-only length stays fixed throughout the guarded code.
# Do not carry a bound on a vector's current length through mutations.
function narrow(p,rhs,strict,    b,n) {
    if (head(p)=="len" && arity[p]==2) {
        b=active[item(p,2)]
        if (!sequence[b] && form[b]!="slice" && form[b]!="loan") return
        b="len:" b
    } else if (arity[p] || !(b=active[atom[p]]) || form[b]) return
    n=ceiling(rhs)
    if (strict && n>0) n--
    if ((b in upper) && upper[b]<=n) return
    saved_binding[++depth_bound]=b
    saved_bound[depth_bound]=(b in upper)?upper[b]:4294967295
    upper[b]=n
}
function assume(p,truth,    op,a,b) {
    op=head(p); a=child[p,2]; b=child[p,3]
    if (op=="not" && arity[p]==2) { assume(a,!truth); return }
    if (arity[p]!=3) return
    if ((truth && op=="and") || (!truth && op=="or")) {
        assume(a,truth); assume(b,truth)
    } else if (op=="le" || op=="gt") {
        if ((op=="le")==truth) narrow(a,b,0)
        else narrow(b,a,1)
    } else if (truth && op=="eq") {
        narrow(a,b,0); narrow(b,a,0)
    }
}
function restore_bounds(previous,    b) {
    while (depth_bound>previous) {
        b=saved_binding[depth_bound]
        upper[b]=saved_bound[depth_bound--]
    }
}
function blocks(k,limit,    unit) {
    unit=(k=="u32"?128:512)
    return int((limit+unit-1)/unit)
}
function construct(p,    n,k,s,b,init,a,src) {
    expect(p,3)
    n=child[p,3]
    if (head(p)=="edit") {
        a=child[p,2]; b=active[atom[a]]
        if (form[b]) k=type_of[b]
        else {
            track_array(a,a)
            if (!sequence[a]) error_at(p,"Expected an array, view, slice or loan. Use as to specify a computed array's type.")
            k=element(sequence[a])
            src=scalar(a)
        }
    } else k=element(item(p,2))
    s=index_arg(n)
    mark(p,"vector",k,p)
    capacity[p]=ceiling(n)
    event(2,p,blocks(k,capacity[p]),p)
    init=invoke("cv_empty",s)
    if (!a) return init
    if (form[b]) return invoke("cv_edited",append_sequence(p,init,a,k))
    return invoke("cv_edited",append_array(p,init,src,k,1))
}
function append_sequence(p,v,b,k,    r) {
    r=active[atom[b]]
    if (form[r]) {
        read_binding(b)
        if (type_of[r]!=k || form[r]=="vector") error_at(b,"Expected a slice or loan of the same element type.")
        return invoke("cv_extend",v " " atom[b] " " wide(k))
    }
    return append_array(p,v,scalar(b),k,0)
}
function append_array(p,v,array_arg,k,editing,    src,x,j,y,ok,grow,write,left,right) {
    # Keep both operands single-evaluation. Grow once for the whole array,
    # so the refusal branch cannot leave a partial append.
    src="cv_src" p; x="cv_old" p; j="cv_i" p; y="cv_new" p; ok="cv_ok" p
    grow=invoke("cv_grow",x " (len " src ") " wide(k))
    write=invoke("cv_write",y " (add (field " x " size) " j ") " encode("(at " src " " j ")",k) " " wide(k))
    left="(let " x " " v " "; right="(let " src " " array_arg " "
    return (editing?right left:left right) "(match " grow \
        " (none (pair " x " false)) ((some " y ") (pair " y " (loop (" ok " true) (" j \
        " (range (len " src "))) (next " write ") (finish " ok ")))))))"
}
function inspect(p,op,    a,b,k,s) {
    a=child[p,2]; b=read_binding(a); k=type_of[b]
    if (op=="len" || op=="limit") {
        expect(p,2)
        if (op=="limit" && form[b]!="vector") error_at(a,"Only a vector has a limit.")
        return "(field " atom[a] " " (op=="len"?"size":"limit") ")"
    }
    expect(p,3)
    if ((op=="load")!=(form[b]=="vector")) error_at(p,"Use load on a vector and at on a read-only sequence.")
    if (form[b]!="loan") event(15,owner[b],b,a)
    s=index_arg(child[p,3])
    if (form[b]!="loan") event(16,owner[b],b,a)
    s=invoke("cv_load",atom[a] " " s " " wide(k))
    return k=="bool"?"(gt " s " (u32 0))":(k=="u8"?"(convert u8 " s ")":s)
}
function mutation(p,op,    a,b,v,k,s,t) {
    expect(p,op=="store"?4:op=="freeze"?2:3)
    a=child[p,2]; b=child[p,3]
    v=consume(a); k=type_of[a]
    inherit(p,a)
    if (op=="freeze") { form[p]="slice"; return v }
    if (op=="discard") {
        event(6,owner[a],0,p)
        s=expression(b); inherit(p,b)
        return "(let cv_drop" p " " invoke("cv_release",v) " " s ")"
    }
    if (op=="truncate") return invoke("cv_truncate",v " " index_arg(b))
    if (op=="store") {
        s=index_arg(b); t=encode(scalar(child[p,4]),k)
        return invoke("cv_store",v " " s " " t " " wide(k))
    }
    form[p]="pair"
    if (op=="push") return invoke("cv_push",v " " encode(scalar(b),k) " " wide(k))
    return append_sequence(p,v,b,k)
}
# Track only shapes that help select a vector element type or bound a
# length. Compiler C still checks the declared shape and every projection.
function shape_of(p,    op,x) {
    if (!arity[p]) return atom[p] ~ /^@/ ? p : shape[active[atom[p]]]
    op=head(p); x=child[p,2]
    if (op=="make" || op=="as") return x
    if (op=="call") return output_type[target[fn,atom[x]]]
    if (op=="field") return member[atom[shape_of(x)],item(p,3)]
    if (op=="first" || op=="second") {
        x=shape_of(x)
        if (head(x)=="pair") return child[x,op=="first"?2:3]
    }
    if (op=="put" || op=="copy" || op=="fill_at") return shape_of(x)
    return p
}
function track_array(a,b,    x,n,op) {
    if (!arity[b] && (x=active[atom[b]])) {
        shape[a]=shape[x]
        if (sequence[x]) sequence[a]=sequence[x]
        if (x in extent) extent[a]=extent[x]
        return
    }
    op=head(b)
    if (op=="view" && arity[b]==4) {
        track_array(a,child[b,2])
        n=ceiling(child[b,4])
        if (!(a in extent) || n<extent[a]) extent[a]=n
        return
    }
    x=shape_of(b)
    shape[a]=x
    if (head(x)=="array" || head(x)=="fill" || head(x)=="view") {
        sequence[a]=item(x,2)
        if (item(x,3) ~ /^[0-9]+$/ && item(x,3)+0<=4294967295) extent[a]=item(x,3)+0
    }
}
# Copy a frozen slice or a live loan back to fixed storage. Constructing
# the destination view checks the full range before the first read. A
# loop carries the fixed result, so no temporary vector is needed.
function copy_slice(p,    dst,start,src,b,k,pos,span,j,x,load) {
    expect(p,4)
    dst=child[p,2]; src=child[p,4]
    if (arity[dst] || form[active[atom[dst]]]) error_at(dst,"Copy into a named fixed array.")
    start=index_arg(child[p,3])
    b=read_binding(src); k=type_of[b]
    if (form[b]=="vector") error_at(src,"Borrow or freeze the vector before copying.")
    if (k=="bool") error_at(src,"Fixed arrays hold bytes or words.")
    pos="cv_pos" p; span="cv_span" p; j="cv_i" p; x="cv_out" p
    load=invoke("cv_load",atom[src] " " j " " wide(k))
    if (k=="u8") load="(convert u8 " load ")"
    return "(let " pos " " start " (let " span " (view " atom[dst] " " pos " (field " atom[src] " size)) " \
        "(loop (" x " " atom[dst] ") (" j " (range (len " span "))) " \
        "(next (put " x " (add " pos " " j ") " load ")) (finish " x "))))"
}
function let_expr(p,    a,b,c,s,t,k,tmp) {
    expect(p,4)
    a=child[p,2]; b=child[p,3]; c=child[p,4]
    s=expression(b); k=form[b]
    if (k=="owners") error_at(b,"Use unpack to bind all returned vectors.")
    if (k=="pair") error_at(b,"Use unpack to bind both the successor and its success flag.")
    if (!k) {
        track_array(a,b)
        upper[a]=ceiling(b)
    }
    bind(a,k,type_of[b],owner[b])
    t=expression(c); inherit(p,c)
    if (k=="slice" && !(form[c]=="slice" && owner[c]==owner[b])) {
        tmp="cv_value" p
        event(4,owner[b],a,a); event(6,owner[b],0,a)
        t="(let " tmp " " t " (let cv_drop" p " " invoke("cv_release",atom[a]) " " tmp "))"
    }
    leave(a)
    return "(let " atom[a] " " s " " t ")"
}
function unpack(p,    names,init,c,s,t,tmp,g,n,i,b,path,open,close_lets) {
    expect(p,4)
    names=child[p,2]; init=child[p,3]; c=child[p,4]
    s=expression(init)
    g=group[init]
    if (form[init]=="owners") n=count_owner[g]
    else if (form[init]=="pair") n=2
    else error_at(init,"Expected vector successors or a vector and a success flag.")
    if (arity[names]!=n) error_at(names,"Bind exactly " n " results in unpack.")
    tmp="cv_pair" p
    open="(let " tmp " " s " "; close_lets=")"; path=tmp
    for (i=1;i<=n;i++) {
        b=child[names,i]
        if (g) bind(b,"vector",element_of[g,i],origin[g,i])
        else if (i==1) bind(b,"vector",type_of[init],owner[init])
        else bind(b,"","",0)
        open=open "(let " atom[b] " " (i<n?"(first " path ")":path) " "
        path="(second " path ")"
        close_lets=close_lets ")"
    }
    t=expression(c); inherit(p,c)
    for (i=n;i>0;i--) leave(child[names,i])
    return open t close_lets
}
function loan(p,    args,a,b,src,s,count,c,t) {
    expect(p,3); args=child[p,2]; expect(args,4)
    a=child[args,1]; b=child[args,2]; src=read_binding(b)
    if (form[src]!="vector") error_at(b,"Borrow from an owned vector.")
    event(15,owner[src],src,b)
    s=index_arg(child[args,3]); count=index_arg(child[args,4])
    bind(a,"loan",type_of[src],owner[src])
    c=child[p,3]; t=expression(c); inherit(p,c)
    leave(a); event(16,owner[src],src,b)
    return "(let " atom[a] " " invoke("cv_borrow",atom[b] " " s " " count) " " t ")"
}
function agree(p,a,b) {
    if (form[a]!=form[b] || (form[a] && (owner[a]!=owner[b] || type_of[a]!=type_of[b])))
        error_at(p,"Branches must return the same owner and type.")
    if (form[a]=="owners" && !same_group(a,b)) error_at(p,"Branches must return the same owners in order.")
    inherit(p,a)
}
function arm(p,    pattern,b,s) {
    expect(p,2)
    pattern=child[p,1]
    if (arity[pattern]) {
        if (head(pattern)!="some") error_at(pattern,"Expected an option pattern.")
        expect(pattern,2); b=child[pattern,2]; bind(b,"","",0)
    }
    s=expression(child[p,2]); inherit(p,child[p,2])
    if (b) leave(b)
    return "(" render(pattern) " " s ")"
}
function branch(p,op,    a,b,c,cond,s,t,prior) {
    expect(p,op=="and" || op=="or"?3:4)
    a=child[p,2]; b=child[p,3]; c=child[p,4]
    cond=scalar(a)
    event(7,0,0,p)
    prior=depth_bound
    if (!c) {
        assume(a,op=="and")
        s=scalar(b)
        restore_bounds(prior)
        event(8,0,0,p); event(9,0,0,p)
        return "(" op " " cond " " s ")"
    }
    if (op=="if") assume(a,1)
    s=op=="match"?arm(b):expression(b)
    restore_bounds(prior)
    event(8,0,0,p)
    if (op=="if") assume(a,0)
    t=op=="match"?arm(c):expression(c)
    restore_bounds(prior)
    event(9,0,0,p)
    agree(p,b,c)
    return "(" op " " cond " " s " " t ")"
}
function loop_expr(p,    st,b,range_node,idx,init,start,n,step,finish,body,result,prior) {
    expect(p,5)
    st=child[p,2]; range_node=child[p,3]; expect(st,2); expect(range_node,2)
    b=child[st,1]; init=child[st,2]; idx=child[range_node,1]
    start=expression(init)
    if (form[init] && form[init]!="vector") error_at(init,"A loop carries one vector or ordinary data.")
    n=scalar(child[range_node,2])
    prior=loop_id; loop_id=p; loop_binding[p]=b
    bind(b,form[init],type_of[init],owner[init]); bind(idx,"","",0)
    step=child[p,4]; finish=child[p,5]
    event(13,0,0,p)
    body=scalar(step)
    event(14,0,0,p)
    leave(idx)
    expect(finish,2)
    if (head(finish)!="finish") error_at(finish,"Missing loop finish.")
    # stop skips finish. Both exits must leave the same outer owners live,
    # even when the loop itself carries only ordinary data.
    if (has_stop[p]) event(13,0,0,finish)
    result=expression(child[finish,2]); inherit(p,child[finish,2])
    if (has_stop[p]) {
        if (form[p]!=form[init] || (form[p] && owner[p]!=owner[init]))
            error_at(p,"An early exit and finish must return the same owner.")
        if (form[p]) event(3,owner[p],b,finish)
        event(14,0,0,finish)
        if (form[p]) event(4,owner[p],b,finish)
    }
    leave(b); loop_id=prior
    return "(loop (" atom[b] " " start ") (" atom[idx] " " n ") " body " (finish " result "))"
}
function exit_step(p,op,    b,s,a) {
    if (!loop_id) error_at(p,"Expected a loop.")
    expect(p,2)
    b=loop_binding[loop_id]; a=child[p,2]
    s=expression(a)
    if (form[b]!=form[a] || (form[b] && owner[b]!=owner[a])) error_at(a,"The step must return the loop's original owner.")
    if (form[b]) event(3,owner[b],b,p)
    if (op=="stop") has_stop[loop_id]=1
    return "(" op " " s ")"
}
function call_expr(p,    alias,id,i,a,t,s,v,k) {
    alias=item(p,2); id=target[fn,alias]
    if (!id) error_at(p,"Unbound function " alias ".")
    if ((id in functions) && arity[p]!=arguments[id]+2) error_at(p,"Wrong number of arguments for " alias ".")
    s="(call " alias
    for (i=3;i<=arity[p];i++) {
        a=child[p,i]
        if (reader[id,i-2]) {
            v=read_binding(a)
            if (form[v]=="vector" || type_of[v]!=reader[id,i-2]) error_at(a,"Expected a matching slice or loan.")
            t=atom[a]
        } else if (param[id,i-2]) {
            t=consume(a)
            if (type_of[a]!=param[id,i-2]) error_at(a,"Wrong vector element type.")
            if (returns[id]=="owners") append_owner(p,owner[a],type_of[a])
            else mark(p,returns[id],type_of[a],owner[a])
        } else t=scalar(a)
        s=s " " t
    }
    if (id in functions) event(12,number[id],0,p)
    if (returns[id]=="slice") {
        k=frozen[id]
        mark(p,"slice",k,p)
        capacity[p]=result_limit[id]
        event(2,p,blocks(k,capacity[p]),p)
    }
    return s ")"
}
function expression(p,    op,a,b,s,t,i,q,d) {
    if (!arity[p]) {
        d=active[atom[p]]
        if (form[d]) {
            if (form[d]=="loan") error_at(p,"Read-only sequence cannot escape its scope.")
            event(4,owner[d],d,p); inherit(p,d)
        }
        return atom[p]
    }
    op=head(p); a=child[p,2]; b=child[p,3]
    if (op=="vector" || op=="edit") return construct(p)
    if (op=="copy" && form[active[item(p,4)]]) return copy_slice(p)
    if (op=="load" || op=="limit" || ((op=="len" || op=="at") && form[active[atom[a]]]))
        return inspect(p,op)
    if (op=="push" || op=="store" || op=="truncate" || op=="discard" || op=="freeze" || op=="extend")
        return mutation(p,op)
    if (op=="min") {
        expect(p,3); s=index_arg(a); t=index_arg(b)
        return invoke("cv_min",s " " t)
    }
    if (op=="let") return let_expr(p)
    if (op=="unpack") return unpack(p)
    if (op=="borrow") return loan(p)
    if (op=="loop") return loop_expr(p)
    if (op=="if" || op=="match" || op=="and" || op=="or") return branch(p,op)
    if (op=="next" || op=="stop") return exit_step(p,op)
    if (op=="call") return call_expr(p)
    if (op=="pair") {
        expect(p,3); s=expression(a)
        if (!form[a]) t=scalar(b)
        else {
            if (form[a]!="vector") error_at(p,"Expected an owned vector in the first position.")
            t=expression(b)
            if (form[b]=="vector" || form[b]=="owners") {
                append_owner(p,owner[a],type_of[a])
                if (form[b]=="vector") append_owner(p,owner[b],type_of[b])
                else for (i=1;i<=count_owner[group[b]];i++)
                    append_owner(p,origin[group[b],i],element_of[group[b],i])
            } else {
                if (form[b]) error_at(p,"Expected another owner or a boolean success flag.")
                mark(p,"pair",type_of[a],owner[a])
                t="(as bool " t ")"
            }
        }
        return "(pair " s " " t ")"
    }
    if (op=="make") {
        s="(make " atom[a]
        for (i=3;i<=arity[p];i++) {
            q=child[p,i]; expect(q,2)
            t=scalar(child[q,2]); s=s " (" head(q) " " t ")"
        }
        return s ")"
    }
    if (op=="field") {
        expect(p,3); s=scalar(a)
        return "(field " s " " atom[b] ")"
    }
    # The existing type checker handles the remaining ordinary expressions.
    s="(" op
    for (i=2;i<=arity[p];i++) {
        q=child[p,i]
        if (i==2 && (op=="as" || op=="fill" || op=="convert")) t=render(q)
        else t=scalar(q)
        s=s " " t
    }
    return s ")"
}
# Only expose a vector result's length or limit through a projection.
function owner_result(p,n) {
    if (n==1) return atom[p]=="result"
    if (arity[p]!=2) return 0
    if (head(p)=="first") {
        p=child[p,2]
        while (n>2 && head(p)=="second" && arity[p]==2) { p=child[p,2]; n-- }
        return atom[p]=="result"
    }
    while (n>1 && head(p)=="second" && arity[p]==2) { p=child[p,2]; n-- }
    return n==1 && atom[p]=="result"
}
function contract_expr(p,    i,s,op,name,x) {
    if (!arity[p]) {
        if (form[active[atom[p]]] || (atom[p]=="result" && returns[fn]))
            error_at(p,"Read a vector's length or limit in a contract.")
        return atom[p]
    }
    op=head(p)
    if (op=="len" || op=="limit") {
        x=child[p,2]; name=atom[x]
        if (op=="limit" && (form[active[name]]=="loan" || (name=="result" && returns[fn]=="slice")))
            error_at(p,"Only a vector has a limit.")
        if (form[active[name]] || (name=="result" && (returns[fn]=="vector" || returns[fn]=="slice")) ||
                (returns[fn]=="owners" && owner_result(x,inputs[fn])) ||
                (returns[fn]=="pair" && render(x)=="(first result)")) {
            expect(p,2)
            return "(field " render(x) " " (op=="len"?"size":"limit") ")"
        }
    }
    if (returns[fn]=="pair" && render(p)=="(second result)") return render(p)
    if (op=="field") {
        expect(p,3)
        return "(field " contract_expr(child[p,2]) " " item(p,3) ")"
    }
    s="(" op
    for (i=2;i<=arity[p];i++) s=s " " contract_expr(child[p,i])
    return s ")"
}
function signature(id,    p,c,ins,out,i,d,x,k,v,name,ret,use,body,alias,part) {
    fn=id; p=functions[id]
    expect(p,6); c=child[p,5]; expect(c,5)
    ins=child[c,2]; out=child[c,3]; ret=child[out,2]
    if (head(c)!="contract" || head(ins)!="in" || head(out)!="out") error_at(c,"Expected a contract.")
    expect(out,2)
    arguments[id]=arity[ins]-1
    output_type[id]=ret
    for (i=2;i<=arity[ins];i++) {
        d=child[ins,i]; expect(d,2); x=child[d,2]
        if (head(x)=="vector") {
            expect(x,2)
            if (arity[child[p,4]]!=1) error_at(x,"Only a private helper can take vectors.")
            v=child[d,1]; input_owner[id,++inputs[id]]=v
            param[id,i-1]=element(item(x,2))
        } else if (head(x)=="slice") {
            expect(x,2)
            if (arity[child[p,4]]!=1) error_at(x,"Only a private helper can take slices.")
            reader[id,i-1]=element(item(x,2))
        }
    }
    if (inputs[id]>1) {
        returns[id]="owners"
        result_type[id]=runtime["cv_owner"]
        for (i=1;i<=inputs[id];i++) {
            if (i<inputs[id]) {
                if (head(ret)!="pair" || arity[ret]!=3) error_at(out,"Return one successor per vector parameter.")
                part=child[ret,2]; ret=child[ret,3]
                result_type[id]="(pair " runtime["cv_owner"] " " result_type[id] ")"
            } else part=ret
            if (head(part)!="same" || arity[part]!=2 || item(part,2)!=atom[input_owner[id,i]])
                error_at(part,"Return each vector with same in parameter order.")
        }
    } else if (v) {
        returns[id]="vector"
        if (head(ret)=="pair") {
            expect(ret,3)
            if (item(ret,3)!="bool") error_at(ret,"Expected a boolean success flag.")
            returns[id]="pair"; ret=child[ret,2]
        }
        if (head(ret)!="same" || arity[ret]!=2 || item(ret,2)!=atom[v])
            error_at(out,"A helper must return (same " atom[v] ") exactly once.")
    } else if (head(ret)=="slice") {
        expect(ret,2)
        if (arity[child[p,4]]!=1) error_at(ret,"Only a private helper can return a slice.")
        returns[id]="slice"; frozen[id]=element(item(ret,2))
    }
    body=child[p,6]
    if (head(body)!="body" || arity[body]<2) error_at(body,"Expected a body.")
    for (i=2;i<arity[body];i++) {
        use=child[body,i]; expect(use,3)
        alias=item(use,2); name=item(use,3)
        if (head(use)!="use" || !alias || target[id,alias]) error_at(use,"Invalid or duplicate use.")
        if (name in raw) error_at(use,"Raw scratch calls are unavailable in a budgeted program.")
        target[id,alias]=name
    }
}
function compile_fn(id,    p,c,ins,body,i,d,x,k,v,intext,outtext,pre,post,s,b) {
    if (done[id]) return
    if (pending[id]) fail("Cycle in vector program at " label[id] ".")
    pending[id]=1
    p=functions[id]; c=child[p,5]; body=child[p,6]
    for (i=2;i<arity[body];i++) {
        d=item(child[body,i],3)
        if (d in functions) compile_fn(d)
    }
    fn=id
    event(1,number[id],0,p)
    ins=child[c,2]; v=input_owner[id,1]
    intext="(in"
    for (i=2;i<=arity[ins];i++) {
        d=child[ins,i]; b=child[d,1]; x=child[d,2]
        if (reader[id,i-1] || param[id,i-1]) {
            if (reader[id,i-1]) bind(b,"loan",reader[id,i-1],b)
            else { event(2,b,0,b); bind(b,"vector",param[id,i-1],b) }
            intext=intext " (" atom[b] " " runtime["cv_owner"] ")"
        } else {
            bind(b,"","",0)
            track_array(b,x)
            intext=intext " " render(d)
        }
    }
    if (returns[id]=="owners") outtext="(out " result_type[id] ")"
    else if (returns[id]=="pair") outtext="(out (pair " runtime["cv_owner"] " bool))"
    else if (returns[id]) outtext="(out " runtime["cv_owner"] ")"
    else outtext=render(child[c,3])
    pre=contract_expr(child[c,4]); post=contract_expr(child[c,5])
    # A failed precondition stops execution before the body.
    if (head(child[c,4])=="require") assume(child[child[c,4],2],1)
    x=child[body,arity[body]]
    s=expression(x)
    restore_bounds(0)
    if (returns[id]=="owners") {
        if (form[x]!="owners" || count_owner[group[x]]!=inputs[id])
            error_at(x,"Return one successor per vector parameter.")
        for (i=1;i<=inputs[id];i++) {
            if (origin[group[x],i]!=input_owner[id,i]) error_at(x,"Return the original owners in parameter order.")
            event(6,input_owner[id,i],0,x)
        }
    } else if (v) {
        if (form[x]!=returns[id] || owner[x]!=v) error_at(x,"The returned vector must be the original input owner.")
        event(6,v,0,x)
    } else if (returns[id]=="slice") {
        if (form[x]!="slice" || type_of[x]!=frozen[id] || !(owner[x] in capacity))
            error_at(x,"Return a freshly frozen sequence of the declared element type.")
        result_limit[id]=capacity[owner[x]]
        event(6,owner[x],0,x)
    } else if (form[x]) error_at(x,"A collection cannot escape a function without (same input).")
    for (i=2;i<=arity[ins];i++) leave(child[child[ins,i],1])
    event(11,number[id],0,p)
    d="(fn " id " " render(child[p,3]) " " render(child[p,4]) " (contract " intext ") " outtext " " pre " " post ") (body"
    for (i=2;i<arity[body];i++) d=d " " render(child[body,i])
    print d imports[id] " " s "))"
    pending[id]=0; done[id]=1
}
END {
    if (failed) exit 1
    if (!forms || render(roots[1])!="(apace 0)") fail("Expected one Apace program.")
    for (i=library_nodes+1;i<=nodes;i++)
        if (atom[i] ~ /^cv_/ || (atom[i] in hidden)) fail("The cv_ namespace and collection runtime IDs are private.")
    for (i=2;i<=forms;i++) {
        p=roots[i]; id=item(p,2)
        if (head(p)=="type") {
            record=child[child[p,4],2]
            for (j=2;j<=arity[record];j++) {
                field=child[record,j]
                member[id,head(field)]=child[field,2]
            }
            print render(p)
            continue
        }
        if (head(p)!="fn" || id in functions) fail("Expected unique function IDs.")
        functions[id]=p; number[id]=++count; label[id]=item(child[p,3],2)
    }
    if (!count || count>1024) fail("Expected 1 to 1024 functions.")
    for (i=2;i<=forms;i++) if (head(roots[i])=="fn") signature(item(roots[i],2))
    fn=""; label[fn]="budget"
    event(0,int(budget/512),0,roots[1])
    for (i=2;i<=forms;i++) if (head(roots[i])=="fn") compile_fn(item(roots[i],2))
}

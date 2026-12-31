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
    if (name ~ /^(system|io_request|io_resize|io_store|io_fetch|io_peek|io_poke|io_copy_words)$/ ||
        name ~ /^io_(buffer_|peek_with|poke_with)/) raw[$2]=name
    next
}
FILENAME==ARGV[2] {
    name=substr($4,1,length($4)-1)
    runtime[name]=$2
    hidden[$2]=1
    next
}
# The source is canonical on each pass, so the field nodes are stable.
FILENAME==ARGV[3] {
    if ($1 ~ /^t/) table_bound[substr($1,2)+0]=$2+0
    else field_limit[$1]=$2+0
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
    return "(call " name (args==""?"":" " args) ")"
}
# Owned records and vectors of those records have distinct linear types.
# Only collection type positions may name a linear element.
function element(x,    k,key) {
    k=atom[x]
    if (record_layout[k]) {
        type_position[x]=1
        key="rows:" k
        row_id[key]=k
        stride[key]=row_words(k)+1
        if (stride[key]>4294967295) fail("Record and directory exceed the word index range.")
        return key
    }
    return ordinary_element(k)
}
function ordinary_element(k) {
    if (record_layout[k]) fail("An owned record cannot be a fixed array element.")
    if (record_shape[k]) row_words(k)
    else if (k!="u8" && k!="u32" && k!="bool") fail("Expected u8, u32, bool or a record element.")
    return k
}
function wide(k) { return (k=="u32" || stride[k])?"true":"false" }
function mark(p,kind,k,id) { form[p]=kind; type_of[p]=k; owner[p]=id }
function inherit(p,q) {
    mark(p,form[q],type_of[q],owner[q])
    group[p]=group[q]
}
# A right-nested pair of successors is linear until it is unpacked. Each
# position retains the original allocation identity and element type.
function append_owner(p,id,k,    j) {
    j=++count_owner[p]
    if (j>16) error_at(p,"At most 16 owners can be returned together.")
    form[p]="owners"; group[p]=p
    origin[p,j]=id; element_of[p,j]=k
}
function same_group(a,b,    i) {
    a=group[a]; b=group[b]
    if (count_owner[a]!=count_owner[b]) return 0
    for (i=1;i<=count_owner[a];i++)
        if (element_of[a,i]!=element_of[b,i] || !same_owner(element_of[a,i],origin[a,i],origin[b,i])) return 0
    return 1
}
function bind(p,kind,k,id,    name) {
    name=atom[p]
    if (name !~ /^[a-z_][a-z_0-9]*$/ || active[name]) error_at(p,"Expected a fresh binding.")
    active[name]=p
    mark(p,kind,k,id)
    if (record_ref(p)) shape[p]=record_type[k]
    if (kind=="slice" && loop_id) local_slice[loop_id,++slice_count[loop_id]]=p
    if (linear(p) || kind=="slice") transfer(3,k,id,p,p)
}
function leave(p) {
    if (linear(p) || form[p]=="slice") transfer(10,type_of[p],owner[p],p,p)
    if (form[p]=="slice" && loop_id) slice_count[loop_id]--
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
    b=reference(p)
    if (!form[b] || record_ref(b)) error_at(p,"Expected a collection binding or field.")
    if (form[b]!="loan") event(5,owner[b],binding_of(b),p)
    return b
}
function consume(p,    s) {
    s=expression(p)
    if (!linear(p)) error_at(p,"Expected an owned vector or record.")
    return s
}
# Literal or saturated dynamic limits give a tighter upper bound. Unknown
# input is safe too, but may need a larger budget than the caller issued.
function length_key(b) { return form[b]=="slice" ? "slice:" owner[b] : "len:" b }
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
        q=reference(child[p,2])
        if (!q && arity[child[p,2]]) {
            q=child[p,2]
            track_array(q,q)
        }
        a=(form[q] && (owner[q] in capacity))?capacity[owner[q]]:4294967295
        if ((q in extent) && extent[q]<a) a=extent[q]
        b=length_key(q)
        if (head(p)=="len" && (b in upper) && upper[b]<a) a=upper[b]
        return a
    }
    return 4294967295
}
# A scalar or a read-only length stays fixed throughout the guarded code.
# Do not carry a bound on a vector's current length through mutations.
function narrow(p,rhs,strict,    b,n) {
    if (head(p)=="len" && arity[p]==2) {
        b=reference(child[p,2])
        if (!sequence[b] && form[b]!="slice" && form[b]!="loan") return
        b=length_key(b)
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
function max_words(k,limit) {
    if (limit>int(4294967295/stride[k]))
        fail("Record vector limit exceeds the word index range. Bound its length with min or a guard.")
    return limit*stride[k]
}
function blocks(k,limit,    unit) {
    if (stride[k]) limit=max_words(k,limit)
    unit=(k=="u32" || stride[k])?128:512
    return int((limit+unit-1)/unit)
}
function construct(p,    n,k,s,b,init,a,src) {
    expect(p,3)
    n=child[p,3]
    if (head(p)=="edit") {
        a=child[p,2]; b=reference(a)
        if (form[b]) k=type_of[b]
        else {
            track_array(a,a)
            if (!sequence[a]) error_at(p,"Expected an array, view, slice or loan. Use as to specify a computed array's type.")
            k=ordinary_element(sequence[a])
            src=scalar(a)
        }
    } else k=element(child[p,2])
    s=index_arg(n)
    mark(p,"vector",k,p)
    capacity[p]=ceiling(n)
    birth[p]=loop_id
    if (row_id[k]) {
        table_max[p]=max_words(k,capacity[p])
        if (!(p in table_bound)) table_bound[p]=table_max[p]
        event(2,p,blocks("u32",table_bound[p]),p)
        init=invoke("cv_table",s " (u32 " sprintf("%.0f",table_bound[p]) ")")
    } else {
        event(2,p,blocks(k,capacity[p]),p)
        init=invoke("cv_empty",scaled(k,s))
    }
    if (!a) return init
    if (form[b]) return invoke("cv_edited",append_sequence(p,init,a,k))
    charge(p,(a in extent)?extent[a]:capacity[p])
    return invoke("cv_edited",append_array(p,init,src,k,1))
}
function append_sequence(p,v,b,k,    r,n,o) {
    r=reference(b)
    if (form[r]) {
        read_binding(b)
        if (type_of[r]!=k || form[r]=="vector") error_at(b,"Expected a slice or loan of the same element type.")
        o=owner[r]
        n=(o in capacity)?capacity[o]:4294967295
        if ((r in extent) && extent[r]<n) n=extent[r]
        if (row_id[k]) n*=stride[k]
        # A live vector loan may see writes from an earlier iteration.
        if (form[r]=="slice" && (o in birth) && written[o]<n) n=written[o]
        charge(owner[p],n)
        if (row_id[k]) return invoke("cv_append_rows",v " " render(b))
        return invoke("cv_extend",v " " render(b) " " wide(k))
    }
    track_array(b,b)
    charge(owner[p],(b in extent)?extent[b]:4294967295)
    return append_array(p,v,scalar(b),k,0)
}
function append_array(p,v,array_arg,k,editing,    src,x,j,y,ok,grow,write,left,right) {
    # Keep both operands single-evaluation. Grow once for the whole array,
    # so the refusal branch cannot leave a partial append.
    if (row_id[k]) error_at(p,"Append owned rows with push or extend from a matching slice.")
    src="cv_src" p; x="cv_old" p; j="cv_i" p; y="cv_new" p; ok="cv_ok" p
    grow=invoke("cv_grow",x " " scaled(k,"(len " src ")") " " wide(k))
    if (stride[k])
        write=row_call("write",k,y,"(add (field " x " size) " scaled(k,j) ")","(at " src " " j ")")
    else write=invoke("cv_write",y " (add (field " x " size) " j ") " encode("(at " src " " j ")",k) " " wide(k))
    left="(let " x " " v " "; right="(let " src " " array_arg " "
    return (editing?right left:left right) "(match " grow \
        " (none (pair " x " false)) ((some " y ") (pair " y " (loop (" ok " true) (" j \
        " (range (len " src "))) (next " write ") (finish " ok ")))))))"
}
function inspect(p,op,    a,b,k,s) {
    a=child[p,2]; b=read_binding(a); k=type_of[b]
    if (op=="len" || op=="limit") {
        expect(p,2)
        if (op=="limit" && form[b]!="vector" && !lent_vector[b]) error_at(a,"Only a vector has a limit.")
        return count_of(k,"(field " render(a) " " (op=="len"?"size":"limit") ")")
    }
    expect(p,3)
    if (!lent_vector[b] && (op=="load")!=(form[b]=="vector")) error_at(p,"Use load on a vector and at on a read-only sequence.")
    if (form[b]!="loan") event(15,owner[b],binding_of(b),a)
    s=index_arg(child[p,3])
    if (form[b]!="loan") event(16,owner[b],binding_of(b),a)
    if (row_id[k]) {
        mark(p,"record",row_id[k],p)
        new_record(p,row_id[k],"row")
        return row_call("read",row_id[k],render(a),scaled(k,s),"")
    }
    if (stride[k]) return row_call("read",k,render(a),scaled(k,s),"")
    s=invoke("cv_load",render(a) " " s " " wide(k))
    return k=="bool"?"(gt " s " (u32 0))":(k=="u8"?"(convert u8 " s ")":s)
}
function mutation(p,op,    a,b,v,k,s,t) {
    expect(p,op=="store"?4:op=="freeze"?2:3)
    a=child[p,2]; b=child[p,3]
    v=expression(a); k=type_of[a]
    if (op=="discard" && form[a]=="record") return discard_record(p,a,v,b)
    if (form[a]!="vector") error_at(a,"Expected an owned vector.")
    inherit(p,a)
    if (op=="freeze") { form[p]="slice"; return v }
    if (op=="discard") {
        event(6,owner[a],0,p)
        s=expression(b); inherit(p,b)
        return "(let cv_drop" p " " invoke("cv_release",v) " " s ")"
    }
    if (op=="truncate") return invoke("cv_truncate",v " " scaled(k,index_arg(b)))
    if (op=="store") {
        s=index_arg(b)
        if (stride[k]) return write_row(p,k,v,s,child[p,4])
        t=scalar(child[p,4])
        t=encode(t,k)
        return invoke("cv_store",v " " s " " t " " wide(k))
    }
    form[p]="pair"
    if (op=="push" && !row_id[k]) charge(owner[p],1)
    if (op=="push" && stride[k]) return write_row(p,k,v,"",b)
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
# Validate the entire destination range, including empty transfers. The
# native view operation supports scalar arrays. Check record arrays with
# the equivalent precondition before entering the copy loop.
function copy_slice(p,    dst,start,src,b,k,pos,span,j,x,load,n,check,count) {
    expect(p,4)
    dst=child[p,2]; src=child[p,4]
    if (arity[dst] || form[active[atom[dst]]]) error_at(dst,"Copy into a named fixed array.")
    start=index_arg(child[p,3])
    b=read_binding(src); k=type_of[b]
    if (form[b]=="vector") error_at(src,"Borrow or freeze the vector before copying.")
    if (row_id[k]) error_at(src,"Owned rows cannot be copied into a fixed array.")
    if (k=="bool") error_at(src,"Fixed arrays hold bytes, words or records.")
    pos="cv_pos" p; span="cv_span" p; j="cv_i" p; x="cv_out" p
    n=count_of(k,"(field " render(src) " size)")
    if (stride[k]) {
        check=invoke("cv_copy_count","(len " atom[dst] ") " pos " " n)
        count=span
        load=row_call("read",k,render(src),scaled(k,j),"")
    } else {
        check="(view " atom[dst] " " pos " " n ")"
        count="(len " span ")"
        load=invoke("cv_load",render(src) " " j " " wide(k))
        if (k=="u8") load="(convert u8 " load ")"
    }
    return "(let " pos " " start " (let " span " " check " " \
        "(loop (" x " " atom[dst] ") (" j " (range " count ")) " \
        "(next (put " x " (add " pos " " j ") " load ")) (finish " x "))))"
}
# Frozen bindings release their allocation unless ownership was transferred.
# leave still checks every path, including early exits and empty loops.
function release_after(a,t,site,    tmp) {
    tmp="cv_value" site "_" a
    return "(let " tmp " " t " (let cv_drop" site "_" a " " invoke("cv_release",atom[a]) " " tmp "))"
}
function close_binding(a,t) {
    if (form[a]=="slice" && !moved[a]) {
        event(4,owner[a],a,a); event(6,owner[a],0,a)
        if (!released_at_step[a]) t=release_after(a,t,a)
    }
    leave(a)
    return t
}
function let_expr(p,    a,b,c,s,t,k) {
    expect(p,4)
    a=child[p,2]; b=child[p,3]; c=child[p,4]
    s=expression(b); k=form[b]
    if (k=="owners") error_at(b,"Use unpack to bind all returned owners.")
    if (k=="pair") error_at(b,"Use unpack to bind both the successor and its success flag.")
    if (!k) {
        track_array(a,b)
        upper[a]=ceiling(b)
    }
    bind(a,k,type_of[b],owner[b])
    t=expression(c); inherit(p,c)
    t=close_binding(a,t)
    return "(let " atom[a] " " s " " t ")"
}
function unpack(p,    names,init,c,s,t,tmp,g,n,i,b,path,open,close_lets) {
    expect(p,4)
    names=child[p,2]; init=child[p,3]; c=child[p,4]
    s=expression(init)
    if (form[init]=="record") return unpack_record(p,init,s)
    g=group[init]
    if (form[init]=="owners") n=count_owner[g]
    else if (form[init]=="pair") n=2
    else error_at(init,"Expected an owned record, multiple owners or an owner and a success flag.")
    if (arity[names]!=n) error_at(names,"Bind exactly " n " results in unpack.")
    tmp="cv_pair" p
    open="(let " tmp " " s " "; close_lets=")"; path=tmp
    for (i=1;i<=n;i++) {
        b=child[names,i]
        if (g) bind(b,owner_kind(element_of[g,i]),element_of[g,i],origin[g,i])
        else if (i==1) bind(b,owner_kind(type_of[init]),type_of[init],owner[init])
        else bind(b,"","",0)
        open=open "(let " atom[b] " " (i<n?"(first " path ")":path) " "
        path="(second " path ")"
        close_lets=close_lets ")"
    }
    t=expression(c); inherit(p,c)
    for (i=n;i>0;i--) leave(child[names,i])
    return open t close_lets
}
function loan(p,    args,a,b,src,k,id,s,count,c,t,init) {
    expect(p,3); args=child[p,2]
    if (arity[args]!=3) expect(args,4)
    a=child[args,1]; b=child[args,2]; src=read_binding(b)
    k=type_of[src]
    if (form[src]!="loan") event(15,owner[src],binding_of(src),b)
    s=scaled(k,index_arg(child[args,3]))
    if (arity[args]==3) {
        id=row_id[k]
        if (!id) error_at(args,"Borrow a single row from a collection of owned records.")
        bind(a,"rowloan",id,0)
        init=row_call("lend",id,render(b),s,"")
    } else {
        if (form[src]!="vector" && !lent_vector[src]) error_at(b,"Borrow from an owned vector.")
        count=scaled(k,index_arg(child[args,4]))
        bind(a,"loan",k,owner[src])
        extent[a]=ceiling(child[args,4])
        init=invoke("cv_borrow",render(b) " " s " " count)
    }
    c=child[p,3]; t=expression(c); inherit(p,c)
    leave(a)
    if (form[src]!="loan") event(16,owner[src],binding_of(src),b)
    return "(let " atom[a] " " init " " t ")"
}
function agree(p,a,b) {
    if (!same_value(a,b))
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
function loop_expr(p,    st,b,range_node,idx,init,start,n,step,finish,body,result,prior,range_expr) {
    expect(p,5)
    st=child[p,2]; range_node=child[p,3]; expect(st,2); expect(range_node,2)
    b=child[st,1]; init=child[st,2]; idx=child[range_node,1]
    start=expression(init)
    if (form[init] && !linear(init)) error_at(init,"A loop carries one vector, one record or ordinary data.")
    range_expr=child[range_node,2]
    n=scalar(range_expr)
    prior=loop_id; loop_id=p; loop_binding[p]=b
    parent_loop[p]=prior
    repeats[p]=head(range_expr)=="range" && arity[range_expr]==2?ceiling(child[range_expr,2]):4294967295
    if (!repeats[p]) repeats[p]=1
    bind(b,form[init],type_of[init],owner[init]); bind(idx,"","",0)
    step=child[p,4]; finish=child[p,5]
    event(13,0,0,p)
    body=scalar(step)
    repeats[p]=1
    event(14,0,0,p)
    leave(idx)
    expect(finish,2)
    if (head(finish)!="finish") error_at(finish,"Missing loop finish.")
    # stop skips finish. Both exits must leave the same outer owners live,
    # even when the loop itself carries only ordinary data.
    if (has_stop[p]) event(13,0,0,finish)
    result=expression(child[finish,2]); inherit(p,child[finish,2])
    if (has_stop[p]) {
        if (!same_value(p,init))
            error_at(p,"An early exit and finish must return the same owner.")
        if (form[p]) transfer(3,type_of[p],owner[p],b,finish)
        event(14,0,0,finish)
        if (form[p]) transfer(4,type_of[p],owner[p],b,finish)
    }
    leave(b); loop_id=prior
    return "(loop (" atom[b] " " start ") (" atom[idx] " " n ") " body " (finish " result "))"
}
function exit_step(p,op,    b,s,a,i,x) {
    if (!loop_id) error_at(p,"Expected a loop.")
    expect(p,2)
    b=loop_binding[loop_id]; a=child[p,2]
    s=expression(a)
    if (!same_value(b,a)) error_at(a,"The step must return the loop's original owner.")
    if (form[b]) transfer(3,type_of[b],owner[b],b,p)
    # next and stop must remain in tail position. Release only slices
    # introduced inside this loop, after evaluating the outgoing value.
    for (i=slice_count[loop_id];i>0;i--) {
        x=local_slice[loop_id,i]
        if (!moved[x]) {
            s=release_after(x,s,p)
            released_at_step[x]=1
        }
    }
    if (op=="stop") has_stop[loop_id]=1
    return "(" op " " s ")"
}
function call_expr(p,    alias,id,i,a,t,s,v,k,j) {
    alias=item(p,2); id=target[fn,alias]
    if (!id) error_at(p,"Unbound function " alias ".")
    if ((id in functions) && arity[p]!=arguments[id]+2) error_at(p,"Wrong number of arguments for " alias ".")
    s="(call " alias
    for (i=3;i<=arity[p];i++) {
        a=child[p,i]
        if (reader[id,i-2]) {
            v=read_binding(a)
            if (form[v]=="vector" || type_of[v]!=reader[id,i-2]) error_at(a,"Expected a matching slice or loan.")
            # Keep the allocation live while later arguments are evaluated.
            if (form[v]=="slice") event(15,owner[v],binding_of(v),a)
            t=render(a)
        } else if (param[id,i-2]) {
            t=consume(a)
            if (type_of[a]!=param[id,i-2])
                error_at(a,form[a]=="record"?"Wrong owned record type.":"Wrong vector element type.")
            call_writes(type_of[a],owner[a],input_owner[id,++j])
            if (returns[id]=="owners") append_owner(p,owner[a],type_of[a])
            else mark(p,returns[id],type_of[a],owner[a])
        } else t=scalar(a)
        s=s " " t
    }
    if (id in functions) event(12,number[id],0,p)
    for (i=arity[p];i>=3;i--) if (reader[id,i-2]) {
        a=child[p,i]; v=reference(a)
        if (form[v]=="slice") event(16,owner[v],binding_of(v),a)
    }
    if (returns[id]=="factory") {
        k=atom[output_type[id]]
        mark(p,"record",k,p)
        new_record(p,k,id)
    } else if (returns[id]=="slice") {
        k=frozen[id]
        mark(p,"slice",k,p)
        event(2,p,receive_owner(id,0,p,k),p)
    }
    return s ")"
}
function expression(p,    op,a,b,s,t,i,q,d) {
    if (!arity[p]) {
        d=active[atom[p]]
        if (form[d]) {
            if (form[d]=="rowloan") error_at(p,"A borrowed row cannot escape its scope.")
            if (form[d]=="loan") error_at(p,"Read-only sequence cannot escape its scope.")
            moved[d]=1
            transfer(4,type_of[d],owner[d],d,p); inherit(p,d)
        }
        return atom[p]
    }
    op=head(p); a=child[p,2]; b=child[p,3]
    if (op=="vector" || op=="edit") return construct(p)
    if (op=="copy" && form[reference(child[p,4])]) return copy_slice(p)
    if (op=="load" || op=="limit" || ((op=="len" || op=="at") && form[reference(a)]))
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
            if (!linear(a)) error_at(p,"Expected an owner in the first position.")
            t=expression(b)
            if (linear(b) || form[b]=="owners") {
                append_owner(p,owner[a],type_of[a])
                if (linear(b)) append_owner(p,owner[b],type_of[b])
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
        if (record_layout[atom[a]]) return make_record(p,atom[a])
        s="(make " atom[a]
        for (i=3;i<=arity[p];i++) {
            q=child[p,i]; expect(q,2)
            t=scalar(child[q,2]); s=s " (" head(q) " " t ")"
        }
        return s ")"
    }
    if (op=="field") {
        if (record_ref(d=reference(a))) return read_field(p,d)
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
# Resolve a legal input or result projection without moving its owner.
function spec_type(p,    n,i,k) {
    if (!arity[p]) {
        if (atom[p]!="result") return type_of[active[atom[p]]]
        k=returns[fn]
        if (k=="factory") return result_type[fn]
        if (k=="slice") return frozen[fn]
        if (k=="vector" || k=="record") return input_type[fn,1]
        return ""
    }
    if (head(p)=="field" && arity[p]==3) return nested[spec_type(child[p,2]),item(p,3)]
    if (returns[fn]=="pair" && render(p)=="(first result)") return input_type[fn,1]
    if (returns[fn]!="owners") return ""
    n=inputs[fn]
    if (head(p)=="first" && arity[p]==2) {
        p=child[p,2]; i=1
    } else i=0
    while (n>1 && head(p)=="second" && arity[p]==2) { p=child[p,2]; n-- }
    if (atom[p]=="result" && (i ? n>1 : n==1)) return input_type[fn,inputs[fn]-n+1]
    return ""
}
function contract_expr(p,    i,s,op,name,x,k,j,kind) {
    if (!arity[p]) {
        if (form[active[atom[p]]] || (atom[p]=="result" && returns[fn]))
            error_at(p,"Read a scalar field or collection length or limit in a contract.")
        return atom[p]
    }
    op=head(p)
    if (op=="len" || op=="limit") {
        expect(p,2)
        x=child[p,2]; name=atom[x]
        if (head(x)=="field") {
            expect(x,3)
            k=spec_type(child[x,2]); j=owned_slot[k,item(x,3)]
            if (j && !nested[k,item(x,3)]) {
                kind=slot_form[k,j]
                k=slot_type[k,j]
            }
        } else if ((k=spec_type(x)) && !record_layout[k]) {
            kind=(form[active[name]]=="loan" || (name=="result" && returns[fn]=="slice"))?"slice":"vector"
        }
        if (kind) {
            if (op=="limit" && kind!="vector") error_at(p,"Only a vector has a limit.")
            return count_of(k,"(field " render(x) " " (op=="len"?"size":"limit") ")")
        }
    }
    if (returns[fn]=="pair" && render(p)=="(second result)") return render(p)
    if (op=="field") {
        expect(p,3)
        k=spec_type(child[p,2])
        if (record_layout[k]) {
            if (!item(p,3) || owned_slot[k,item(p,3)]) error_at(p,"Read a collection field with len or limit.")
            return render(p)
        }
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
        if (record_layout[atom[x]]) {
            if (arity[child[p,4]]!=1) error_at(x,"Only a private helper can take an owned record.")
            type_position[x]=1
            v=child[d,1]; input_owner[id,++inputs[id]]=v
            param[id,i-1]=atom[x]
        } else if (head(x)=="vector") {
            expect(x,2)
            if (arity[child[p,4]]!=1) error_at(x,"Only a private helper can take vectors.")
            v=child[d,1]; input_owner[id,++inputs[id]]=v
            param[id,i-1]=element(child[x,2])
        } else if (head(x)=="slice") {
            expect(x,2)
            if (arity[child[p,4]]!=1) error_at(x,"Only a private helper can take slices.")
            reader[id,i-1]=element(child[x,2])
        }
        if (param[id,i-1]) input_type[id,inputs[id]]=param[id,i-1]
    }
    if (inputs[id]>1) {
        returns[id]="owners"
        result_type[id]=owner_type(input_type[id,inputs[id]])
        for (i=inputs[id]-1;i>0;i--)
            result_type[id]="(pair " owner_type(input_type[id,i]) " " result_type[id] ")"
        for (i=1;i<=inputs[id];i++) {
            if (i<inputs[id]) {
                if (head(ret)!="pair" || arity[ret]!=3) error_at(out,"Return one successor per vector parameter or owned record.")
                part=child[ret,2]; ret=child[ret,3]
            } else part=ret
            if (head(part)!="same" || arity[part]!=2 || item(part,2)!=atom[input_owner[id,i]])
                error_at(part,"Return each owner with same in parameter order.")
        }
    } else if (v) {
        returns[id]=owner_kind(input_type[id,1])
        result_type[id]=owner_type(input_type[id,1])
        if (head(ret)=="pair") {
            expect(ret,3)
            if (item(ret,3)!="bool") error_at(ret,"Expected a boolean success flag.")
            returns[id]="pair"; ret=child[ret,2]
            result_type[id]="(pair " result_type[id] " bool)"
        }
        if (head(ret)!="same" || arity[ret]!=2 || item(ret,2)!=atom[v])
            error_at(out,"A helper must return (same " atom[v] ") exactly once.")
    } else if (record_layout[atom[ret]]) {
        if (arity[child[p,4]]!=1) error_at(ret,"Only a private helper can return an owned record.")
        type_position[ret]=1
        returns[id]="factory"; result_type[id]=atom[ret]
    } else if (head(ret)=="slice") {
        expect(ret,2)
        if (arity[child[p,4]]!=1) error_at(ret,"Only a private helper can return a slice.")
        returns[id]="slice"; frozen[id]=element(child[ret,2])
        result_type[id]=runtime["cv_owner"]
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
function compile_fn(id,    p,c,ins,body,i,d,x,k,v,intext,outtext,pre,post,s,b,j,q) {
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
        if (record_layout[param[id,i-1]]) {
            k=param[id,i-1]
            new_record(b,k,0)
            bind(b,"record",k,b)
            intext=intext " " render(d)
        } else if (reader[id,i-1] || param[id,i-1]) {
            if (reader[id,i-1]) bind(b,"loan",reader[id,i-1],b)
            else { event(2,b,0,b); bind(b,"vector",param[id,i-1],b) }
            intext=intext " (" atom[b] " " runtime["cv_owner"] ")"
        } else {
            bind(b,"","",0)
            track_array(b,x)
            intext=intext " " render(d)
        }
    }
    outtext=returns[id]?"(out " result_type[id] ")":render(child[c,3])
    pre=contract_expr(child[c,4]); post=contract_expr(child[c,5])
    # A failed precondition stops execution before the body.
    if (head(child[c,4])=="require") assume(child[child[c,4],2],1)
    x=child[body,arity[body]]
    s=expression(x)
    restore_bounds(0)
    if (returns[id]=="owners") {
        if (form[x]!="owners" || count_owner[group[x]]!=inputs[id])
            error_at(x,"Return one successor per vector parameter or owned record.")
        for (i=1;i<=inputs[id];i++) {
            k=input_type[id,i]
            if (element_of[group[x],i]!=k || !same_owner(k,origin[group[x],i],input_owner[id,i]))
                error_at(x,"Return the original owners in parameter order.")
            transfer(6,k,input_owner[id,i],0,x)
        }
    } else if (v) {
        k=input_type[id,1]
        if (form[x]!=returns[id] || type_of[x]!=k || !same_owner(k,owner[x],v))
            error_at(x,"Return the original input owner in every position.")
        transfer(6,k,v,0,x)
    } else if (returns[id]=="factory") {
        k=result_type[id]
        if (form[x]!="record" || type_of[x]!=k) error_at(x,"Return a fresh record of the declared type.")
        for (j=1;j<=owned_count[k];j++) {
            q=component[owner[x],j]
            if (!(q in capacity)) error_at(x,"Return fresh allocations in every owned field.")
            publish_owner(id,j,q,slot_form[k,j]=="vector")
        }
        transfer(6,k,owner[x],0,x)
    } else if (returns[id]=="slice") {
        if (form[x]!="slice" || type_of[x]!=frozen[id] || !(owner[x] in capacity))
            error_at(x,"Return a freshly frozen sequence of the declared element type.")
        publish_owner(id,0,owner[x],0)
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
    for (i=1;i<=nodes;i++) if (atom[i] ~ /^@/) used_id[atom[i]]=1
    for (i=library_nodes+1;i<=nodes;i++)
        if (atom[i] ~ /^cv_/ || (atom[i] in hidden)) fail("The cv_ namespace and collection runtime IDs are private.")
    for (i=2;i<=forms;i++) {
        p=roots[i]; id=item(p,2)
        if (head(p)=="type") {
            if (declaration[id]) fail("Expected unique type IDs.")
            declaration[id]=p; label[id]=item(child[p,3],2)
            continue
        }
        if (head(p)!="fn" || id in functions) fail("Expected unique function IDs.")
        functions[id]=p; number[id]=++count; label[id]=item(child[p,3],2)
    }
    for (i=2;i<=forms;i++) if (head(roots[i])=="type") layout(item(roots[i],2))
    for (i=2;i<=forms;i++) if (head(roots[i])=="type") record_decl(roots[i])
    if (!count || count>1024) fail("Expected 1 to 1024 functions.")
    for (i=2;i<=forms;i++) if (head(roots[i])=="fn") signature(item(roots[i],2))
    last_identity=nodes
    fn=""; label[fn]="budget"
    event(0,int(budget/512),0,roots[1])
    for (i=2;i<=forms;i++) if (head(roots[i])=="fn") compile_fn(item(roots[i],2))
    table_bounds()
    for (i in needed_limit)
        if (needed_limit[i]>field_limit[i])
            printf "%d %.0f\n",i,needed_limit[i] > updates
    # Forbid indirect storage (e.g. inside a pair or a fixed array) even
    # in declarations without constructors. Only marked positions move.
    for (i=library_nodes+1;i<=nodes;i++)
        if (record_layout[atom[i]] && !type_position[i])
            fail("Owned records cannot be copied or stored in arrays, options or other ordinary types.")
}

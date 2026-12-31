# Resolve direct record fields before elaborating functions. An owned record
# uses one checker identity per leaf in declaration order. A nested field
# occupies a contiguous range of these slots, regardless of declaration order.
function layout(id,    p,r,i,f,name,x,k,j,q) {
    p=declaration[id]
    if (!p || resolved[id]) return
    if (visiting[id]) fail("Cyclic record layout at " label[id] ".")
    visiting[id]=1
    r=child[child[p,4],2]
    if (head(r)=="record") {
        record_shape[id]=r
        record_type[id]=child[p,2]
        for (i=2;i<=arity[r];i++) {
            f=child[r,i]; name=head(f); x=child[f,2]; k=head(x)
            fn=id
            if (!name || arity[f]!=2 || ((id SUBSEP name) in member))
                error_at(f,"Expected a unique field name and type.")
            member[id,name]=x
            if (k=="vector" || k=="slice") {
                expect(x,2)
                j=++owned_count[id]
                owned_slot[id,name]=j
                slot_path[id,j]=name
                slot_form[id,j]=k
                slot_node[id,j]=x
                collection_field[x]=1
            } else if (declaration[atom[x]]) {
                k=atom[x]; layout(k)
                if (!record_layout[k]) continue
                nested[id,name]=k
                type_position[x]=1
                owned_slot[id,name]=owned_count[id]+1
                for (q=1;q<=owned_count[k];q++) {
                    j=++owned_count[id]
                    slot_path[id,j]=name " " slot_path[k,q]
                    slot_form[id,j]=slot_form[k,q]
                    slot_node[id,j]=slot_node[k,q]
                }
            }
            if (owned_count[id]>16) fail(label[id] ": At most 16 owned fields can be live.")
        }
        if (owned_count[id]) {
            record_layout[id]=r
            type_position[child[p,2]]=1
        }
    }
    visiting[id]=0; resolved[id]=1
}
function record_decl(p,    id,r,i,f,name,j,s) {
    id=item(p,2); r=record_layout[id]
    if (!r) { print render(p); return }
    fn=id
    for (j=1;j<=owned_count[id];j++)
        slot_type[id,j]=element(child[slot_node[id,j],2])
    expect(p,4); expect(child[p,4],2)
    if (head(child[p,4])!="shape") error_at(p,"Expected a record shape.")
    s="(type " id " " render(child[p,3]) " (shape (record"
    for (i=2;i<=arity[r];i++) {
        f=child[r,i]; name=head(f); j=owned_slot[id,name]
        if (j && !nested[id,name]) {
            s=s " (" name " " runtime["cv_owner"] ")"
        } else s=s " " render(f)
    }
    print s ")))"
}
function field_path(v,path,    a,i,n) {
    n=split(path,a," ")
    for (i=1;i<=n;i++) v="(field " v " " a[i] ")"
    return v
}
# Project the checker's identities without emitting moves. Only unpack
# rebinds the projected identities, while a read stays tied to the root.
function field_owner(p,b,name,    k,j,inner,i) {
    k=type_of[b]; j=owned_slot[k,name]; inner=nested[k,name]
    if (inner) {
        for (i=1;i<=owned_count[inner];i++) component[p,i]=component[owner[b],j+i-1]
        mark(p,"record",inner,p)
    } else mark(p,slot_form[k,j],slot_type[k,j],component[owner[b],j])
}
function owner_kind(k) { return record_layout[k]?"record":"vector" }
function owner_type(k) { return record_layout[k]?k:runtime["cv_owner"] }
function linear(p) { return form[p]=="vector" || form[p]=="record" }
function transfer(op,k,id,b,p,    i) {
    if (record_layout[k]) {
        for (i=1;i<=owned_count[k];i++) event(op,component[id,i],b,p)
    } else event(op,id,b,p)
}
function same_owner(k,a,b,    i) {
    if (!record_layout[k]) return a==b
    for (i=1;i<=owned_count[k];i++) if (component[a,i]!=component[b,i]) return 0
    return 1
}
function same_value(a,b) {
    return form[a]==form[b] && (!form[a] || (type_of[a]==type_of[b] && same_owner(type_of[a],owner[a],owner[b])))
}
# Frozen results retain their proven storage bound across calls. A mutable
# table leaving a factory needs room for writes the caller can still make.
function publish_owner(id,j,o,mutable) {
    returned_limit[id,j]=capacity[o]
    if (mutable) escapes[o]=1
    else if (o in birth) returned_usage[id,j]=written[o]+0
}
function receive_owner(id,j,o,k) {
    capacity[o]=returned_limit[id,j]
    if ((id SUBSEP j) in returned_usage) {
        birth[o]=loop_id
        written[o]=returned_usage[id,j]
        if (row_id[k]) return blocks("u32",live_payload(o,k))
    }
    return blocks(k,capacity[o])
}
# A parameter's blocks are charged to its caller. A factory's returned
# payloads become live in the caller after its own peak has been checked.
function new_record(p,k,factory,    i,x,n) {
    for (i=1;i<=owned_count[k];i++) {
        x=++last_identity
        component[p,i]=x
        if (factory=="row") {
            capacity[x]=field_limit[slot_node[k,i]]+0
            n=blocks(slot_type[k,i],capacity[x])
        } else if (factory) n=receive_owner(factory,i,x,slot_type[k,i])
        else n=0
        event(2,x,n,p)
    }
}
function make_record(p,k,    r,i,q,name,j,v,s,t,inner,h) {
    type_position[child[p,2]]=1
    r=record_layout[k]
    if (arity[p]!=arity[r]+1) error_at(p,"Supply every record field once in declaration order.")
    s="(make " k
    for (i=3;i<=arity[p];i++) {
        q=child[p,i]; name=head(q); v=child[q,2]
        if (arity[q]!=2 || name!=head(child[r,i-1]))
            error_at(q,"Supply every record field once in declaration order.")
        j=owned_slot[k,name]
        if ((inner=nested[k,name])) {
            t=expression(v)
            if (form[v]!="record" || type_of[v]!=inner)
                error_at(q,"Expected an owned " label[inner] " record.")
            for (h=1;h<=owned_count[inner];h++) component[p,j+h-1]=component[owner[v],h]
        } else if (j) {
            t=expression(v)
            if (form[v]!=slot_form[k,j] || type_of[v]!=slot_type[k,j])
                error_at(q,"Expected an owned " slot_form[k,j] " of " slot_type[k,j] ".")
            component[p,j]=owner[v]
        } else t=scalar(v)
        s=s " (" name " " t ")"
    }
    mark(p,"record",k,p)
    return s ")"
}
# Read a field through the enclosing binding. A projection never creates
# another movable name. Only unpack can split the record into owners.
function record_ref(p) { return form[p]=="record" || form[p]=="rowloan" }
function reference(p,    b,k,j,inner) {
    if (!arity[p]) return active[atom[p]]
    if (head(p)!="field" || arity[p]!=3) return 0
    b=reference(child[p,2])
    if (!record_ref(b)) return 0
    k=type_of[b]; j=owned_slot[k,item(p,3)]
    if (!j) return 0
    if (form[b]=="rowloan") {
        inner=nested[k,item(p,3)]
        if (inner) mark(p,"rowloan",inner,0)
        else {
            mark(p,"loan",slot_type[k,j],0)
            lent_vector[p]=(slot_form[k,j]=="vector")
            extent[p]=field_limit[slot_node[k,j]]+0
        }
    } else {
        field_owner(p,b,item(p,3))
        enclosing[p]=binding_of(b)
    }
    return p
}
function binding_of(p) { return enclosing[p]?enclosing[p]:p }
function read_field(p,b,    name) {
    expect(p,3)
    name=item(p,3)
    if (!name || owned_slot[type_of[b],name])
        error_at(p,"Read an owned field with a collection operation or unpack the record.")
    if (form[b]=="record") transfer(5,type_of[b],owner[b],binding_of(b),p)
    return render(p)
}
function unpack_record(p,init,s,    names,k,r,n,i,b,j,name,body,tmp,open,t) {
    names=child[p,2]; body=child[p,4]; k=type_of[init]; r=record_layout[k]
    n=arity[r]-1
    if (arity[names]!=n) error_at(names,"Bind all " n " record fields in declaration order.")
    tmp="cv_record" p
    open="(let " tmp " " s " "
    for (i=1;i<=n;i++) {
        b=child[names,i]; name=head(child[r,i+1]); j=owned_slot[k,name]
        if (j) {
            field_owner(b,init,name)
            bind(b,form[b],type_of[b],owner[b])
        } else {
            bind(b,"","",0)
            track_array(b,member[k,name])
        }
        open=open "(let " atom[b] " (field " tmp " " name ") "
    }
    t=expression(body); inherit(p,body)
    for (i=n;i>0;i--) {
        b=child[names,i]
        t=close_binding(b,t) ")"
    }
    return open t ")"
}
function release_fields(p,k,tmp,t,    i) {
    for (i=owned_count[k];i>0;i--)
        t="(let cv_drop" p "_" i " " invoke("cv_release",field_path(tmp,slot_path[k,i])) " " t ")"
    return t
}
function discard_record(p,a,s,b,    tmp,k,t) {
    tmp="cv_record" p
    k=type_of[a]
    transfer(6,k,owner[a],0,p)
    t=expression(b); inherit(p,b)
    return "(let " tmp " " s " " release_fields(p,k,tmp,t) ")"
}

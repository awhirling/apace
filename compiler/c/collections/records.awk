# A record with a direct vector or slice field is linear. A bundle is
# metadata only: each field keeps its own allocation and checker identity.
# The emitted record contains the runtime descriptors by value.
function record_decl(p,    id,r,i,f,name,x,k,j,s) {
    id=item(p,2); r=child[child[p,4],2]
    if (head(r)!="record") { print render(p); return }
    fn=id; label[id]=item(child[p,3],2)
    s="(type " id " " render(child[p,3]) " (shape (record"
    for (i=2;i<=arity[r];i++) {
        f=child[r,i]; name=head(f); x=child[f,2]; k=head(x)
        if (!name || arity[f]!=2 || ((id SUBSEP name) in member))
            error_at(f,"Expected a unique field name and type.")
        member[id,name]=x
        if (k=="vector" || k=="slice") {
            expect(x,2)
            j=++owned_count[id]
            if (j>16) error_at(f,"At most 16 owned fields can be live.")
            owned_slot[id,name]=j
            slot_name[id,j]=name
            slot_form[id,j]=k
            slot_type[id,j]=element(item(x,2))
            s=s " (" name " " runtime["cv_owner"] ")"
        } else s=s " " render(f)
    }
    if (owned_count[id]) {
        expect(p,4); expect(child[p,4],2)
        if (head(child[p,4])!="shape") error_at(p,"Expected a record shape.")
        record_layout[id]=r
        record_type[id]=child[p,2]
        type_position[child[p,2]]=1
        print s ")))"
    } else print render(p)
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
# A parameter's blocks are charged to its caller. A factory's returned
# payloads become live in the caller after its own peak has been checked.
function new_record(p,k,factory,    i,x) {
    for (i=1;i<=owned_count[k];i++) {
        x=++last_identity
        component[p,i]=x
        if (factory) capacity[x]=returned_limit[factory,i]
        event(2,x,factory?blocks(slot_type[k,i],capacity[x]):0,p)
    }
}
function make_record(p,k,    r,i,q,name,j,v,s,t) {
    type_position[child[p,2]]=1
    r=record_layout[k]
    if (arity[p]!=arity[r]+1) error_at(p,"Supply every record field once in declaration order.")
    s="(make " k
    for (i=3;i<=arity[p];i++) {
        q=child[p,i]; name=head(q); v=child[q,2]
        if (arity[q]!=2 || name!=head(child[r,i-1]))
            error_at(q,"Supply every record field once in declaration order.")
        j=owned_slot[k,name]
        if (j) {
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
function reference(p,    b,k,j) {
    if (!arity[p]) return active[atom[p]]
    if (head(p)!="field" || arity[p]!=3) return 0
    b=active[item(p,2)]
    if (form[b]!="record") return 0
    k=type_of[b]; j=owned_slot[k,item(p,3)]
    if (!j) return 0
    mark(p,slot_form[k,j],slot_type[k,j],component[owner[b],j])
    enclosing[p]=b
    return p
}
function binding_of(p) { return enclosing[p]?enclosing[p]:p }
function read_field(p,b,    name) {
    expect(p,3)
    name=item(p,3)
    if (!name || owned_slot[type_of[b],name])
        error_at(p,"Read an owned field with a collection operation or unpack the record.")
    transfer(5,type_of[b],owner[b],b,p)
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
        if (j) bind(b,slot_form[k,j],slot_type[k,j],component[owner[init],j])
        else {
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
function discard_record(p,a,s,b,    tmp,k,i,t) {
    tmp="cv_record" p
    k=type_of[a]
    transfer(6,k,owner[a],0,p)
    t=expression(b); inherit(p,b)
    for (i=owned_count[k];i>0;i--)
        t="(let cv_drop" p "_" i " " invoke("cv_release","(field " tmp " " slot_name[k,i] ")") " " t ")"
    return "(let " tmp " " s " " t ")"
}

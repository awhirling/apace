# Ordinary rows have a fixed stride. For owned rows calculate an upper
# bound on the body size, including the directory of each nested table.
function row_words(k,    r,i,n) {
    if (stride[k]) return stride[k]
    r=record_shape[k]
    if (!r) fail("Expected a declared record element type.")
    if (sizing[k]) fail("Cyclic record element layout.")
    sizing[k]=1
    for (i=2;i<=arity[r];i++) n+=words(child[child[r,i],2])
    sizing[k]=0
    if (n>4294967295) fail("Record element size exceeds the word index range.")
    # Even a row containing only empty arrays needs a nonzero stride.
    stride[k]=n?n:1
    return stride[k]
}
function words(x,    k,n) {
    if (collection_field[x]) {
        k=element(child[x,2])
        field_element[x]=k
        n=field_limit[x]+0
        if (stride[k]) {
            if (n>int(4294967295/stride[k])) error_at(x,"Nested row storage exceeds the word index range.")
            if (row_id[k]) { field_units[x]=sprintf("%.0f",n); return 3+n*stride[k] }
            n*=stride[k]
        }
        field_units[x]=sprintf("%.0f",n)
        # Preserve the logical limit and initialized length. Payloads
        # start on word boundaries, with bytes and booleans packed four per word.
        return 2+(wide(k)=="true"?n:int((n+3)/4))
    }
    if (atom[x] ~ /^@/) return row_words(atom[x])
    if (atom[x]=="u8" || atom[x]=="u32" || atom[x]=="bool") return 1
    k=head(x)
    if (k=="pair" && arity[x]==3) return words(child[x,2])+words(child[x,3])
    if (k=="option" && arity[x]==2) return 1+words(child[x,2])
    if (k=="array" && arity[x]==3 && item(x,3) ~ /^[0-9]+$/) {
        n=words(child[x,2])*item(x,3)
        if (n<=4294967295) return n
    }
    error_at(x,"Expected a fixed-size ordinary field in a record element.")
}
function scaled(k,n) {
    if (row_id[k] || !stride[k] || stride[k]==1) return n
    return invoke("cv_offset",n " (u32 " stride[k] ")")
}
function count_of(k,n) {
    return !row_id[k] && stride[k]>1?"(div " n " (u32 " stride[k] "))":n
}
function plus_words(pos,n) {
    return n?"(add " pos " (u32 " n "))":pos
}
# Generate a typed reader and writer on demand. A helper is shared by
# every use of the same nominal type, including nested ordinary fields.
function row_call(mode,k,v,pos,value,    name,prior,id,args) {
    name=codec[mode,k]
    if (!name) {
        do { id=sprintf("@%032d",++generated) } while ((id in used_id) || (id in hidden))
        name="cv_" mode "_" generated
        codec[mode,k]=name
        runtime[name]=id
        prior=fn; fn=id
        if (record_layout[k]) packed_codec(mode,k,name)
        else fixed_codec(mode,k,name)
        fn=prior
    }
    args=mode=="zero"?"":v " " pos
    return invoke(name,args (mode=="write"?" " value:""))
}
function fixed_codec(mode,k,name,    r,i,f,x,n,body,args,out,pre,part) {
    r=record_shape[k]
    body=mode=="write"?"":"(make " k
    for (i=2;i<=arity[r];i++) {
        f=child[r,i]; x=child[f,2]
        part=field_io(mode,x,plus_words("pos",n),"(field row " head(f) ")")
        if (mode=="write") body=body?"(and " body " " part ")":part
        else body=body " (" head(f) " " part ")"
        n+=words(x)
    }
    if (mode!="write") body=body ")"
    args="(in"; pre="true"; out=k
    if (mode!="zero") {
        args=args " (v " runtime["cv_owner"] ") (pos u32)"
        pre="(and (le pos (field v size)) (le (u32 " stride[k] ") (sub (field v size) pos)))"
    }
    if (mode=="write") { args=args " (row " k ")"; out="bool" }
    print "(fn " fn " (label " name ") (export) (contract " args ") (out " out \
        ") (require " pre ") (ensure true)) (body" imports[fn] " " body "))"
}
# Packed tables count rows. Bodies grow from the front of the allocation
# and one physical end offset per row grows from the back. A range loan
# keeps the original directory and shifts only its first logical index.
#
# Walk nested records in declaration order. Bind the cursor after each
# collection once, so computing later offsets never copies a child or
# repeats an unpack. Writers calculate the entire span before resizing.
function row_let(name,value) {
    prefix[fn]=prefix[fn] "(let " name " " value " "
    suffix[fn]=suffix[fn] ")"
    return name
}
function packed_io(mode,k,path,    r,i,f,x,name,value,body,part,pos,j,t,kind,params,tmp,width) {
    r=record_shape[k]
    body=mode=="write"?"":"(make " k
    for (i=2;i<=arity[r];i++) {
        f=child[r,i]; name=head(f); x=child[f,2]
        value="(field " path " " name ")"
        pos=mode=="write"?"(add start " cursor[fn] ")":cursor[fn]
        if (nested[k,name]) {
            part=packed_io(mode,nested[k,name],value)
        } else if (collection_field[x]) {
            j=++field_index[fn]; t=field_element[x]
            kind=row_id[t]?"true":"false"
            params=" (u32 " field_units[x] ") " wide(t) " "
            if (mode=="write") {
                part=invoke("cv_pack","v " pos " " value params kind)
                tmp=value
            } else {
                if (mode=="lend") tmp=invoke("cv_lend","v " pos params kind)
                else tmp=invoke("cv_unpack","v " pos params "(u32 " (row_id[t]?stride[t]:0) ")")
                part=tmp=row_let("cv_child" j,tmp)
            }
            width=invoke("cv_field_words",tmp " " wide(t) " " kind)
            cursor[fn]=row_let("cv_end" j,"(add " cursor[fn] " " width ")")
        } else {
            part=field_io(mode=="lend"?"read":mode,x,pos,value)
            cursor[fn]=plus_words(cursor[fn],words(x))
        }
        if (mode=="write") body=body?"(and " body " " part ")":part
        else body=body " (" name " " part ")"
    }
    return mode=="write"?body:body ")"
}
function packed_codec(mode,k,name,    args,out,pre,body) {
    args="(in (table " runtime["cv_owner"] ") (i u32)"
    pre="(gt (field table size) i)"; out=k
    cursor[fn]="(u32 0)"
    if (mode!="write") row_let("v",invoke("cv_row","table i"))
    body=packed_io(mode,k,"row")
    if (mode=="write") {
        args=args " (row " k ") (appending bool)"
        pre="(if appending (eq (field table size) i) " pre ")"
        out=runtime["cv_owner"]
        # Moving the gap can also move the start of the row being replaced.
        row_let("after",invoke("cv_resize_row","table i " cursor[fn]))
        row_let("start",invoke("cv_row_start","after i"))
        row_let("v",invoke("cv_raw","after"))
        row_let("written",body)
        body="after"
    }
    print "(fn " fn " (label " name ") (export) (contract " args ") (out " out         ") (require " pre ") (ensure true)) (body" imports[fn] " " prefix[fn] body suffix[fn] "))"
}
# Use loops for fixed arrays, so the generated code size depends on the
# field types rather than the lengths. Options use a presence word.
function field_io(mode,x,pos,value,    k,a,b,s,t,j,h,base,init,tag) {
    k=atom[x]
    if (record_layout[k]) error_at(x,"An owned record cannot be a fixed array element.")
    if (record_shape[k]) return row_call(mode,k,"v",pos,value)
    if (k) {
        if (mode=="zero") return k=="bool"?"false":"(" k " 0)"
        if (mode=="write") return invoke("cv_write","v " pos " " encode(value,k) " true")
        s=invoke("cv_load","v " pos " true")
        return k=="bool"?"(gt " s " (u32 0))":(k=="u8"?"(convert u8 " s ")":s)
    }
    k=head(x); a=child[x,2]; b=child[x,3]
    if (k=="pair") {
        s=field_io(mode,a,pos,"(first " value ")")
        t=field_io(mode,b,plus_words(pos,words(a)),"(second " value ")")
        return "(" (mode=="write"?"and":"pair") " " s " " t ")"
    }
    if (k=="option") {
        if (mode=="zero") return "(as " render(x) " none)"
        j="cv_item" x
        s=field_io(mode,a,plus_words(pos,1),j)
        if (mode=="read")
            return "(as " render(x) " (if (eq " invoke("cv_load","v " pos " true") " (u32 0)) none (some " s ")))"
        tag="v " pos
        return "(match " value " (none " invoke("cv_write",tag " (u32 0) true") ") ((some " j ") (and " \
            invoke("cv_write",tag " (u32 1) true") " " s ")))"
    }
    h="cv_array" x; j="cv_index" x
    if (mode!="write") init="(fill " render(a) " " atom[b] " " field_io("zero",a,"","") ")"
    if (mode=="zero") return init
    if (mode=="write") init="true"
    base="(add " pos " (mul " j " (u32 " words(a) ")))"
    s=field_io(mode,a,base,"(at " value " " j ")")
    if (mode=="read") s="(put " h " " j " " s ")"
    return "(loop (" h " " init ") (" j " (range (u32 " atom[b] "))) (next " s ") (finish " h "))"
}
# Bound the total writes to each owner. Count packed table words (including
# index entries), otherwise elements. A push that fails, a replacement or a
# branch we don't take can only lower the live total. Count a loop once per
# iteration unless this owner is freshly constructed inside that loop.
function charge(o,n,    l,local_loop) {
    local_loop=(o in birth)?birth[o]:0
    for (l=loop_id;l && l!=local_loop && n<4294967295;l=parent_loop[l])
        n*=repeats[l]
    written[o]+=n
    if (written[o]>4294967295) written[o]=4294967295
}
function call_writes(k,o,arg,    j) {
    if (record_layout[k]) {
        for (j=1;j<=owned_count[k];j++)
            charge(component[o,j],written[component[arg,j]])
    } else charge(o,written[arg])
}
function payload(k,n) {
    if (stride[k]) return n*stride[k]
    return k=="u32"?n:int((n+3)/4)
}
function live_payload(o,k,    n) {
    n=capacity[o]
    if (o in birth) {
        if (row_id[k]) return written[o]<n*stride[k]?written[o]:n*stride[k]
        if (written[o]<n) n=written[o]
    }
    return payload(k,n)
}
# A table's physical ceiling is independent of its logical row limit.
# Send it to the next lowering pass so the trace and growth code use the
# same number. A mutable field leaving a factory can grow in the caller.
function table_bounds(    p,n) {
    for (p in table_max) {
        n=table_max[p]
        if (!escapes[p] && written[p]<n) n=written[p]+0
        if (n!=table_bound[p]) printf "t%d %.0f\n",p,n > updates
    }
}
# Consume an owned row on both outcomes of push. The source stays live
# until growth and the complete write finish. No runtime slot number is
# copied into the table. A subsequent read creates fresh child owners.
function write_row(p,k,v,i,b,    id,x,item_name,y,grow,write,pos,value,s,j,q,f,answer,width,t) {
    x="cv_old" p; item_name="cv_row" p; y="cv_new" p; pos="cv_pos" p
    id=row_id[k]?row_id[k]:k
    if (row_id[k]) {
        value=expression(b)
        if (form[b]!="record" || type_of[b]!=id)
            error_at(b,"Expected an owned " label[id] " record.")
        width=stride[k]
        for (j=1;j<=owned_count[id];j++) {
            q=component[owner[b],j]; f=slot_node[id,j]
            if (!(q in capacity)) error_at(b,"Cannot consume an input owner as a row field.")
            if (capacity[q]>needed_limit[f]) needed_limit[f]=capacity[q]
            t=slot_type[id,j]
            width+=live_payload(q,t)-payload(t,field_limit[f]+0)
        }
        charge(owner[p],width)
        transfer(6,id,owner[b],0,p)
    } else value=scalar(b)
    if (row_id[k]) {
        if (i=="") {
            write=row_call("write",id,x,"(field " x " size)",item_name " true")
            s="(if (gt (field " x " limit) (field " x " size)) (pair " write " true) (pair " x " false))"
        } else s=row_call("write",id,x,pos,item_name " false")
    } else if (i=="") {
        grow=invoke("cv_grow",x " (u32 " stride[k] ") true")
        write=row_call("write",id,y,"(field " x " size)",item_name)
        s="(match " grow " (none (pair " x " false)) ((some " y ") (pair " y " " write ")))"
    } else {
        write=row_call("write",id,x,scaled(k,pos),item_name)
        s="(let cv_done" p " " write " " x ")"
    }
    if (row_id[k]) {
        answer="cv_result" p
        s="(let " answer " " s " " release_fields(p,id,item_name,answer) ")"
    }
    s="(let " item_name " (as " id " " value ") " s ")"
    if (i!="") s="(let " pos " " i " " s ")"
    return "(let " x " " v " " s ")"
}

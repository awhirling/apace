# A vector of records uses one allocation of words. Its runtime
# descriptor counts words so growth, loans and bulk appends use the same
# checked operations as a u32 vector. Source indices always count rows.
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
    if (!stride[k] || stride[k]==1) return n
    return invoke("cv_offset",n " (u32 " stride[k] ")")
}
function count_of(k,n) {
    return stride[k]>1?"(div " n " (u32 " stride[k] "))":n
}
function plus_words(pos,n) {
    return n?"(add " pos " (u32 " n "))":pos
}
# Generate a typed reader and writer on demand. A helper is shared by
# every use of the same nominal type, including nested ordinary fields.
function row_call(mode,k,v,pos,value,    name,prior,id,r,i,f,x,n,body,args,out,pre,part) {
    name=codec[mode,k]
    if (!name) {
        do { id=sprintf("@%032d",++generated) } while ((id in used_id) || (id in hidden))
        name="cv_" mode "_" generated
        codec[mode,k]=name
        runtime[name]=id
        prior=fn; fn=id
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
        print "(fn " id " (label " name ") (export) (contract " args ") (out " out \
            ") (require " pre ") (ensure true)) (body" imports[id] " " body "))"
        fn=prior
    }
    args=mode=="zero"?"":v " " pos
    return invoke(name,args (mode=="write"?" " value:""))
}
# Use loops for fixed arrays, so the generated code size depends on the
# field types rather than the lengths. Options use a presence word.
function field_io(mode,x,pos,value,    k,a,b,s,t,j,h,base,init,tag) {
    if (collection_field[x]) {
        if (mode=="zero") error_at(x,"An owned record cannot be a fixed array element.")
        s=" (u32 " field_units[x] ") " wide(field_element[x])
        if (mode=="write") return invoke("cv_pack","v " pos " " value s)
        return invoke(mode=="lend"?"cv_lend":"cv_unpack","v " pos s)
    }
    k=atom[x]
    if (mode=="lend" && !record_layout[k]) mode="read"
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
# Consume an owned row on both outcomes of push. The source stays live
# until growth and the complete write finish. No runtime slot number is
# copied into the table. A subsequent read creates fresh child owners.
function write_row(p,k,v,i,b,    id,x,item_name,y,grow,write,pos,value,s,j,q,f,answer) {
    x="cv_old" p; item_name="cv_row" p; y="cv_new" p; pos="cv_pos" p
    id=row_id[k]?row_id[k]:k
    if (row_id[k]) {
        value=expression(b)
        if (form[b]!="record" || type_of[b]!=id)
            error_at(b,"Expected an owned " label[id] " record.")
        for (j=1;j<=owned_count[id];j++) {
            q=component[owner[b],j]; f=slot_node[id,j]
            if (!(q in capacity)) error_at(b,"Cannot consume an input owner as a row field.")
            if (capacity[q]>needed_limit[f]) needed_limit[f]=capacity[q]
        }
        transfer(6,id,owner[b],0,p)
    } else value=scalar(b)
    if (i=="") {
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

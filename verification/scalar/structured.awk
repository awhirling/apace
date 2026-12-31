# Recover source values only after a concrete refutation. These routines
# consume the private, single-line scalar report written by report.awk.
function field(line,key) {
    if (!sub(".*\"" key "\":\"?","",line)) return ""
    sub(/[",}].*/,"",line)
    return line
}
function read_slots(line,offset,    i,n,words) {
    if (!sub(/^.*"input":\[/,"",line)) return -1
    sub(/\].*/,"",line)
    n=split(line,words,/, */)
    for (i=1;i<=n;i++) {
        if (words[i]!~/^(true|false|[0-9]+)$/) return -1
        slot[offset+i]=words[i]
    }
    return n
}
function read_projection(    line) {
    if ((getline line < projection)!=1) fail("Missing projection.")
    reason=field(line,"reason")
    projection_checked=field(line,"checked")
    projection_failures=field(line,"failing_inputs")
    if (reason=="empty_domain") return
    width=read_slots(line,0)
    # Only class 3 identifies the actual answer. A change between 1
    # and 2 alters permission for this candidate, not its identity.
    if (reason=="returned" && field(line,"before")!="3" && field(line,"after")!="3")
        reason=field(line,"after")=="2"?"added":"removed"
}
# A rejected actual answer fails once per encoding of the free result.
# Divide the exact decimal counts one bit at a time, without a floating
# point conversion. An absent input option can have multiple encodings.
function original_count(n,    i,j,bits,s,x,carry) {
    if (n !~ /^[0-9]+$/) return ""
    for (i=source_width+1;i<=inputs;i++)
        bits+=(parameter_kind[i]=="bool"?1:(parameter_kind[i]=="u8"?8:32))
    for (;bits>0;bits--) {
        s=""
        carry=0
        for (j=1;j<=length(n);j++) {
            x=carry*10+substr(n,j,1)
            if (x>=2 || length(s)) s=s int(x/2)
            carry=x%2
        }
        if (carry) return ""
        n=length(s)?s:"0"
    }
    return n
}
function grouped(n,    tail) {
    while (length(n)>3) {
        tail="," substr(n,length(n)-2) tail
        n=substr(n,1,length(n)-3)
    }
    return n tail
}
function conjuncts(p) {
    if (head(p)=="and") {
        conjuncts(child[p,2])
        conjuncts(child[p,3])
    } else clause[++clauses]=p
}

# Fix just the original arguments. Requiring the free result to equal
# the body makes the worker's next witness the complete source answer.
# A false guarantee requests this witness even for an accepted answer.
# The replay body reports the first rejecting top-level conjunct.
function replay(fn,ctr,test,    b,body,req,p,s,i) {
    if (width!=inputs) fail("Incomplete witness.")
    b=child[fn,6]
    body=expr(child[b,arity[b]],1,"true")
    req=close_lets(equal_value(body,test))
    s="0"
    if (reason=="ensure" || reason=="body_fault") {
        env[1,"result"]=test
        p=child[child[ctr,5],2]
        condition[p]=scalar(expr(p,1,"true"))
        conjuncts(p)
        for (i=clauses;i>0;i--) s="(if " condition[clause[i]] " " s " " i ")"
        s=close_lets(s)
    }
    print "(fn " id " (label replay) (export) (contract (in" params ") (out u8) (require " req ") (ensure false)) (body " s "))"
}

# A slot containing four octets is little-endian. An absent option
# ignores the payload slots, even if a worker picked nonzero bits.
function decode(v,    k,s,i,r,x) {
    k=kind[v]
    if (ordinal[v]) {
        x=slot[ordinal[v]]
        return divisor[v]?int(x/divisor[v])%256:x
    }
    if (k=="option")
        return decode(part[v,1])=="false"?"null":"{\"some\":" decode(part[v,2]) "}"
    r=shape[k]
    s=r?"{":"["
    for (i=1;i<=lengths[v];i++) {
        if (i>1) s=s (json?",":", ")
        if (r) s=s "\"" head(child[r,i+1]) "\":"
        s=s decode(part[v,i])
    }
    return s (r?"}":"]")
}
function answer(file,test,    line) {
    if ((getline line < file)!=1) return ""
    replay_reason=field(line,"reason")
    if (replay_reason!="ensure" && replay_reason!="body_fault") return ""
    if (read_slots(line,source_width)!=inputs-source_width) return ""
    rejected=field(line,"returned")
    return decode(test)
}
function describe(ctr,args,test,    i,k,example,where,actual,before,after,candidate,failed_at,prefix,what) {
    if (both && reason~/^(empty_domain|require_fault|body_fault|ensure)$/)
        prefix=side=="draft"?"Draft ":"Base "
    if (reason=="empty_domain") {
        if (json) printf "\"reason\":\"empty_domain\","
        else print prefix label " admits no input."
        return
    }
    if (width!=inputs) fail("Incomplete witness.")
    for (i=2;i<=arity[args];i++) {
        k=head(child[args,i])
        example=example (i==2?"":(json?",":", ")) (json?"\"" k "\":":k "=") decode(env[1,k])
    }
    where=length(example)?" for " example:""
    candidate=decode(test)
    if (reason=="ensure" || reason=="body_fault") {
        actual=answer(directory "/" side ".answer",test)
        if (reason=="ensure") {
            conjuncts(child[child[ctr,5],2])
            failed_at=render(rejected?clause[rejected]:child[child[ctr,5],2])
            what=length(actual)?"returned " actual:"violates its guarantee"
        } else if (replay_reason=="ensure" || replay_reason=="body_fault") {
            # The replay requirement evaluated the body successfully.
            # A replay body fault is in the guarantee on the real answer.
            if (replay_reason=="body_fault") candidate=actual
            reason="post_fault"
        } else if (replay_reason=="require_fault") what="fails while evaluating its body"
        else what="fails while evaluating its body or guarantee"
    }
    if (reason=="returned" || reason=="lost") before=answer(directory "/base.answer",test)
    if (reason=="returned" || reason=="gained") after=answer(directory "/draft.answer",test)
    if (reason=="returned") what=length(before)&&length(after)?"changed its answer from " before " to " after:"changed its answer"
    if (reason=="lost" || reason=="gained") {
        what=(reason=="lost"?"no longer admits ":"now admits ") (length(example)?example:"this input")
        where=""
        if (length(before)) what=what " (previous answer " before ")"
        if (length(after)) what=what " (new answer " after ")"
    }
    if (reason=="added") what="now permits " candidate
    if (reason=="removed") what="no longer permits " candidate
    if (reason=="post_fault") what="cannot evaluate its guarantee with result " candidate
    if (reason=="require_fault") what="cannot evaluate its requirement"
    if (!option_input && reason=="ensure") {
        checked=original_count(projection_checked)
        failures=original_count(projection_failures)
    }
    if (json) {
        example="\"input\":{" example "}"
        if (reason=="ensure" && length(actual)) example=example ",\"returned\":" actual
        if (length(failed_at)) example=example ",\"condition\":\"" failed_at "\""
        if (length(before)) example=example ",\"before\":" before
        if (length(after)) example=example ",\"after\":" after
        if (reason~/^(added|removed|post_fault)$/) example=example ",\"result\":" candidate
        printf "\"reason\":\"%s\",\"example\":{%s},", reason,example
        if (length(checked) && length(failures))
            printf "\"source_inputs\":%s,\"failing_inputs\":%s,",checked,failures
    } else {
        print prefix label " " what where "."
        if (length(failed_at)) print "Failed condition  " failed_at
        if (length(checked) && length(failures))
            print grouped(failures) " failing inputs among " grouped(checked) " possible inputs."
    }
}

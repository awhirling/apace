# Record spans in the native focus so selected parts keep their indentation.
# Quoted byte arrays can contain parentheses and escaped quotes.
function fail(message) {
    print message > "/dev/stderr"
    failed=1
    exit 1
}
function part(p) { return substr(text,first[p],last[p]-first[p]+1) }
function name(p) { return part(child[p,1]) }
function literal(p) {
    return count[p]==3 && name(p)=="bytes" && substr(text,first[child[p,3]],1)=="\""
}
function find(p,w,    i,f) {
    for (i=3;i<=count[p];i++) {
        f=child[p,i]
        if (name(f)==w) return f
    }
    fail("No " w " for " part(child[p,2]) ".")
}
function descend(p,    i,k) {
    for (i=2;i<=steps;i++) {
        k=step[i]+2
        if (k>count[p] || literal(p)) fail("No expression at path " path ".")
        p=child[p,k]
    }
    return p
}
function entry(p,key) {
    if (!count[p]) return "(" key " " part(p) ")"
    return "(" key " " name(p) " " (literal(p) ? 0 : count[p]-1) ")"
}
function select_part(p,id,    body,e,i,s) {
    s="(" name(p) " " id
    if (name(child[p,3])=="label") s=s " " part(child[p,3])
    if (mode=="contract") return s "\n    " part(find(p,name(p)=="fn"?"contract":"shape")) ")"
    body=find(p,"body")
    if (mode=="body") return s "\n    " part(body) ")"
    e=descend(child[body,count[body]])
    if (mode=="outline") {
        s=s "\n    (outline " entry(e,path)
        if (count[e] && !literal(e))
            for (i=2;i<=count[e];i++)
                s=s "\n      " entry(child[e,i],path "." (i-2))
        return s "))"
    }
    if (mode=="expression") return s "\n    (expression " path " " part(e) "))"
    # Keep every use binding, even one hidden by another definition's label.
    before="(change " snapshot " (set " id " " substr(text,first[body],first[e]-first[body])
    after=substr(text,last[e]+1,last[body]-last[e]) "))"
}
function collect(    i,p,id,s) {
    s=part(child[1,2])
    if ((expected!="" && s!=expected) || (snapshot!="" && s!=snapshot))
        fail("Stale snapshot. Run focus again before editing.")
    snapshot=s
    for (i=3;i<=count[1];i++) {
        p=child[1,i]
        id=part(child[p,2])
        if (i==3) {
            if (!(id in chosen)) targets[++nt]=id
            chosen[id]=(mode=="shared" ? part(p) : select_part(p,id))
        } else if (mode=="shared" && !(id in dep)) {
            order[++nd]=id
            dep[id]=part(p)
        }
    }
}
# A replacement can spell a chain of lets as one list of bindings.
# Forward the original value spans, including strings, to the native reader.
function replacement(    bindings,i,b,label) {
    if (!count[1] || name(1)!="let*") { print text; return }
    bindings=child[1,2]
    if (count[1]!=3 || !count[bindings])
        fail("Expected (let* ((NAME VALUE) ...) RESULT).")
    for (i=1;i<=count[bindings];i++) {
        b=child[bindings,i]
        label=child[b,1]
        if (count[b]!=2 || count[label] || part(label) !~ /^[a-z_][a-z_0-9]*$/)
            fail("Expected (NAME VALUE) at binding " i ".")
        print "(let " part(label) " " part(child[b,2])
    }
    printf "%s",part(child[1,3])
    for (i=1;i<=count[bindings];i++) printf ")"
    print ""
}
BEGIN {
    if (path !~ /^0([.](0|[1-9][0-9]*))*$/) fail("Use path 0 for the root and .0, .1, ... for its operands.")
    steps=split(path,step,/[.]/)
}
{
    # The final file is an untrusted replacement. Require exactly one complete
    # form before inserting anything into the surrounding change proposal.
    editing=FILENAME==ARGV[2]
    # Copy long definitions a block at a time, instead of copying the
    # complete prefix again for every indented line of a compiler pass.
    offset=length(text)+length(chunk)
    chunk=chunk $0 "\n"
    if (length(chunk)>=8192) { text=text chunk; chunk="" }
    width=length($0)
    match($0,/^[ \t]*/)
    for (i=RLENGTH+1;i<=width;i++) {
        c=substr($0,i,1)
        if (c ~ /[ \t\r]/) continue
        if (c==")") {
            if (!depth) fail("expression:" FNR ":" i ": Unexpected closing parenthesis.")
            p=stack[depth--]
            if (!count[p]) fail("Empty expression.")
            last[p]=offset+i
            continue
        }
        if (editing && !depth && ++expressions>1) fail("Supply one expression.")
        p=++nodes
        if (editing && p>524288) fail("Too many source tokens.")
        first[p]=offset+i
        count[p]=0
        if (depth) {
            parent=stack[depth]
            child[parent,++count[parent]]=p
        }
        if (c=="(") {
            stack[++depth]=p
            opened[depth]=FNR ":" i
            if (editing && depth>256) fail("Lists can nest at most 256 levels deep.")
            continue
        }
        if (c=="\"") {
            while (++i<=width) {
                c=substr($0,i,1)
                if (c=="\\") i++
                else if (c=="\"") break
            }
            if (i>width) fail("Unclosed string in expression.")
        } else while (i<width && substr($0,i+1,1) !~ /[()" \t\r]/) i++
        last[p]=offset+i
    }
    if (!editing && !depth) {
        text=text chunk
        collect()
        nodes=0
        text=chunk=""
    }
}
END {
    if (failed) exit 1
    if (depth) fail("expression:" opened[depth] ": Unmatched parenthesis. Close this list.")
    if (mode=="replace") {
        if (expressions!=1) fail("Supply one expression.")
        text=text chunk
        print before
        replacement()
        print after
    } else {
        printf "(focus %s", snapshot
        for (i=1;i<=nt;i++) printf "\n  %s", chosen[targets[i]]
        for (i=1;i<=nd;i++) if (!(order[i] in chosen)) printf "\n  %s", dep[order[i]]
        print ")"
    }
}

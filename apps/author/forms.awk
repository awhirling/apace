# Read unquoted Apace forms. The host tools use this on compiler-checked
# definitions and on the package profile's restricted source and manifests.
function fail(message) {
    print message > "/dev/stderr"
    failed = 1
    exit 1
}
function parse(line,    i,n,t,word,p) {
    gsub(/[()]/, " & ", line)
    n = split(line,t," ")
    for (i=1; i<=n; i++) {
        word=t[i]
        if (word==")") {
            if (!depth) fail("Unexpected closing parenthesis.")
            p=stack[depth--]
            if (!arity[p]) fail("Empty list.")
            continue
        }
        if (++nodes>524288) fail("Too many source tokens.")
        if (depth) {
            p=stack[depth]
            child[p,++arity[p]]=nodes
        } else roots[++forms]=nodes
        if (word=="(") {
            if (++depth>256) fail("Too many nested lists.")
            stack[depth]=nodes
        } else {
            if (word !~ /^([a-z_][a-z_0-9]*|[0-9]+|@[0-9a-f]+)$/ &&
                !(draft_types && word ~ /^\$[a-z_][a-z_0-9]*$/)) fail("Invalid source atom.")
            atom[nodes]=word
        }
    }
}
function item(p,i) { return atom[child[p,i]] }
function head(p) { return item(p,1) }
function render(p,    s,i) {
    if (!arity[p]) return atom[p]
    s="("
    for (i=1;i<=arity[p];i++) s=s (i==1?"":" ") render(child[p,i])
    return s ")"
}

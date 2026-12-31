# Read one canonical definition after compiler C has checked it. The source
# lists bindings before the body. A binding alone never creates a call.
function dependencies(line, out, types,    i, n, w, name, dst, bound, count) {
    n = split(line, w, " ")
    for (i = 3; i <= n; i++) {
        if (w[i] == "(use") {
            dst = w[i+2]
            sub(/\)$/, "", dst)
            bound[w[i+1]] = dst
            i += 2
        } else if (w[i] == "(call") {
            name = w[++i]
            sub(/\)+$/, "", name)
            if (!(name in bound)) exit 2
            out[++count] = bound[name]
        } else if (types && w[i] ~ /^@/) {
            # A remaining ID names a record in a type or expression.
            dst = w[i]
            sub(/\)+$/, "", dst)
            out[++count] = dst
        }
    }
    return count + 0
}

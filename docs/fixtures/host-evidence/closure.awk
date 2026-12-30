# Derive all obligations before inspecting any APV 4 attempt. The transition
# graph uses the issued rules, even at an edge where a draft would disagree.
function closure(    i,j,k,n,e,after,requests,edges,calls) {
    load_state(initial)
    invariant()
    visited[initial]=1
    graph[n=1]=initial
    for (i=1; i<=n; i++) {
        for (j=1; j<=events; j++) {
            e=eventName[j]
            after=transition(graph[i],e)
            if (!enabled) continue
            edges++
            if (!(after in visited)) {
                if (n>=20000) return 0
                invariant()
                visited[after]=1
                graph[++n]=after
            }
            if (request=="") continue
            calls++
            if (!(request in answer)) {
                if (requests>=40000) return 0
                order[++requests]=request
                answer[request]=wanted
                count[dispatch[e]]++
            } else insist(answer[request]==wanted,"ambiguous request")
        }
    }
    print n,edges,calls,requests
    for (k=1; k<=groups; k++) print group[k],count[k]
    for (i=1; i<=requests; i++) print order[i],answer[order[i]]
    # Include the exact adapter and queue calls in the native cross-check.
    if (workers!="") {
        for (i in cache) print "1:" i ":" cache[i] > workers
        for (i in queues) print "2:" i ":" queues[i] > workers
    }
    return 1
}
END {
    if (!closure()) { print "unknown: closure budget" > "/dev/stderr"; exit 1 }
}

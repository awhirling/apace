# project.apace frames definitions, their immediate parts and file boundaries.
# Use the permanent ID, never a label or a formatting convention, for placement.
BEGIN {
    if (mapping) {
        # Only remap diagnostics about the assembled source. A rejected
        # change can also contain diagnostics referring to its own stdin.
        program = ENVIRON["PROGRAM"] ":"
        name[0] = ENVIRON["CONTEXT"]
        while ((getline line < ARGV[1]) > 0) first[locations++] = line+0
        while ((getline line < ARGV[2]) > 0) name[++names] = line
        while ((getline line < ARGV[3]) > 0) {
            text = substr(line, length(program)+1)
            if (index(line, program)==1 && text ~ /^[0-9]+:/ && text+0>=first[0]) {
                n = text+0
                i = 0
                while (i+1<locations && first[i+1]<=n) ++i
                sub(/^[0-9]+/, n-first[i]+1, text)
                line = name[i] ":" text
            }
            print line
        }
        exit
    }
    RS="\034"; FS="\035"
    if (assemble) {
        print "(apace 0)"
        locations=ENVIRON["PROJECT_WORK"] "/lines"
        line=2
        print line > locations
    }
}
function fail(msg) {
    print msg > "/dev/stderr"
    failed=1
    exit 1
}
function plain(s) { gsub(/\035/,"",s); return s }
function emit(s) {
    if (assemble) {
        printf "%s", s
        line+=gsub(/\n/,"\n",s)
    }
    else if (file) printf "%s", s > destination
}
$0 == "" { next }
$0 == "\036" {
    if (phase!="original") fail("Invalid file boundary.")
    if (assemble) {
        printf "\n"
        line++
        print line > locations
    }
    else if (file) close(destination)
    file++
    if (file>count) fail("Unexpected separator in project source.")
    destination=ENVIRON["PROJECT_WORK"] "/" file
    started=0
    emit("")
    next
}
$0 ~ /^[[:space:]]+$/ { if (phase=="original") emit($0); next }
$0 ~ /^\([[:space:]]*apace[[:space:]]+0[[:space:]]*\)$/ {
    if (phase=="original") {
        if (started++) fail("Expected a single header at the start of each source.")
        # Keep columns and line numbers for a file with its own header.
        if (assemble) gsub(/[^\n]/," ")
        emit($0)
    }
    next
}
{
    if (phase=="original") started=1
    id=$1
    if (!sub(/^\([[:space:]]*(fn|type)[[:space:]]+/, "", id))
        fail("Expected complete fn or type definitions in each source.")
    sub(/[[:space:]]+$/, "", id)
    if (length(id)!=33 || id !~ /^@[0-9a-f]+$/ || (NF!=9 && NF!=5))
        fail("Expected complete definitions with permanent IDs. Use init for a new program.")
    if (assemble) { emit(plain($0)); next }
    if (phase=="base") {
        parts[id]=NF
        for (i=2;i<NF;i+=2) old[id,i]=$i
    } else if (phase=="draft") {
        if (!(id in parts)) {
            if (!into) fail("Choose --into FILE.apace for new definitions.")
            added[id]=1
        } else {
            if (parts[id]!=NF) fail("Definition kind changed: " id)
            for (i=2;i<NF;i+=2)
                if (old[id,i]!=$i) delta[id,i]=$i
        }
    } else if (phase=="compact") {
        if (id in added) extra=extra (extra==""?"":"\n\n") plain($0)
        for (i=2;i<NF;i+=2)
            if ((id,i) in delta) pretty[id,i]=$i
    } else {
        if (parts[id]!=NF) fail("Missing original definition: " id)
        multiline=index($0,"\n")
        for (i=1;i<=NF;i++) {
            if ((id,i) in delta) {
                if (!file) fail("Cannot edit a definition from the read-only context: " id)
                emit(multiline ? pretty[id,i] : delta[id,i])
            } else emit($i)
        }
    }
}
END {
    if (mapping) exit
    if (failed) exit 1
    if (file!=count) fail("Incomplete project source.")
    if (!assemble && extra!="") {
        if (file) close(destination)
        destination=ENVIRON["PROJECT_WORK"] "/" into
        printf "%s%s\n", (into>count?"":"\n\n"), extra >> destination
    }
}

#!/bin/sh
# Rebuild inert APX bytes from the proposed effects source. No APX code runs.
set -eu
umask 077
export LC_ALL=C
dir=docs/fixtures/service-build
work=$(mktemp -d "${TMPDIR:-/tmp}/service-build.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

digest() {
    openssl dgst -sha256 -r "$1" | awk '{ print "h" $1 }'
}
object() {
    printf '%s %s' "$(wc -c < "$1" | tr -d ' ')" "$(digest "$1")"
}

# These are the requested roots. The selected resume comes from the source.
turn=@be1846a3ca87418fb34ed07cef5ed514
commit=@8a8c2c5849bd4b688d9cd2aa03a8c697
source=$dir/writer.apace
test "$(digest "$source")" = h6161224840a3b047b9a457c3a5ccef5864573c1c717e9a0a3fc8b8a2411633ed

# Match the complete three definitions against the published source forms.
# Save source coordinates separately so they cannot affect native layout.
lower() {
    test "$(tail -c 1 "$1" | wc -l)" -eq 1 || return 1
    awk -v turn="$turn" -v commit="$commit" -v out="$work" '
    function reject() { bad=1; exit 1 }
    function position(role, form,    k) {
        k=index(def[role],form)
        if (!k) reject()
        return start[role]+k-1
    }
    NR==FNR { pattern[FNR]=$0; next }
    FNR==1 { if ($0!="(apace 0)") reject(); pos=length($0)+1; next }
    {
        if (FNR>4 || length($2)!=33 || $2!~/^@[0-9a-f]+$/ || $2<=last) reject()
        last=$2
        role=($2==turn ? 0 : ($2==commit ? 1 : 2))
        id[role]=$2
        def[role]=$0
        start[role]=pos
        pos+=length($0)+1
    }
    END {
        if (bad || NR!=8 || FNR!=4 || !id[0] || !id[1] || !id[2]) exit 1
        if (!match(def[0],/\(array u8 [1-9][0-9]*\)/)) reject()
        n=substr(def[0],RSTART+10,RLENGTH-11)
        if (length(n)>3 || n+0>104) reject()
        p=index(def[0],"(effects ")+9
        slots=substr(def[0],p,index(def[0],") (require ")-p)
        rest=slots
        while (rest!="") {
            if (!match(rest,/^\((tx|audit) \(write [1-9][0-9]*\)\)/)) reject()
            part=substr(rest,1,RLENGTH)
            split(part,fields," ")
            name=substr(fields[1],2)
            lim=substr(fields[3],1,length(fields[3])-2)
            if (seen[name]++ || length(lim)>10 || lim+0>4294967295) reject()
            if (name=="tx") { if (lim+0<n+0) reject(); selected=count+0 }
            slotpos[count+0]=position(0,part)
            limit[count+0]=lim
            count++
            rest=substr(rest,length(part)+1)
            if (rest!="") {
                if (substr(rest,1,2)!=" (") reject()
                rest=substr(rest,2)
            }
        }
        if (!seen["tx"]) reject()
        # Replace only the variable fields, including the local use binding.
        form[0]=pattern[4]; form[1]=pattern[3]; form[2]=pattern[2]
        sub(/\(tx \(write 6\)\)/,slots,form[0])
        sub(/\(array u8 6\)/,"(array u8 " n ")",form[0])
        sub(/\(use advance @[0-9a-f]+\)/,"(use advance " id[2] ")",form[0])
        for (i=0;i<3;i++) {
            if (!match(def[i],/\(label [a-z_][a-z_0-9]*\)/)) reject()
            label=substr(def[i],RSTART,RLENGTH)
            sub(/@[0-9a-f]+/,id[i],form[i])
            sub(/\(label [a-z_]+\)/,label,form[i])
            gsub(/\(u32 6\)/,"(u32 " n ")",form[i])
            if (def[i]!=form[i]) reject()
        }
        print "(plan suffix 0 (prefix " n "))"
        for (i=0;i<count;i++) {
            print "(slot " i " write 0 " limit[i] ")"
            print "(slot " i " " slotpos[i] " " (40+8*i) ")" > (out "/slots")
        }
        print "(site 0 " selected " " n " 2)"
        print "(entry 0 " id[0] " suffix 0)"
        print "(entry 1 " id[1] " commit)"
        print "(entry 2 " id[2] " advance)"
        print position(0,"(issue "),position(0,"(resume ") > (out "/origin")
        for (i=0;i<3;i++)
            print i,position(i,"(require "),position(i,"(ensure ") > (out "/checks")
        body=position(0,"(issue ")-start[0]
        print position(0,"(write line"),position(0,"(sub "), \
              start[0]+body+index(substr(def[0],body+1),"(write line")-1, \
              start[0]+body+index(substr(def[0],body+1),"(sub ")-1, \
              position(2,"(add ") > (out "/ops")
    }' "$source" "$1"
}

# Expand a freshly lowered plan. Compute branch displacements after layout.
emit() {
    awk -v out="$work" '
    function le(x,k,    s) {
        if (x<0) x+=256^k
        if (x<0) exit 1
        while (k-- > 0) { s=s sprintf("%02x",x%256); x=int(x/256) }
        if (x) exit 1
        return s
    }
    function word(x) { return le(x,4) }
    BEGIN { pc=0; order=0 }
    NR==FNR {
        gsub(/[()]/,"")
        if ($1=="plan") { n=$5; pad=int((n+3)/4)*4 }
        if ($1=="slot") { slots=slots word(1) word($5); l++ }
        if ($1=="site") site=word($3) word($4)
        if ($1=="entry") { id[$2]=substr($3,2); op[$2]=$4 }
        next
    }
    !NF { next }
    /^[a-z]+$/ {
        label[$1]=pc
        if ($1=="suffix" || $1=="commit" || $1=="advance") phase=order++
        next
    }
    {
        at=pc
        for (i=1;i<=NF;i++) {
            x=$i
            if (x=="N") x=le(n,1)
            else if (x~/^P/) x=le(pad+substr(x,3),1)
            else if (x=="domain") {
                guards[phase]=guards[phase] " " at
                x=le(-pc-4,4)
            } else if (x!~/^[0-9a-f]+$/) { to[pc]=x; x="00" }
            code[pc]=x
            pc+=length(x)/2
        }
        if ($1=="c3" && phase==0 && !issue_return) issue_return=at
    }
    END {
        base=48+8*l
        text=base+84
        print "41505800" word(1) word(1) word(2) word(pc) word(n) word(l) word(1) word(1) word(0)
        print slots site
        for (i=0;i<3;i++) {
            start=label[op[i]]
            past=(i==2 ? pc : label[op[i+1]])
            w=(i==0 ? pad+24 : 20)
            print id[i] word(start) word(w) word(8)
            print "(phase " i " " (base+28*i) " " (text+start) " " (text+past) " " w " 8)" > (out "/phases")
            m=split(guards[i],branches," ")
            for (j=1;j<=m;j++) printf " %d",text+branches[j] > (out "/guards")
            print "" > (out "/guards")
        }
        print (base-8),(text+issue_return) > (out "/issue")
        for (i=0;i<pc;i+=length(code[i])/2) {
            if (!length(code[i])) exit 1
            if (i in to) {
                if (!(to[i] in label) || label[to[i]]-i-1>127) exit 1
                code[i]=le(label[to[i]]-i-1,1)
            }
            printf "%s",code[i]
        }
        print ""
    }' "$work/plan" "$dir/x86_64.txt" > "$work/hex"
    xxd -r -p "$work/hex" > "$work/image"
}

rebuild() {
    printf '(apb 1 (source %s) (turn %s) (commit %s) (lower suffix 0 reference) (emit service_x86_64 0 reference) (checks prefix 0))\n' \
        "$(object "$1")" "$turn" "$commit" > "$work/recipe"
    lower "$1" > "$work/plan" || return 1
    emit
    {
        cat "$work/recipe"
        printf '(products (plan %s) (image %s))\n' "$(object "$work/plan")" "$(object "$work/image")"
        cat "$work/slots"
        printf '(issue 0 %s %s)\n' "$(cat "$work/origin")" "$(cat "$work/issue")"
        cat "$work/phases"
        read -r expected_range expected_sub offered_range offered_sub plus < "$work/ops"
        while read -r phase requirement guarantee; do
            IFS= read -r guards <&3
            printf '(retain %s %s 67%s)\n' "$phase" "$requirement" "$guards"
            case $phase in
                0)
                    printf '(omit 0 %s suffix_result)\n' "$guarantee"
                    printf '(inside 0 %s %s)\n' "$expected_range" "$guarantee"
                    printf '(inside 0 %s %s)\n' "$expected_sub" "$guarantee"
                    printf '(host 0 %s write_range)\n' "$offered_range"
                    printf '(omit 0 %s remaining)\n' "$offered_sub" ;;
                1)  printf '(omit 1 %s commit_result)\n' "$guarantee" ;;
                2)  printf '(omit 2 %s resume_result)\n' "$guarantee"
                    printf '(omit 2 %s checked_sum)\n' "$plus" ;;
            esac
        done < "$work/checks" 3< "$work/guards"
    } > "$work/record"
}

# Compare a candidate record, plan and image with the independent build.
compare_build() {
    head -n 1 "$1" > "$work/request"
    if ! cmp -s "$work/recipe" "$work/request"; then echo recipe
    elif ! cmp -s "$work/plan" "$2"; then echo plan
    elif ! cmp -s "$work/image" "$3"; then echo image
    elif ! cmp -s "$work/record" "$1"; then echo record
    else echo reproduced
    fi
}

expect_stage() {
    stage=$(compare_build "$2" "$3" "$4")
    if [ "$stage" != "$1" ]; then
        printf 'Expected %s, got %s for %s\n' "$1" "$stage" "$2" >&2
        exit 1
    fi
}

# Read expected products only after building.
rebuild "$source"
xxd -r -p docs/fixtures/service/writer.apx.hex > "$work/original"
expect_stage reproduced "$dir/writer.apb" "$dir/writer.plan" "$work/original"

# Keep the image and its digest unchanged. Independently alter each report.
for edit in 's/ 306 315)/ 315)/' 's/ 32 8)/ 36 8)/' '/checked_sum/d' 's/1820 48/1821 48/'; do
    sed "$edit" "$dir/writer.apb" > "$work/other"
    expect_stage record "$work/other" "$dir/writer.plan" "$work/original"
done

# A label changes the source identity and coordinates only.
sed 's/(label flush_reply)/(label flush_output)/' "$source" > "$work/variant"
rebuild "$work/variant"
expect_stage recipe "$dir/writer.apb" "$dir/writer.plan" "$work/original"
cmp "$work/plan" "$dir/writer.plan"
cmp "$work/image" "$work/original"

# The wider declaration changes exactly one byte, with an unchanged site.
sed 's/(tx (write 6))/(tx (write 8))/' "$source" > "$work/variant"
rebuild "$work/variant"
sed 's/(slot 0 write 0 6)/(slot 0 write 0 8)/' "$dir/writer.plan" > "$work/wide"
cmp "$work/plan" "$work/wide"
cp "$work/original" "$work/wide"
printf '\010' | dd of="$work/wide" bs=1 seek=44 conv=notrunc 2>/dev/null
cmp "$work/image" "$work/wide"

# An unused slot shifts the destination, entries and all file offsets.
sed 's/(effects /(effects (audit (write 12)) /' "$source" > "$work/variant"
rebuild "$work/variant"
grep -Fxq '(site 0 1 6 2)' "$work/plan"
grep -Fxq '(phase 0 64 158 200 32 8)' "$work/record"
test "$(xxd -p -s 40 -l 24 "$work/image")" = 010000000c00000001000000060000000100000006000000
tail -c 191 "$work/original" > "$work/text"
tail -c 191 "$work/image" | cmp - "$work/text"

# Redirect the site to the in-range audit slot, then refresh both digests.
# A self-consistent report must still disagree with the source lowering.
sed 's/(site 0 1 6 2)/(site 0 0 6 2)/' "$work/plan" > "$work/redirected"
cp "$work/image" "$work/changed"
printf '\000' | dd of="$work/changed" bs=1 seek=56 conv=notrunc 2>/dev/null
sed "s/$(digest "$work/image")/$(digest "$work/changed")/" "$work/record" > "$work/other"
expect_stage image "$work/other" "$work/plan" "$work/changed"
sed "s/$(digest "$work/plan")/$(digest "$work/redirected")/" "$work/other" > "$work/both"
expect_stage plan "$work/both" "$work/redirected" "$work/changed"

# A new continuation ID must reach its entry. A stale binding fails below.
sed 's/@70a3d/@71a3d/g' "$source" > "$work/variant"
rebuild "$work/variant"
cp "$work/original" "$work/changed"
printf '\161' | dd of="$work/changed" bs=1 seek=112 conv=notrunc 2>/dev/null
cmp "$work/image" "$work/changed"

# Exercise both ends of the addressing range and a padding transition.
for n in 1 8 9 104; do
    sed "s/(array u8 6)/(array u8 $n)/g; s/(u32 6)/(u32 $n)/g; s/(write 6)/(write $n)/" \
        "$source" > "$work/variant"
    rebuild "$work/variant"
    w=$(( (n+3)/4*4+24 ))
    grep -Fxq "(phase 0 56 150 192 $w 8)" "$work/record"
    test "$(xxd -p -s 76 -l 1 "$work/image")" = "$(printf '%02x' "$w")"
done

for edit in 's/(write 6)/(write 5)/' 's/(use advance @70/(use advance @71/' \
            's/(resume advance sent)/(resume advance (u32 0))/' \
            's/(pair cursor again)/(pair cursor complete)/' \
            's/(array u8 6)/(array u8 105)/' 's/(write 6)/(write 4294967296)/'; do
    sed "$edit" "$source" > "$work/invalid"
    if lower "$work/invalid" > "$work/rejected"; then
        printf 'Accepted unsupported source edit %s\n' "$edit" >&2
        exit 1
    fi
done
printf 'APB 1 reproduced the plan, 331-byte writer image and full check report.\n'

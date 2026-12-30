#!/bin/sh
# Independent replay for the fixed writer. Treat APX and APV as inert data.
set -eu
umask 077
export LC_ALL=C
dir=docs/fixtures/service-evidence
work=$(mktemp -d "${TMPDIR:-/tmp}/service-evidence.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

digest() {
    openssl dgst -sha256 -r "$1" | awk '{ print "h" $1 }'
}

# The source equations below are specific to these definitions.
src=$(digest docs/fixtures/service-build/writer.apace)
test "$src" = h6161224840a3b047b9a457c3a5ccef5864573c1c717e9a0a3fc8b8a2411633ed
turn=@be1846a3ca87418fb34ed07cef5ed514
commit=@8a8c2c5849bd4b688d9cd2aa03a8c697
xxd -r -p docs/fixtures/service/writer.apx.hex > "$work/base"
test "$(digest "$work/base")" = ha0bb00ff3ce6a8feb8f1f382d8c2d172c08ac587c4d7e27d0131e7dc21636c34

# Select the subject first. No plan, build report or emitter is consulted.
replay() {
    header="(apv 1 (source $src) (image $(digest "$1")) (turn $turn) (commit $commit) (model prefix_x86_64 0))"
    xxd -p -c 1 "$1" > "$work/bytes"
    shift
    test "$#" -ge 1 && test "$#" -le 16 || return 1
    for file do
        if [ "$(wc -c < "$file")" -gt 4096 ] || [ "$(tail -c 1 "$file" | wc -l)" -ne 1 ]; then
            echo malformed
            return
        fi
    done
    awk -v header="$header" '
    function stop_with(reason) { finished=1; print reason; exit }
    function word(i) {
        return b[i]+256*b[i+1]+65536*b[i+2]+16777216*b[i+3]
    }
    function signed(x, width) { return x>=width/2 ? x-width : x }
    function layout(    i,j) {
        # Match the complete fixed directory and the five fault sites.
        if (size!=331 || word(-140)!=5787713 || word(-136)!=1 || word(-132)!=1 ||
            word(-128)!=2 || word(-124)!=191 || word(-120)!=6 || word(-116)!=1 ||
            word(-112)!=1 || word(-108)!=1 || word(-104)!=0 || word(-100)!=1 ||
            word(-96)!=6 || word(-92)!=0 || word(-88)!=6) stop_with("binding")
        ids[0]="be1846a3ca87418fb34ed07cef5ed514"
        ids[1]="8a8c2c5849bd4b688d9cd2aa03a8c697"
        ids[2]="70a3d476cf704d909f3546336d13a7cb"
        start[0]=10; start[1]=52; start[2]=160; start[3]=191
        for (i=0;i<3;i++) {
            j=28*i-84
            if (substr(hex,2*(140+j)+1,32)!=ids[i] || word(j+16)!=start[i] ||
                word(j+20)!=(i==0 ? 32 : 20) || word(j+24)!=8) stop_with("binding")
        }
        if (substr(hex,281,20)!="0f0b0f0b0f0b0f0b0f0b") stop_with("binding")
    }

    # Decode the supported leaf instructions linearly. All PCs are text offsets.
    function decode(    i,op,modrm,n,j,k,phase) {
        for (phase=0;phase<3;phase++) {
            for (i=start[phase];i<start[phase+1];i+=n) {
                op=b[i]; modrm=b[i+1]
                n=3
                if (op==195) n=1                                      # ret
                else if (op==116) { n=2; target[i]=i+n+signed(modrm,256) }
                else if (op==15 && (modrm==130 || modrm==133 || modrm==134 || modrm==135)) {
                    n=6; target[i]=i+n+signed(word(i+2),modulus)
                } else if (op==185) n=5                               # mov ecx, imm32
                else if ((op==57 && modrm==200) || (op==133 && modrm==210) ||
                         (op==41 && modrm==193)) n=2                  # cmp, test, sub
                else if (op==131 && modrm>=248 && modrm<=250) n=3    # cmp reg, imm8
                else if ((op==139 && (modrm==69 || modrm==77 || modrm==85)) ||
                         (op==137 && (modrm==69 || modrm==77)) ||
                         (op==199 && modrm==69) || (op==3 && modrm==69)) {
                    if (op==199) n=7
                    addr[i]=signed(b[i+2],256)
                } else stop_with("unsupported")
                if (i+n>start[phase+1]) stop_with("unsupported")
                after[i]=i+n
                owner[i]=phase
            }
        }
        for (k in target) {
            j=target[k]
            if (j!=0 && (!(j in owner) || owner[j]!=owner[k])) stop_with("unsupported")
        }
    }

    # Initial register values and the message bytes are arbitrary. Decline
    # paths that need them. Keep only defined EAX, ECX, EDX, CF and ZF.
    function run(phase,x,y,z,    m,reg,pc,steps,op,d,idx,a,take,cf,zf,valid,i,out,width) {
        width=(phase==0 ? 32 : 20)
        m[0]=x; m[4]=y; m[8]=z
        for (i=12;i<width;i+=4) m[i]=0
        pc=start[phase]; trace=""; peak=0
        for (steps=0;steps<64;steps++) {
            if (!(pc in owner) || owner[pc]!=phase) stop_with("unsupported")
            op=b[pc]; d=b[pc+1]
            if (op==195) {
                for (i=12;i<width;i+=4) out=out (i==12 ? "" : " ") sprintf("%.0f",m[i])
                return out
            }
            if (pc in target) {
                if (!valid) stop_with("unsupported")
                take=(op==116 ? zf : d==130 ? cf : d==133 ? !zf : d==134 ? cf || zf : !cf && !zf)
                pc=(take ? target[pc] : after[pc])
                trace=trace pc " "
                continue
            }
            if (pc in addr) {
                a=addr[pc]; idx=(d-69)/8
                if (a<0 || a%4 || a+4>width || (phase==0 && a<8)) stop_with("unsupported")
                if (a+4>peak) peak=a+4
                if (op==139) reg[idx]=m[a]
                else if (op==3) {
                    if (!(0 in reg)) stop_with("unsupported")
                    cf=(reg[0]+m[a]>=modulus)
                    reg[0]=(reg[0]+m[a])%modulus; zf=(reg[0]==0); valid=1
                } else {
                    if (a<12 || (op==137 && !(idx in reg))) stop_with("unsupported")
                    m[a]=(op==137 ? reg[idx] : word(pc+3))
                }
            } else if (op==185) reg[1]=word(pc+1)
            else {
                if (op==131) {
                    idx=d-248
                    if (!(idx in reg)) stop_with("unsupported")
                    a=(signed(b[pc+2],256)+modulus)%modulus
                    cf=(reg[idx]<a); zf=(reg[idx]==a)
                } else if (op==133) {
                    if (!(2 in reg)) stop_with("unsupported")
                    cf=0; zf=(reg[2]==0)
                } else {
                    if (!(0 in reg) || !(1 in reg)) stop_with("unsupported")
                    zf=(reg[0]==reg[1])
                    if (op==57) cf=(reg[0]<reg[1])
                    else { cf=(reg[1]<reg[0]); reg[1]=(reg[1]-reg[0]+modulus)%modulus }
                }
                valid=1
            }
            pc=after[pc]
        }
        stop_with("unsupported")
    }

    # Each path must cover a whole group. Match a concrete counterexample
    # only at the named input and after matching every preceding phase.
    function check_path(k,cursor,p,status,got,want,answer,    f,h,j,v,words) {
        for (f=1;f<=files;f++) {
            h=f SUBSEP k
            if (h in witness) {
                if (wcursor[h]==cursor && reply[h]==answer && result[h]==got && got!=want)
                    refuted=k
            } else if (h in proof && !failed[h]) {
                words=""
                for (j=1;j<=arity[k];j++) {
                    v=term[h,j]
                    if (v=="s") v=cursor
                    else if (v=="left") v=6-cursor
                    else if (v=="r") v=cursor+p
                    else if (v=="status") v=status
                    words=words (j==1 ? "" : " ") v
                }
                if (got!=want || words!=want || trace!=successors[h] || peak!=high[h] || depth[h]!=8)
                    failed[h]=1
                else passed[h]++
            }
        }
        return got==want
    }
    function settle(s,p,status,    r,answer,k,got,want) {
        r=s+p
        answer=(status==1 ? "advanced " p : name[status])
        got=run(2,s,status,p)
        if (!check_path(3,s,p,status,got,r " " status,answer)) return
        k=(status==1 ? (r==6 ? 5 : 4) : status+4)
        want=(r==6 ? "0 0" : r " " (status<=2 ? 1 : 2))
        got=run(1,s,r,status)
        check_path(k,s,p,status,got,want,answer)
    }
    function cover(    s,p,a,k,f,h,got,total) {
        for (s=0;s<6;s++) {
            got=run(0,0,0,s)
            if (!check_path(1,s,0,0,got,"1 0 " s " " (6-s) " " s,"none")) continue
            for (p=1;p<=6-s;p++) settle(s,p,1)
            for (a=2;a<=4;a++) settle(s,0,a)
        }
        got=run(0,0,0,6)
        if (check_path(2,6,0,0,got,"0 6 0 0 0","none")) {
            got=run(1,6,6,0)
            check_path(9,6,0,0,got,"0 0","none")
        }
        for (k=1;k<=9;k++) for (f=1;f<=files;f++) {
            h=f SUBSEP k
            if (passed[h]==required[k] && !failed[h]) established[k]=1
        }
        if (refuted) stop_with("refuted " key[refuted])
        total=(established[2] && established[9] ? 1 : 0)
        if (established[1] && established[3])
            for (k=4;k<=8;k++) if (established[k]) total+=required[k]
        print (total==40 ? "established" : "unknown"),total "/40"
    }
    function number(s) {
        if (s!~/^(0|[1-9][0-9]*)$/ || length(s)>10 || s+0>=modulus) stop_with("malformed")
        return s+0
    }
    function parse(line,    k,prefix,h,t,n,j,v,row,terms,msg) {
        for (k=1;k<=9;k++) {
            prefix="(evidence 0 (for (" key[k] ")) "
            if (index(line,prefix)==1) break
        }
        if (k>9 || k<=last) stop_with("malformed")
        last=k; h=files SUBSEP k
        line=substr(line,length(prefix)+1)
        gsub(/[()]/,"",line)
        n=split(line,t," ")
        if (t[1]=="by") {
            j=5
            while (j<=n && t[j]!="host") {
                successors[h]=successors[h] number(t[j]) " "
                j++
            }
            if (j>n || j>68) stop_with("malformed")
            j+=2
            for (v=1;v<=arity[k];v++) {
                term[h,v]=t[j]
                if (t[j]!~/^(s|left|r|status)$/) number(t[j])
                if (k<=2 && (t[j]=="r" || t[j]=="status")) stop_with("malformed")
                terms=terms " " t[j++]
            }
            high[h]=number(t[j+1]); depth[h]=number(t[j+3])
            row="(by (path 0 (next " successors[h] "host) (words" terms ") (workspace " high[h] ") (stack " depth[h] "))))"
            proof[h]=1
        } else if (t[1]=="counterexample") {
            for (j=5;j<=10;j++) {
                if (number(t[j])>255) stop_with("malformed")
                msg=msg " " t[j]
            }
            wcursor[h]=number(t[12])
            reply[h]=t[14]; j=15
            if (reply[h]=="advanced") { number(t[j]); reply[h]=reply[h] " " t[j++] }
            else if (reply[h]!~/^(none|blocked|closed|denied)$/) stop_with("malformed")
            for (j++;j<=n;j++) { number(t[j]); terms=terms " " t[j] }
            result[h]=substr(terms,2)
            if (split(result[h],t," ")!=arity[k]) stop_with("malformed")
            row="(counterexample (witness 0 (message" msg ") (cursor " wcursor[h] ") (reply " reply[h] ") (words" terms "))))"
            witness[h]=1
        } else stop_with("malformed")
        if ($0!=prefix row) stop_with("malformed")
    }
    BEGIN {
        modulus=4294967296
        CONVFMT="%.0f"
        split("turn issue|turn done|resume 0|commit partial|commit final|commit blocked|commit closed|commit denied|commit idle",key,"[|]")
        # Derive group sizes from the source before running any candidate.
        for (s=0;s<6;s++) {
            required[1]++
            required[3]+=6-s+3
            required[4]+=6-s-1
            for (k=5;k<=8;k++) required[k]++
        }
        required[2]=1; required[9]=1
        for (k=1;k<=9;k++) arity[k]=(k<=2 ? 5 : 2)
        name[2]="blocked"; name[3]="closed"; name[4]="denied"
        digits="0123456789abcdef"
    }
    NR==FNR {
        hex=hex $1
        b[size-140]=16*(index(digits,substr($1,1,1))-1)+index(digits,substr($1,2,1))-1
        size++
        next
    }
    FNR==1 {
        if ($0!=header) stop_with("subject")
        last=0; files++
        next
    }
    { parse($0) }
    END {
        if (finished) exit
        layout()
        decode()
        cover()
    }' "$work/bytes" "$@"
}

expect() {
    expected=$1
    shift
    actual=$(replay "$@")
    if [ "$actual" != "$expected" ]; then
        printf 'Expected %s, got %s for %s\n' "$expected" "$actual" "$*" >&2
        exit 1
    fi
}

base=$work/base
all=$dir/writer.apv
expect 'established 40/40' "$base" "$all"

# Partial files combine only through independently checked obligations.
sed '/(commit denied)/d' "$all" > "$work/rest"
sed -n '1p; /(commit denied)/p' "$all" > "$work/denied"
expect 'unknown 34/40' "$base" "$work/rest"
expect 'unknown 34/40' "$base" "$work/rest" "$work/rest"
expect 'established 40/40' "$base" "$work/rest" "$work/denied"
head -n 1 "$all" > "$work/header"
expect 'unknown 0/40' "$base" "$work/header"

# A wrong successor, result, workspace or stack cannot choose the execution.
sed 's/next 22 24/next 22 48/' "$all" > "$work/bad"
expect 'unknown 1/40' "$base" "$work/bad"
sed 's/words r status/words r 1/' "$all" > "$work/bad"
expect 'unknown 1/40' "$base" "$work/bad"
expect 'established 40/40' "$base" "$work/bad" "$all"
sed '/(commit partial)/s/workspace 20/workspace 12/' "$all" > "$work/bad"
expect 'unknown 25/40' "$base" "$work/bad"
sed '/(turn done)/s/stack 8/stack 0/' "$all" > "$work/bad"
expect 'unknown 39/40' "$base" "$work/bad"
sed '/(commit denied)/p' "$all" > "$work/bad"
expect malformed "$base" "$work/bad"
sed 's/(resume 0)/(resume 00)/' "$all" > "$work/bad"
expect malformed "$base" "$work/bad"

# Make each candidate locally, then bind it to its own evidence.
edit() {
    cp "$base" "$work/$1"
    printf '%b' "$3" | dd of="$work/$1" bs=1 seek="$2" conv=notrunc 2>/dev/null
    expect subject "$work/$1" "$all"
    expect subject "$base" "$dir/$1.apv"
    expect "refuted $4" "$work/$1" "$dir/$1.apv"
}
edit short    175 '\005' 'turn issue'
edit status   326 '\010' 'resume 0'
edit complete 288 '\000' 'commit final'

# Unchanged output, an impossible answer, or an invented result is no witness.
sed 's/advanced 2/advanced 1/; s/5 2/4 1/' "$dir/status.apv" > "$work/bad"
expect 'unknown 0/40' "$work/status" "$work/bad"
sed 's/advanced 2/advanced 4/; s/5 2/7 4/' "$dir/status.apv" > "$work/bad"
expect 'unknown 0/40' "$work/status" "$work/bad"
sed 's/words 6 1/words 6 2/' "$dir/complete.apv" > "$work/bad"
expect 'unknown 0/40' "$work/complete" "$work/bad"

# In a separately selected image, let the carry branch fall through.
# All legal submissions still agree. This proof cannot certify that guard.
cp "$base" "$work/carry"
dd if=/dev/zero of="$work/carry" bs=1 seek=308 count=4 conv=notrunc 2>/dev/null
expect subject "$work/carry" "$all"
sed "s/$(digest "$base")/$(digest "$work/carry")/" "$all" > "$work/rebound"
expect 'established 40/40' "$work/carry" "$work/rebound"

printf 'APV 1 writer replay passed 40 cases, partial coverage and three counterexamples.\n'

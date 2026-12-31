#!/bin/sh
# Check the same file-mode inspector before or after installing the tools.
set -eu
umask 077
export LC_ALL=C
if [ "$#" != 1 ] || [ ! -x "$1" ]; then
    echo "Usage: $0 PATH_TO_APACE_INSPECT" >&2
    exit 2
fi
case $1 in /*) inspect=$1 ;; *) inspect=$PWD/$1 ;; esac
suite=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
fixtures=$suite/../../../docs/fixtures
work=$(mktemp -d "${TMPDIR:-/tmp}/inspect-json.XXXXXXXX")
work=$(CDPATH='' cd -P "$work" && pwd)
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
cd "$work"
check() {
    "$inspect" --json "$1" <&- > actual 2> error
    test ! -s error
    cmp expected actual
    "$inspect" --json - < "$1" > actual 2> error
    test ! -s error
    cmp expected actual
}
reject() {
    want=$1
    shift
    code=0
    "$inspect" --json "$@" > actual 2> error || code=$?
    test "$code" = "$want"
    test ! -s actual
    cmp expected error
}
patch() {
    printf '%s' "$3" | xxd -r -p | dd of="$1" bs=1 seek="$2" conv=notrunc 2>/dev/null
}
xxd -r -p "$fixtures/reverse.apx.hex" > ./--json
cat > expected <<'END'
{"format":"APX","version":0,"arch":"x86-64","interface":"exchange/0","run":"@be55317a27744f08a522b08f10bb2f76","entry":485,"input":2,"output":2,"workspace":60,"stack":16,"effects":[]}
END
check ./--json
"$inspect" --json < ./--json > actual
cmp expected actual
xxd -r -p "$fixtures/service/writer.apx.hex" > writer
cat > expected <<'END'
{"format":"APX","version":1,"arch":"x86-64","interface":"service/0","progress":"prefix/0","message":6,"text":191,"slots":[{"index":0,"protocol":"write/0","limit":6}],"sites":[{"index":0,"slot":0,"limit":6,"resume":2}],"entries":[{"role":"turn","id":"@be1846a3ca87418fb34ed07cef5ed514","start":10,"end":52,"workspace":32,"stack":8},{"role":"commit","id":"@8a8c2c5849bd4b688d9cd2aa03a8c697","start":52,"end":160,"workspace":20,"stack":8},{"role":"resume","id":"@70a3d476cf704d909f3546336d13a7cb","start":160,"end":191,"workspace":20,"stack":8}]}
END
check writer
head -c 330 writer > truncated
printf 'Invalid APX image\n' > expected
reject 1 truncated
patch writer 4 02
printf 'Unsupported APX image\n' > expected
reject 1 writer

# Each table spans many writes. Derive the oracle from the fixture's rows.
awk -v image=service -v slots=1024 -v sites=1024 -f "$suite/apx/tables.awk" > rows
awk '
    $1 == "message" {
        printf "{\"format\":\"APX\",\"version\":1,\"arch\":\"x86-64\",\"interface\":\"service/0\",\"progress\":\"prefix/0\",\"message\":%s,\"text\":%s,\"slots\":[", $2, $5
    }
    $1 == "slot" {
        printf "%s{\"index\":%s,\"protocol\":\"write/0\",\"limit\":%s}", ($2 ? "," : ""), $2, $6
    }
    $1 == "site" {
        printf "%s{\"index\":%s,\"slot\":%s,\"limit\":%s,\"resume\":%s}", ($2 ? "," : "],\"sites\":["), $2, $4, $7, $11
    }
    $1 == "turn" || $1 == "commit" || $1 == "resume" {
        split(substr($3, 6, length($3)-6), extent, ",")
        printf "%s{\"role\":\"%s\",\"id\":\"%s\",\"start\":%s,\"end\":%s,\"workspace\":%s,\"stack\":%s}", ($1 == "turn" ? "],\"entries\":[" : ","), $1, $2, extent[1], extent[2], $5, $7
    }
    END { print "]}" }
' rows > expected
check service

awk -v image=object -f "$suite/macho/fixtures.awk"
# Both names can fill their 16 bytes and every character can require escaping.
patch object 104 222222222222222222222222222222225c5c5c5c5c5c5c5c5c5c5c5c5c5c5c5c
cat > expected <<'END'
{"format":"Mach-O","bits":64,"arch":"arm64","kind":"object","sections":[{"segment":"\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\","section":"\"\"\"\"\"\"\"\"\"\"\"\"\"\"\"\"","offset":288,"size":8,"relocations":1},{"segment":"__DATA","section":"__bss","offset":null,"size":1,"relocations":0}]}
END
check object
patch object 104 01
printf 'Invalid Mach-O input\n' > expected
reject 1 object
awk -v image=executable -f "$suite/macho/fixtures.awk"
cat > expected <<'END'
{"format":"Mach-O","bits":64,"arch":"arm64","kind":"executable","entry_offset":288,"sections":[{"segment":"__TEXT","section":"__text","offset":288,"size":8,"relocations":0}]}
END
check executable
awk -v image=table -v commands=1024 -v sections=1024 -f "$suite/macho/fixtures.awk" > rows
awk '
    NR == 1 { printf "{\"format\":\"Mach-O\",\"bits\":64,\"arch\":\"arm64\",\"kind\":\"object\",\"sections\":["; next }
    {
        split($1, names, ",")
        printf "%s{\"segment\":\"%s\",\"section\":\"%s\",\"offset\":%s,\"size\":%s,\"relocations\":%s}", (NR == 2 ? "" : ","), names[1], names[2], substr($2, 6), $3, $5
    }
    END { print "]}" }
' rows > expected
check table

# Ignore a non-load header before the first load. Keep all 64 address bits.
xxd -r -p "$fixtures/reverse.hex" > elf
cp elf wide
patch wide 64 00000000
patch wide 24 efcdab89674523f1
cat > expected <<'END'
{"format":"ELF","bits":64,"arch":"x86-64","entry":"0xf123456789abcdef","segments":[{"permissions":"rw-","offset":"0x0000000000000000","address":"0x0000000010000000","file_size":"0x0000000000000000","memory_size":"0x000000000000003c"}]}
END
truncate -s 16777216 wide
check wide
printf x >> wide
printf 'The file exceeds 16 MiB.\n' > expected
reject 64 wide
: > expected
reject 64 - < wide
head -c 64 elf > many
patch many 56 8000
dd if=elf of=one bs=1 skip=64 count=56 2>/dev/null
awk 'BEGIN { for (i=0; i<128; i++) print "one" }' | xargs cat >> many
awk 'BEGIN {
    printf "{\"format\":\"ELF\",\"bits\":64,\"arch\":\"x86-64\",\"entry\":\"0x0000000000400638\",\"segments\":["
    for (i=0; i<128; i++)
        printf "%s{\"permissions\":\"r-x\",\"offset\":\"0x0000000000000000\",\"address\":\"0x0000000000400000\",\"file_size\":\"0x00000000000006cd\",\"memory_size\":\"0x00000000000006cd\"}", (i ? "," : "")
    print "]}"
}' > expected
check many
head -c 7231 many > short
printf 'Invalid or unsupported ELF64 input\n' > expected
reject 1 short
printf 'Usage: apace-inspect [--json] [FILE|-]\n' > expected
reject 64 --json
reject 64 elf extra
printf 'Could not read a regular file.\n' > expected
reject 65 missing
code=0
"$inspect" --json elf >&- 2> error || code=$?
test "$code" = 65
test ! -s error
echo 'JSON reports matched APX, Mach-O and ELF fixtures and rejection cases.'

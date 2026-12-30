#!/bin/sh
# Make a long catalog without replaying every prefix on the way there.
set -eu
umask 077
export LC_ALL=C
if [ "$#" != 1 ] || [ ! -x "$1" ]; then
    echo "Usage: $0 NATIVE_ACCORD" >&2
    exit 2
fi
case $1 in /*) ac=$1 ;; *) ac=$PWD/$1 ;; esac
work=$(mktemp -d "${TMPDIR:-/tmp}/accord-long.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
work=$(CDPATH='' cd -P "$work" && pwd)
cd "$work"
mkdir tree db
project=$("$ac" id)
author=$("$ac" id)
snap=$("$ac" snapshot db tree)
catalog=db/objects/.checkpoints-$project/catalog
"$ac" checkpoint db "$project" "$snap" --parent none --author "$author" --event "$("$ac" id)" > first
head=$("$ac" head db "$project")
submit() {
    "$ac" checkpoint db "$project" "$snap" --parent "$head" --author "$author" --event "$(printf '@%032d' "$1")"
}
submit 2 > second
tail -n +2 "$catalog" > start
template=$(tail -n 1 start)
# Give each unchanged receipt a different event ID. Keep their exact order.
awk '{
    for(i=3; i<=2049; i++) {
        name=sprintf("row-%04d",i)
        line=$0
        if (!sub(/event @[a-f0-9]+/,sprintf("event @%032d",i),line)) exit 1
        print line >name
        close(name)
    }
}' "db/objects/$template"
if command -v sha256sum >/dev/null; then
    sha256sum row-* > digests
else
    shasum -a 256 row-* > digests
fi
awk '{
    if ((getline line < $2)!=1) exit 1
    close($2)
    key=length(line)+1 " h" $1
    path="db/objects/" key
    print line >path
    close(path)
    print key
}' digests > keys
test "$(wc -l < keys)" -eq 2047
chmod 400 db/objects/[0-9]*
install_count() {
    { cat start; head -n "$(($1-2))" keys; } > payload
    { "$ac" key payload; cat payload; } > next
    chmod 400 next
    mv -f next "$catalog"
}
report() {
    test "$("$ac" verify-history db "$project" ${3-})" = \
        "{\"head\":\"$head\",\"events\":$1,\"revisions\":1,\"reused\":$2,\"replayed\":$(($1-$2))}"
}
reject() {
    if "$@" > out 2> err; then
        echo "Unexpected success for $*" >&2
        exit 1
    fi
    test ! -s out
    test -s err
}
install_count 999
report 999 2
install_count 2047
report 2047 999
submit 2048 > last
report 2048 2048
report 2048 0 --full
cp "$catalog" good
submit 2048 > retry
cmp last retry
submit 2 > retry
cmp second retry
reject submit 2049
grep -Fq 2048 err
cmp good "$catalog"
install_count 2049
reject "$ac" head db "$project"
reject "$ac" log db "$project"
mv -f good "$catalog"
test "$("$ac" head db "$project")" = "$head"
echo '2,048 events, long cache prefixes, overflow rejection and exact retries passed.'

#!/bin/bash
# key-qube.sh and arkenoi-qubes-repo on a real Qubes system, with a key that is
# thrown away. In dom0 of a machine for tests, as the normal user, from a copy
# of this repository. Nobody has to be there. Takes about 10 minutes:
#
#   test/on-qubes.sh TEMPLATE     a plain Debian template that can get packages;
#                                 only a clone of it is changed
#   test/on-qubes.sh remove       removes what a run that failed has left
#
# It makes the qubes pkgtest-template, pkgtest-key and pkgtest-build, all
# without a network, and removes them at the end. dom0 itself stays as it is.
set -euo pipefail
G=$(cd "$(dirname "$0")/.." && pwd)
T=pkgtest-template K=pkgtest-key B=pkgtest-build
[ $# = 1 ] || { sed -n '2,/^set /s/^# \{0,1\}//p' "$0" | sed '$d'; exit 2; }
there() { qvm-check --quiet "$1" 2> /dev/null; }
clear_() {
    local q
    for q in $K $B $T; do
        there $q || continue
        qvm-shutdown --wait $q 2> /dev/null || qvm-kill $q || true
        qvm-remove --force $q
    done
}
if [ "$1" = remove ]; then clear_; exit 0; fi
for q in $K $B $T; do ! there $q || { echo "there is a qube $q: $0 remove" >&2; exit 1; }; done
in_() { qvm-run --pass-io --no-gui "$@" < /dev/null; }
n=0
check() { local what=$1; shift; if "$@"; then n=$((n + 1)); echo "ok   $what"; else echo "FAIL $what (the qubes stay, see: $0 remove)"; exit 1; fi; }
not() { ! "$@"; }
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
cd "$W"

echo "== the key's qube"
qvm-clone "$1" $T
qvm-prefs $T netvm ''
t=$SECONDS
"$G/key-qube.sh" make $T $K
echo "     $((SECONDS - t)) s"
key=$(qvm-features $K package-key)
check "it has a key" test -n "$key"
check "  and no network" test -z "$(qvm-prefs $K netvm | sed 's/^None$//')"
check "it is off" not qvm-check --quiet --running $K
check "the public key is in dom0, and only that" sh -c 'grep -q "BEGIN PGP PUBLIC" package-key.asc && ! grep -q PRIVATE package-key.asc'

echo "== packages from another qube, signed"
qvm-create --class AppVM --template $T --label gray $B
qvm-prefs $B netvm ''
tar -cf in.tar -C "$G" shared -C "$W" package-key.asc
qvm-run --pass-io --no-gui $B 'mkdir ~/w && tar -C ~/w -xf -' < in.tar
in_ $B 'cd ~/w && shared/make.sh package-key.asc new' > /dev/null
home=$(in_ $B 'echo ~/w')
check "it says no" not sh -c "echo n | '$G/key-qube.sh' sign $B $home/new $home/site $K > said 2>&1"
check "  since nothing was agreed to" grep -q "nothing signed" said
sleep 1       # its directory has the time in its name
"$G/key-qube.sh" sign $B "$home/new" "$home/site" $K <<< y | tee said
site=$(sed -n "s/^The signed site is in $B://p" said)
check "there is a signed site" test -n "$site"
check "the key's qube is off again" not qvm-check --quiet --running $K
in_ $B "cd $site && tar -cf - ." > site.tar
mkdir site db
tar -C site --no-same-owner -xf site.tar
rpmkeys --dbpath "$W/db" --import package-key.asc
check "dom0's rpm takes the rpm" sh -c "rpmkeys --dbpath '$W/db' --define '_pkgverify_level all' -K site/rpm/*.rpm | grep -q 'digests signatures OK'"

echo "== in a template"
qvm-run --pass-io --no-gui -u root $T 'cat > /var/tmp/r.deb' < "$(ls site/deb/arkenoi-qubes-repo_*_all.deb)"
in_ -u root $T 'apt-get -q update > /dev/null && apt-get -yq install --no-install-recommends /var/tmp/r.deb' > said 2>&1 || { tail -n 20 said; exit 1; }
rc=0
in_ -u root $T 'apt-get -q update' > said 2>&1 || rc=$?
grep "arkenoi-qubes-repo:" said || true
check "nothing is published for this key, and apt goes on" test $rc = 0
check "  and says so" grep -q "ours stay as they were" said

echo "== away with it"
clear_
for q in $K $B $T; do check "$q is gone" not there $q; done
echo "all $n checks passed"

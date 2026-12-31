#!/bin/bash
# key-qube.sh with stand-ins for Qubes' commands (stand-ins.sh). Everything else
# is real, so this needs what sign.sh needs. PACKAGES has at least one deb or rpm.
#
#   key-qube.sh PACKAGES
set -euo pipefail
G=$(cd "$(dirname "$0")/.." && pwd)
packages=$(realpath "$1")
W=$(mktemp -d /tmp/kq.XXXXXX)       # short: gpg-agent's socket is in there
export Q=$W/q
mkdir -p "$W/bin" "$Q/debian" "$Q/build" "$W/dom0"
cp "${SCRIPTS:-$G}"/{key-qube,sign}.sh "$W/dom0/"
. "$G/test/stand-ins.sh"
cd "$W/dom0"
n=0
ok() { n=$((n + 1)); echo "ok $n - $1"; }
fails() { local want=$1; shift; sleep 1; if "$@" > "$W/out" 2>&1; then echo "should fail: $*"; exit 1; fi; grep -q -- "$want" "$W/out" || { cat "$W/out"; exit 1; }; }
P=$Q/build/packages S=$Q/build/site
cp -r "$packages" "$P"

fails "there is no template" ./key-qube.sh make nothing
./key-qube.sh make debian
key=$(cat "$Q/package-key/feature-package-key")
[ -z "$(cat "$Q/package-key/netvm")" ]
gpg --show-keys --with-colons package-key.asc | grep -q "^fpr:*$key:"
! grep -q PRIVATE package-key.asc
ok "a qube without a network, and its key"
fails "there is a qube package-key already" ./key-qube.sh make debian
[ "$(./key-qube.sh key)" = "$(cat package-key.asc)" ]
ok "an existing one stays, and tells its public key"

fails "nothing signed" ./key-qube.sh sign build "$P" "$S" <<< n
[ -z "$(ls -d "$S".signed-* 2> /dev/null)" ]
ok "asks first"
sleep 1; ./key-qube.sh sign build "$P" "$S" <<< y
[ "$(tail -n 1 "$Q/log")" = "off package-key" ]
mv "$S".signed-* "$S"
[ -s "$S/deb/InRelease" ] && [ -s "$S/rpm/repodata/repomd.xml" ] && cmp "$S/key.asc" package-key.asc
ok "signs a new site"
fails "is there already" ./key-qube.sh sign build "$P" "$S" <<< y
ok "a package with the same version is refused, and the script fails with sign.sh"

mkdir "$Q/build/empty" "$Q/build/link"
fails "no packages" ./key-qube.sh sign build "$Q/build/empty" "$S" <<< y
echo x > "$Q/build/link/y.deb"; ln -s y.deb "$Q/build/link/x.deb"
fails "something else than files" ./key-qube.sh sign build "$Q/build/link" "$S" <<< y
fails "not a plain absolute path" ./key-qube.sh sign build '/tmp/$(id)' "$S" <<< y
echo fw > "$Q/package-key/netvm"
fails "has a network now" ./key-qube.sh sign build "$P" "$S" <<< y
ok "refuses links, strange paths, and a key qube with a network"
echo "all $n checks passed"

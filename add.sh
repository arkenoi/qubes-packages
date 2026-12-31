#!/bin/bash
# Adds this repository to a Debian template and to dom0, so that Qubes Update
# brings our packages there. In dom0, as the normal user:
#
#   add.sh FINGERPRINT TEMPLATE
#
# FINGERPRINT is that of the key that signs our packages (40 hex digits). dom0
# has no network, so TEMPLATE fetches everything, through Qubes' proxy for
# updates; dom0 believes only what has a good signature by that key.
set -euo pipefail
export LC_ALL=C
URL=${URL:-https://arkenoi.github.io/qubes-packages}
FILES=${FILES:-https://github.com/arkenoi/qubes-packages/releases/download/packages}
N=arkenoi-qubes-repo D=/var/tmp/arkenoi-qubes-repo
die() { echo "add.sh: $*" >&2; exit 1; }
[ $# = 2 ] || { sed -n '2,/^set /s/^# \{0,1\}//p' "$0" | sed '$d'; exit 2; }
key=${1^^} T=$2
[[ $key =~ ^[0-9A-F]{40}$ ]] || die "not a fingerprint: $1"
[ "$(qvm-prefs "$T" klass 2> /dev/null)" = TemplateVM ] || die "$T is no template"
in_t() { qvm-run --pass-io --no-gui -u root "$T" "$1"; }
sum() { sha256sum < "$1" | cut -d' ' -f1; }
# fetch URL NAME: in the template. The first try can fail when it is what
# starts the qube with the network.
fetch() {
    local i
    for i in 1 2 3 4 5; do
        if in_t "mkdir -p $D && cd $D && rm -f $2 && /usr/lib/apt/apt-helper download-file $1 $2" < /dev/null > /dev/null 2>&1; then return 0; fi
        [ "$i" = 5 ] || sleep "${PAUSE:-20}"
    done
    die "$T could not fetch $1"
}
# take NAME BYTES: from the template to here, not more than that
take() { in_t "cat $D/$1" < /dev/null | head -c "$2" > "$1"; }

W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
cd "$W"
echo "== what is published"
was_on=0
if qvm-check --quiet --running "$T" 2> /dev/null; then was_on=1; fi
fetch "$URL/key.asc" key.asc
fetch "$URL/deb/InRelease" InRelease
fetch "$URL/deb/Packages" Packages
take key.asc 20000
take InRelease 20000
take Packages 5000000
[ "$(gpg --show-keys --with-colons key.asc 2> /dev/null | sed -n 's/^fpr:*\([0-9A-F]*\):$/\1/p')" = "$key" ] || die "the key that is published is not $key"
gpg --dearmor < key.asc > key.gpg
gpgv --keyring ./key.gpg --status-fd 1 --output Release InRelease > said 2> /dev/null && grep -q "^\[GNUPG:\] VALIDSIG .*$key\$" said || die "the lists have no good signature"
grep -q "^ $(sum Packages) [0-9]* Packages\$" Release || die "the lists do not belong together"
# the newest version, and the hash of its deb
read -r version hash < <(awk -v n=$N '/^$/ { if (p == n) print v, h; p = "" } $1 == "Package:" { p = $2 } $1 == "Version:" { v = $2 } $1 == "SHA256:" { h = $2 }' Packages | sort -V | tail -n 1) || die "there is no $N in the lists"
[[ $version =~ ^[0-9]+$ && $hash =~ ^[0-9a-f]{64}$ ]] || die "strange lists"
deb=${N}_${version}_all.deb rpm=$N-$version-1.noarch.rpm
fetch "$FILES/$rpm" "$rpm"
take "$rpm" 1000000
mkdir db
rpmkeys --dbpath "$W/db" --import key.asc
rpmkeys --dbpath "$W/db" --define '_pkgverify_level all' -K "$rpm" | grep -q ': digests signatures OK$' || die "$rpm has no good signature"
echo "$N $version, signed by $key"

echo "== $T"
if [ "$(in_t "dpkg-query -W -f '\${db:Status-Status} \${Version}' $N 2> /dev/null || true" < /dev/null)" = "installed $version" ]; then echo "is there already"
else
    fetch "$FILES/$deb" "$deb"
    in_t "cd $D && echo '$hash  $deb' | sha256sum --quiet -c - && export DEBIAN_FRONTEND=noninteractive && apt-get -q update > log 2>&1 && apt-get -yq install --no-install-recommends ./$deb > log 2>&1 || { cat log; exit 1; }" < /dev/null
fi
in_t "rm -rf $D; apt-get -q update 2>&1 | grep '^$N:' || true" < /dev/null
in_t "grep -q '^Package:' /var/lib/$N/repo/Packages" < /dev/null || die "$T did not get our lists"
[ $was_on = 1 ] || qvm-shutdown --wait "$T"

echo "== dom0"
if rpm -q "${rpm%.rpm}" > /dev/null; then echo "is there already"
else
    # the key first: Qubes throws away all of dom0's updates when one has an unknown key
    sudo rpmkeys --import key.asc
    sudo rpm -U "$rpm"
fi
echo "Done: Qubes Update finds our packages for $T and for dom0."

#!/bin/bash
# first-release.sh with stand-ins for Qubes' commands (stand-ins.sh)
set -euo pipefail
G=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d /tmp/fr.XXXXXX)
export Q=$W/q
D=$Q/build/d
mkdir -p "$Q/debian-13-xfce" "$D/new" "$W/p/DEBIAN"
. "$G/test/stand-ins.sh"
printf 'Package: other\nVersion: 1\nArchitecture: all\nMaintainer: x\nDescription: x\n' > "$W/p/DEBIAN/control"
dpkg-deb -b "$W/p" "$D/new/other_1_all.deb" > /dev/null
printf 'Name: other\nVersion: 1\nRelease: 1\nSummary: x\nLicense: x\nBuildArch: noarch\n%%description\nx\n%%files\n' > "$W/other.spec"
rpmbuild -bb --quiet --define "_topdir $W/rb" "$W/other.spec"
mv "$W"/rb/RPMS/noarch/*.rpm "$D/new/"

if echo n | "$G/first-release.sh" build "$D"; then exit 1; fi
[ ! -e "$Q/package-key" ]
# the first time nothing is signed, but the key is there
if printf 'y\nn\n' | "$G/first-release.sh" build "$D"; then exit 1; fi
key=$(cat "$Q/package-key/feature-package-key")
[ ! -e "$Q/package-build" ] && [ ! -e "$D/site" ]
sleep 1
printf 'y\ny\n' | "$G/first-release.sh" build "$D"
[ "$(cat "$Q/package-key/feature-package-key")" = "$key" ]
[ ! -e "$Q/package-build" ]
gpg --show-keys --with-colons "$D/package-key.asc" | grep -q "^fpr:*$key:"
ls "$D"/site/deb/{other_1_all.deb,arkenoi-qubes-repo_1_all.deb,InRelease} "$D"/site/rpm/{other-1-1,arkenoi-qubes-repo-1-1}.noarch.rpm
if echo y | "$G/first-release.sh" build "$D"; then exit 1; fi
echo "first-release.sh passed"

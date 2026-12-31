#!/bin/bash
# Makes the package that tells a machine about our repository, as a .deb for
# Debian templates and an .rpm for dom0. They have its address and its key, and
# all our other packages come from there.
#
#   make.sh KEY.asc OUT
#
# KEY.asc is the public key (key-qube.sh make). Needs dpkg-deb, gpg, rpmbuild.
set -euo pipefail
export LC_ALL=C
HERE=$(cd "$(dirname "$0")" && pwd)
NAME=arkenoi-qubes-repo
VERSION=1           # one more for each change here
URL=${URL:-https://arkenoi.github.io/qubes-packages}
FILES=${FILES:-https://github.com/arkenoi/qubes-packages/releases/download/packages}
[ $# = 2 ] || { sed -n '2,/^set /s/^# \{0,1\}//p' "$0"; exit 2; }
key=$(realpath "$1") out=$(realpath -m "$2")
fpr=$(gpg --show-keys --with-colons "$key" 2> /dev/null | sed -n 's/^fpr:*\([0-9A-F]*\):$/\1/p')
[[ $fpr =~ ^[0-9A-F]{40}$ ]] || { echo "make.sh: $1 has to have one key" >&2; exit 1; }
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
mkdir -p "$out"

d=$W/deb L=/usr/lib/$NAME
mkdir -p "$d"{/DEBIAN,/etc/apt/apt.conf.d,/etc/apt/sources.list.d,$L}
gpg --dearmor < "$key" > "$d$L/key.gpg"
sed "s,@URL@,$URL,; s,@FILES@,$FILES,; s,@KEY@,$fpr," "$HERE/refresh.in" > "$d$L/refresh"
chmod 0755 "$d$L/refresh"
# the lists are only here; a package that refresh has not brought comes from GitHub
printf 'file:/var/lib/%s/repo/\tpriority:1\n%s/\ttype:deb priority:2\n' $NAME "$FILES" > "$d$L/mirrors"
cat > "$d/etc/apt/apt.conf.d/50$NAME" <<C
// Before apt refreshes its lists, ours are fetched and checked. Never fails.
APT::Update::Pre-Invoke {"$L/refresh || true";};
C
cat > "$d/etc/apt/sources.list.d/$NAME.sources" <<C
# $URL, whose lists $L/refresh
# fetches and checks. "Trusted" is what that has put into /var/lib/$NAME.
Types: deb
URIs: mirror+file:$L/mirrors
Suites: ./
Trusted: yes
C
printf '%s\n' "/etc/apt/apt.conf.d/50$NAME" "/etc/apt/sources.list.d/$NAME.sources" > "$d/DEBIAN/conffiles"
cat > "$d/DEBIAN/control" <<C
Package: $NAME
Version: $VERSION
Architecture: all
Maintainer: arkenoi <https://github.com/arkenoi/qubes-packages>
Section: admin
Priority: optional
Depends: apt, bash, ca-certificates, curl, gpgv
Homepage: https://github.com/arkenoi/qubes-packages
Description: Packages for Qubes OS by arkenoi: address and key of the repository
 With this in a template, apt finds Fata Morgana and Liteqube there.
C
printf '#!/bin/sh\nset -e\nif [ "$1" = configure ]; then %s/refresh --prepare; fi\n' $L > "$d/DEBIAN/postinst"
printf '#!/bin/sh\nset -e\nif [ "$1" = purge ]; then rm -rf /var/lib/%s; fi\n' $NAME > "$d/DEBIAN/postrm"
chmod 0755 "$d"/DEBIAN/post*
chmod -R go-w "$d"
dpkg-deb --root-owner-group -b "$d" "$out/${NAME}_${VERSION}_all.deb" > /dev/null

r=$W/root K=/etc/pki/rpm-gpg/RPM-GPG-KEY-arkenoi-qubes
mkdir -p "$r"/etc/{pki/rpm-gpg,yum.repos.d}
install -m 0644 "$key" "$r$K"
cat > "$r/etc/yum.repos.d/$NAME.repo" <<C
[$NAME]
name = Packages for Qubes OS by arkenoi
baseurl = $URL/rpm
enabled = 1
gpgcheck = 1
gpgkey = file://$K
metadata_expire = 6h
skip_if_unavailable = 1
C
chmod 0644 "$r/etc/yum.repos.d/$NAME.repo"
cat > "$W/$NAME.spec" <<S
Name: $NAME
Version: $VERSION
Release: 1
Summary: Packages for Qubes OS by arkenoi: address and key of the repository
License: MIT
URL: https://github.com/arkenoi/qubes-packages
BuildArch: noarch
AutoReqProv: no

%description
With this in dom0, Qubes Update finds the dom0 parts of Fata Morgana and
Liteqube.

%install
cp -a $r/. %{buildroot}/

%pre
# Qubes throws away all updates for dom0 when one of them has a key that rpm
# does not know. rpm's list cannot be changed while it installs something.
if ! rpm -q gpg-pubkey --qf '%%{version}\n' | grep -qi '${fpr: -8}\$'; then
    echo "$NAME: first, rpm has to know the key $fpr: sudo rpmkeys --import FILE" >&2
    exit 1
fi

%files
%config(noreplace) /etc/yum.repos.d/$NAME.repo
$K
S
# a normal user cannot open the machine's list of rpms, and none is needed; programs that rpmbuild starts look here, too
echo "%_dbpath $W/db" > "$W/.rpmmacros"
HOME=$W rpmbuild -bb --quiet --dbpath "$W/db" --define "_topdir $W/rpm" "$W/$NAME.spec"
cp "$W"/rpm/RPMS/noarch/*.rpm "$out/"
ls -l "$out"

#!/bin/bash
# The part of run.sh in dom0: dom0.sh first|second
set -euo pipefail
N=arkenoi-qubes-repo
check() { local what=$1; shift; if "$@"; then echo "ok   $what"; else echo "FAIL $what"; exit 1; fi; }
not() { ! "$@"; }
# what qubes-receive-updates does with each rpm
receive() {
    rpmcanon --allow-old-pkgs -- "$1" /tmp/canon.rpm &&
        [ "$(LC_ALL=C rpmkeys -K "--define=_pkgverify_level all" "--define=_pkgverify_flags 0x0" -- /tmp/canon.rpm)" = "/tmp/canon.rpm: digests signatures OK" ]
}
case $1 in
    first)
        printf '[qubes]\nname=qubes\nbaseurl=https://yum.qubes-os.org/r4.3/current/dom0/fc41\ngpgcheck=0\nenabled=0\n' > /etc/yum.repos.d/qubes.repo
        dnf -yq --enablerepo=qubes install qubes-rpm-oxide > /dev/null 2>&1
        rpm -q qubes-rpm-oxide
        f=$(ls /w/site/rpm/$N-*.rpm)
        check "without the key, Qubes refuses the rpm" not receive "$f"
        check "  and it does not install itself" not rpm -i "$f"
        check "  nor leaves anything" test ! -e /etc/yum.repos.d/$N.repo
        rpmkeys --import /w/key.asc
        check "with the key, Qubes takes it" receive "$f"
        check "  and it installs" rpm -i /tmp/canon.rpm
        dnf -yq --repo $N install other
        check "dom0 gets our packages" rpm -q other ;;
    second)
        check "a new version is found" sh -c "dnf --repo $N --refresh check-update; [ \$? = 100 ]"
        (cd /tmp && dnf -q --repo $N download other)
        check "Qubes takes it" receive /tmp/other-1.10-1.noarch.rpm
        dnf -yq --repo $N upgrade
        check "it is installed" sh -c '[ "$(rpm -q --qf "%{version}" other)" = 1.10 ]' ;;
esac

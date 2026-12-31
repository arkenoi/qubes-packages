#!/bin/bash
# The part of run.sh in the template: template.sh first|second|bad
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive ARKENOI_PROTO="=http"
S=/var/lib/arkenoi-qubes-repo N=arkenoi-qubes-repo SITE=/w/www/site/deb FILES=/w/www/files
check() { local what=$1; shift; if "$@"; then echo "ok   $what"; else echo "FAIL $what"; cat /tmp/said; ls -l $S/repo; exit 1; fi; }
has() { [ "$(dpkg-query -W -f '${Version}' other)" = "$1" ]; }
offers() { [ "$(apt-cache policy other | sed -n 's/^ *Candidate: //p')" = "$1" ]; }
update() { apt-get -q update > /tmp/said 2>&1; }
says() { update && grep "$1" /tmp/said; }
case $1 in
    first)
        apt-get -q update > /dev/null
        apt-get -yq install --no-install-recommends curl ca-certificates gpgv python3-apt python3-requests > /dev/null 2>&1
        mkdir -p /run/qubes
        touch /run/qubes/persistent-full
        dpkg -i "/w/site/deb/${N}_1_all.deb"
        ! apt-cache policy other | grep -q Candidate
        mv $SITE /w/away
        check "the server is not there: Debian's updates go on" says "could not be fetched"
        mv /w/away $SITE
        check "our lists are there" update
        check "  with our package" offers 1.9
        check "what is not installed is not fetched" test -z "$(ls $S/repo/*.deb 2> /dev/null)"
        check "apt gets it from GitHub" apt-get -yq install other
        check "  and it is installed" has 1.9 ;;
    second)
        check "a new version" update
        check "  is offered" offers 1.10
        check "  and is here already" test -e $S/repo/other_1.10_all.deb
        mv $FILES /w/away
        mkdir -p /run/qubes-update
        cp -r /agent/agent /run/qubes-update/
        (cd /run/qubes-update/agent && python3 entrypoint.py --show-output --no-cleanup) > /tmp/said 2>&1 || true
        mv /w/away $FILES
        check "Qubes' updater installs it, without GitHub" has 1.10
        update
        check "nothing is left behind" test -z "$(ls $S/repo/*.deb 2> /dev/null)" ;;
    bad)
        cp -r $SITE /w/good
        cp $S/repo/Release /tmp/before
        same() { cmp -s $S/repo/Release /tmp/before && offers 1.10; }
        mv $FILES/other_1.12_all.deb /w/deb
        check "the package is not there" says "could not be fetched"
        check "  the old lists stay" same
        printf '%s' "$(head -c "$(($(stat -c %s /w/deb) - 1))" /w/deb | tr '\0' x)" | head -c "$(stat -c %s /w/deb)" > $FILES/other_1.12_all.deb
        check "another package" says "IS NOT THE ONE"
        check "  the old lists stay" same
        mv /w/deb $FILES/other_1.12_all.deb
        sed -i 's/^Version: 1.12$/Version: 1.13/' $SITE/Packages
        check "changed lists" says "do not belong together"
        check "  the old lists stay" same
        sed -i 's/^Suite: .*/Suite: x/' $SITE/InRelease
        check "a changed signature" says "SIGNATURE"
        check "  the old lists stay" same
        cp /w/good/* $SITE/
        check "all is well again" update
        check "  with the newest" offers 1.12
        cp /w/site/deb/{InRelease,Packages} $SITE/
        check "older lists than before" says "older lists"
        check "  the newest stays" offers 1.12
        rm /run/qubes/persistent-full
        check "in a qube that is based on the template it does nothing" test -z "$(/usr/lib/$N/refresh 2>&1)"
        apt-get -yq purge $N > /tmp/said 2>&1
        check "it goes without a trace" test ! -e $S -a ! -e /usr/lib/$N -a ! -e /etc/apt/sources.list.d/$N.sources
        check "apt works" update ;;
esac

#!/bin/bash
# The qube that signs our packages, from dom0. It has the key, no network and
# nothing else. Run in dom0, as the normal user, with sign.sh beside it:
#
#   key-qube.sh make TEMPLATE [NAME]
#       Makes the qube, "package-key" if no NAME is given, and its key.
#       TEMPLATE is a plain Debian one, not Liteqube's debian-core, which
#       clears homes; it gets rpm and createrepo-c, if it lacks them. The
#       public key is then in ./package-key.asc
#   key-qube.sh key [NAME]
#       Prints the public key again.
#   key-qube.sh sign QUBE PACKAGES SITE [NAME]
#       Signs the packages in the directory PACKAGES of QUBE. SITE is there as
#       well: what is published now, or nothing yet (see sign.sh). Shows the
#       packages and asks first. The new site is then in SITE.signed-NUMBER.
#
# dom0 passes the archives on and looks into none of them. Back the qube up with
# Qubes' backup: without the key, every installation would have to be told of a
# new one by hand.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
usage() { sed -n '2,/^set /s/^# \{0,1\}//p' "$0" | sed '$d'; exit 2; }
die() { echo "key-qube.sh: $*" >&2; exit 1; }
MARK=package-key        # a feature of the qube made here: its key
in_qube() { qvm-run --pass-io --no-gui "$@"; }
ask() { in_qube "$@" < /dev/null; }
# what a qube says is data: only plain characters get to this terminal
show() { LC_ALL=C tr -cd 'A-Za-z0-9._+~/:=, \n-'; }
plain() { [[ $1 =~ ^/[A-Za-z0-9][A-Za-z0-9/._-]*$ && $1 != *..* ]] || die "not a plain absolute path: $1"; }
TOOLS='for t in rpmsign createrepo_c gpg gpg-agent dpkg-deb; do command -v $t > /dev/null || exit 1; done'

key_of() { ask "$1" "gpg --batch --list-secret-keys --with-colons 2> /dev/null | sed -n 's/^fpr:*\([0-9A-F]*\):\$/\1/p' | head -n 1"; }

make() {
    local template=$1 name=${2:-package-key} key
    [ -s "$HERE/sign.sh" ] || die "sign.sh has to be beside this script"
    ! qvm-check --quiet "$name" 2> /dev/null || die "there is a qube $name already"
    qvm-check --quiet "$template" 2> /dev/null || die "there is no template $template"
    if ! ask -u root "$template" "$TOOLS"; then
        echo "installing rpm and createrepo-c in $template, about a minute"
        # Qubes' own look for updates after it lists all that wait there; it installs none of them
        ask -u root "$template" 'export DEBIAN_FRONTEND=noninteractive; L=/var/tmp/key-qube.log; { apt-get -q update && apt-get -yq install --no-install-recommends rpm createrepo-c gpg gpg-agent; } > $L 2>&1 && rm $L || { tail -n 30 $L; false; }' | show || true
        ask -u root "$template" "$TOOLS" || die "the tools could not be installed in $template"
    fi
    qvm-shutdown --wait "$template"     # what is new in it can be used when it is off
    qvm-create --class AppVM --template "$template" --label black "$name"
    qvm-prefs "$name" netvm ''
    in_qube "$name" 'mkdir -p ~/bin && cat > ~/bin/sign.sh && chmod 0755 ~/bin/sign.sh' < "$HERE/sign.sh"
    # It does not expire: once it had, dom0 and the template would refuse updates.
    ask "$name" 'printf "%%no-protection\nKey-Type: eddsa\nKey-Curve: ed25519\nKey-Usage: sign\nName-Real: Packages for Qubes OS\nExpire-Date: 0\n%%commit\n" | gpg --batch --quiet --gen-key 2> /dev/null'
    key=$(key_of "$name")
    [[ $key =~ ^[0-9A-F]{40}$ ]] || die "$name has made no key"
    ask "$name" "gpg --armor --export $key" > package-key.asc
    qvm-shutdown --wait "$name"
    # some templates clear the home at each start
    [ "$(key_of "$name")" = "$key" ] || die "$name forgets its key when it is off: take another template"
    qvm-features "$name" $MARK "$key"
    qvm-shutdown --wait "$name"
    echo "$name has the key $key"
    echo "Its public part is in $PWD/package-key.asc. Now make a backup of $name."
}

made() { key=$(qvm-features "$1" $MARK) && [[ $key =~ ^[0-9A-F]{40}$ ]] || die "$1 was not made by this script"; }

key() {
    local name=${1:-package-key} key
    made "$name"
    ask "$name" "gpg --armor --export $key"
    qvm-shutdown --wait "$name"
}

sign() {
    local qube=$1 packages=$2 site=$3 name=${4:-package-key} key net number answer w
    plain "$packages"; plain "$site"
    made "$name"
    net=$(qvm-prefs "$name" netvm)
    [[ $net = '' || $net = None ]] || die "$name has a network now: nothing is signed"
    number=$(date +%s)
    w=/var/tmp/sign-$number             # gone when the qube is shut down
    trap "qvm-shutdown --wait '$name'" EXIT
    ask "$name" "mkdir $w $w/new $w/site"
    ask "$qube" "tar -C $packages -cf - ." | in_qube "$name" "tar -C $w/new --no-same-owner -xf -"
    ask "$qube" "if [ -d $site ]; then tar -C $site -cf - .; else tar -cf - -T /dev/null; fi" | in_qube "$name" "tar -C $w/site --no-same-owner -xf -"
    # a link could lead to the key, and be followed when the site is copied back
    ask "$name" "[ -z \"\$(find $w ! -type d ! -type f; find $w -type f -links +1)\" ]" || die "there is something else than files in $qube's directories"
    echo "To be signed with $key:"
    ask "$name" "cd $w/new && shopt -s nullglob && set -- *.deb *.rpm && [ \$# -gt 0 ] && sha256sum -- \"\$@\"" | show || die "no packages in $qube:$packages"
    read -r -p "Sign these? [y/N] " answer || true
    [ "$answer" = y ] || die "nothing signed"
    ask "$name" "~/bin/sign.sh $key $w/new $w/site 2>&1" | show
    ask "$name" "tar -C $w/site -cf - ." | in_qube "$qube" "mkdir $site.signed-$number && tar -C $site.signed-$number --no-same-owner -xf -"
    echo "The signed site is in $qube:$site.signed-$number"
}

case ${1-}:$# in
    make:[23]) shift; make "$@" ;;
    key:[12]) shift; key "$@" ;;
    sign:[45]) shift; sign "$@" ;;
    *) usage ;;
esac

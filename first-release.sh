#!/bin/bash
# The first release, in one go: makes the qube with the key, the package that
# tells machines about the repository and the key, and signs that one together
# with the first packages. In dom0, as the normal user, from a copy of this
# repository:
#
#   first-release.sh QUBE DIR [TEMPLATE]
#
# The directory DIR of QUBE has the packages in DIR/new. Afterwards it has the
# signed site, for publish.sh, in DIR/site, and the public key. Nothing is
# published. TEMPLATE is a plain Debian one, by default the first there is of
# the usual ones; it gets rpm and createrepo-c, if it lacks them.
#
# It can be run again after a failure: a key that is there already is used.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
KEY=package-key B=package-build
die() { echo "first-release.sh: $*" >&2; exit 1; }
[ $# = 2 ] || [ $# = 3 ] || { sed -n '2,/^set /s/^# \{0,1\}//p' "$0" | sed '$d'; exit 2; }
qube=$1 dir=$2 template=${3-}
[[ $dir =~ ^/[A-Za-z0-9][A-Za-z0-9/._-]*$ && $dir != *..* ]] || die "not a plain absolute path: $dir"
in_() { qvm-run --pass-io --no-gui "$@"; }
there() { qvm-check --quiet "$1" 2> /dev/null; }

there "$qube" || die "there is no qube $qube"
in_ "$qube" "ls $dir/new/*.deb $dir/new/*.rpm > /dev/null && [ ! -e $dir/site ]" < /dev/null || die "$qube:$dir has to have packages in new, and no site yet"
! there $B || die "there is a qube $B already; if a run that failed has left it: qvm-remove $B"
if [ -z "$template" ]; then
    all=$(qvm-ls --raw-list --class TemplateVM)
    for t in debian-13-xfce debian-13 debian-13-gnome debian-13-minimal; do
        if grep -qx "$t" <<< "$all"; then template=$t; break; fi
    done
fi
[ -n "$template" ] || die "there is no usual Debian template; name a plain Debian 13 one at the end. There are:" $all
there "$template" || die "there is no template $template"

cat <<T
This makes two qubes without a network from $template:
  $KEY    has the key that signs your packages, and stays
  $B  puts the packages together, and is removed at the end
$template gets the Debian packages rpm and createrepo-c, if it lacks them.
$qube gets the signed packages. Nothing is published.
T
read -r -p "Go on? [y/N] " answer || true
[ "$answer" = y ] || die "nothing done"

W=$(mktemp -d)
end() {
    rm -rf "$W"
    if there $B; then qvm-shutdown --wait $B || qvm-kill $B; qvm-remove --force $B; fi
}
trap end EXIT
cd "$W"
echo "== the key"
if there $KEY; then "$HERE/key-qube.sh" key $KEY > package-key.asc
else "$HERE/key-qube.sh" make "$template" $KEY | grep -v "^Its public part"; fi
[ -s package-key.asc ] || die "there is no public key"

echo "== the packages"
qvm-create --class AppVM --template "$template" --label gray $B
qvm-prefs $B netvm ''
tar -cf - -C "$HERE" shared -C "$W" package-key.asc | in_ $B 'mkdir ~/w && tar -C ~/w -xf -'
in_ $B 'cd ~/w && shared/make.sh package-key.asc new > /dev/null' < /dev/null
in_ "$qube" "tar -C $dir/new -cf - ." < /dev/null | in_ $B 'tar -C ~/w/new --no-same-owner -xf -'
home=$(in_ $B 'echo ~/w' < /dev/null)

echo "== signing"
"$HERE/key-qube.sh" sign $B "$home/new" "$home/site" $KEY
in_ $B 'cd ~/w && mv site.signed-* site && tar -cf - site package-key.asc' < /dev/null | in_ "$qube" "tar -C $dir --no-same-owner -xf -"
echo
echo "Done. $qube:$dir/site has the signed packages; nothing is published yet."
echo "Now back up the qube $KEY with Qubes' backup. Without it there are no updates."

#!/bin/bash
# Signs packages and makes the lists for apt and dnf:
#
#   sign.sh KEY PACKAGES-DIR SITE-DIR
#
# KEY is the fingerprint of the key in this qube's gpg. Meant for a qube without
# a network that has the key and nothing else. PACKAGES-DIR has new packages, of
# any project; SITE-DIR is new, or the site as it is published now. That comes
# from outside too, so each file in it must have a good signature by KEY. The
# three newest versions of each package stay, to go back to. publish.sh brings
# SITE-DIR to GitHub: the lists to one address, the packages themselves to
# FILES, since they are too big for the other one.
#
# dom0 wants a signature in each rpm; for the template the signature is on
# deb/InRelease, which has the checksum of the list, which has those of the debs.
# Needs gpg, dpkg-deb, rpm (rpmsign), createrepo_c.
set -euo pipefail
shopt -s nullglob
export LC_ALL=C GPG_TTY=/dev/null      # rpmsign would complain that there is no terminal; the key has no password
KEEP=3
FILES=${FILES:-https://github.com/arkenoi/qubes-packages/releases/download/packages}
[ $# = 3 ] || { sed -n '2,/^set /s/^# \{0,1\}//p' "$0"; exit 2; }
key=$1 in=$(realpath "$2") out=$(realpath -m "$3")
die() { echo "sign.sh: $*" >&2; exit 1; }
[[ $key =~ ^[0-9A-F]{40}$ ]] || die "the whole fingerprint is needed"
gpg --batch --list-secret-keys "$key" > /dev/null
mkdir -p "$out"/{deb,rpm}
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
gpg --armor --export "$key" > "$W/key.asc"
mkdir "$W/rpmdb"
rpmkeys --dbpath "$W/rpmdb" --import "$W/key.asc"
# is each of these rpms signed by KEY?
good() { [ $# = 0 ] || rpmkeys --dbpath "$W/rpmdb" --define '_pkgverify_level all' --define '_pkgverify_flags 0x0' -K "$@" > "$W/said" || { cat "$W/said" >&2; return 1; }; }

echo "== what is there"
cd "$out/deb"
debs=(*.deb) rpms=("$out"/rpm/*.rpm)
if [ ${#debs[@]} -gt 0 ]; then
    gpg --batch --status-fd 1 --output "$W/Release" --decrypt InRelease 2> /dev/null | grep -q "^\[GNUPG:\] VALIDSIG .*$key" || die "deb/InRelease has no good signature by this key"
    grep -q "^ $(sha256sum < Packages | cut -d' ' -f1) [0-9]* Packages\$" "$W/Release" || die "deb/Packages is not the one that was signed"
    for f in "${debs[@]}"; do
        awk -v f="$f" -v s="$(sha256sum < "$f" | cut -d' ' -f1)" '/^$/ { n = "" } $1 == "Filename:" { n = $2 } $1 == "SHA256:" && n == f && $2 == s { ok = 1 } END { exit !ok }' Packages ||
            die "deb/$f is not the one that was signed"
    done
fi
good "${rpms[@]}" || die "an rpm of the site has no good signature by this key"
echo "${#debs[@]} debs, ${#rpms[@]} rpms"

echo "== what is new"
for f in "$in"/*.deb "$in"/*.rpm; do
    n=${f##*/}
    # GitHub would change other characters in the name
    [[ $n =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || die "a name that GitHub would change: $n"
    [ ! -e "$out/${n##*.}/$n" ] || die "$n is there already: a changed package needs a new version"
    cp "$f" "$out/${n##*.}/"
    if [ "${n##*.}" = rpm ]; then rpmsign --define "_gpg_name $key" --define "_openpgp_sign_id $key" --addsign "$out/rpm/$n" > /dev/null; fi
    echo "$n"
done
good "$out"/rpm/*.rpm || die "signing did not work"

# keep NAME FILE...: removes all but the newest; the versions are in the names
keep() {
    local f
    shift
    printf '%s\n' "$@" | sort -V | head -n -$KEEP | while read -r f; do echo "goes: ${f##*/}"; rm "$f"; done
}
while read -r n; do keep "$n" "$out/deb/${n}_"*.deb; done < <(for f in "$out"/deb/*.deb; do dpkg-deb -f "$f" Package; done | sort -u)
while read -r n; do
    of=()
    for f in "$out"/rpm/*.rpm; do if [ "$(rpm --dbpath "$W/rpmdb" -qp --qf '%{name}' "$f")" = "$n" ]; then of+=("$f"); fi; done
    keep "$n" "${of[@]}"
done < <(for f in "$out"/rpm/*.rpm; do rpm --dbpath "$W/rpmdb" -qp --qf '%{name}\n' "$f"; done | sort -u)

rm -rf "$out/rpm/repodata"
createrepo_c --quiet --baseurl "$FILES/" "$out/rpm"
for f in *.deb; do
    dpkg-deb -f "$f"
    printf 'Filename: %s\nSize: %s\nSHA256: %s\n\n' "$f" "$(stat -c %s "$f")" "$(sha256sum < "$f" | cut -d' ' -f1)"
done > "$W/Packages"
mv "$W/Packages" Packages
printf 'Origin: arkenoi\nLabel: Packages for Qubes OS\nSuite: stable\nDate: %s\nSHA256:\n %s %s Packages\n' \
    "$(date -uR)" "$(sha256sum < Packages | cut -d' ' -f1)" "$(stat -c %s Packages)" > "$W/Release"
gpg --batch --yes --local-user "$key" --clearsign --output InRelease "$W/Release"
cp "$W/key.asc" "$out/key.asc"
chmod -R a+rX "$out"
echo "done: $out"

#!/bin/bash
# The whole way of a package, without GitHub and without Qubes: signed in the
# key's qube, published, found by a template and by dom0. GitHub is a directory
# behind a web server and a stand-in for gh; the template and dom0 are
# containers with Debian and Fedora, with the updater of Qubes and with the
# program that checks each rpm for dom0. For a machine to throw away, as root:
#
#   run.sh QUBES-CORE-ADMIN-LINUX       a clone of that repository
set -euo pipefail
G=$(cd "$(dirname "$0")/.." && pwd)
agent=$(realpath "$1")/vmupdate
W=$(mktemp -d /tmp/qp.XXXXXX)
chmod 0755 "$W"
mkdir -p "$W"/{bin,www/files,www/site,new1,new2,new3}
export GNUPGHOME=$W/gnupg ASSETS=$W/www/files REMOTE=$W/remote.git
mkdir -m 0700 "$GNUPGHOME"
host=$(docker network inspect -f '{{(index .IPAM.Config 0).Gateway}}' bridge)
export URL=http://$host:8000/site FILES=http://$host:8000/files
cat > "$W/bin/gh" <<'S'
#!/bin/bash
set -e
case "$1 $2" in
    "api --paginate") for f in "$ASSETS"/*; do [ ! -e "$f" ] || echo "${f##*/} sha256:$(sha256sum < "$f" | cut -d" " -f1)"; done ;;
    "api "*) [ -e "$ASSETS" ] ;;
    "release upload") cp "$4" "$ASSETS/" ;;
    "release delete-asset") rm "$ASSETS/$4" ;;
    "release download") mkdir -p "$7"; cp "$ASSETS"/* "$7/" ;;
    *) echo "gh $*" >&2; exit 1 ;;
esac
S
chmod +x "$W/bin/gh"
export PATH=$W/bin:$PATH
git config --global user.name test; git config --global user.email test@example.invalid
git config --global --add safe.directory '*'
git init -q --bare "$REMOTE"
(cd "$W/www" && exec python3 "$G/test/server.py" "$host" 8000) > "$W/http.log" 2>&1 &
trap "kill $!" EXIT
put() { "$G/publish.sh" put "$1"; find "$W/www/site" -mindepth 1 -delete; git -C "$REMOTE" archive gh-pages | tar -C "$W/www/site" -xf -; }

# other VERSION DIR: a deb and an rpm
other() {
    mkdir -p "$W/other/DEBIAN" "$W/other/usr/share/other"
    echo "$1" > "$W/other/usr/share/other/version"
    printf 'Package: other\nVersion: %s\nArchitecture: all\nMaintainer: x\nDescription: x\n' "$1" > "$W/other/DEBIAN/control"
    dpkg-deb --root-owner-group -b "$W/other" "$2/other_$1_all.deb" > /dev/null
    printf 'Name: other\nVersion: %s\nRelease: 1\nSummary: x\nLicense: x\nBuildArch: noarch\n%%description\nx\n%%files\n' "$1" > "$W/other.spec"
    rpmbuild -bb --quiet --define "_topdir $W/rb" "$W/other.spec"
    mv "$W"/rb/RPMS/noarch/*.rpm "$2/"
}

echo "== a key, and the package with it"
printf '%%no-protection\nKey-Type: eddsa\nKey-Curve: ed25519\nKey-Usage: sign\nName-Real: thrown away after this test\nExpire-Date: 1d\n%%commit\n' | gpg --batch --quiet --gen-key
K=$(gpg --list-secret-keys --with-colons | sed -n 's/^fpr:*\([0-9A-F]*\):$/\1/p' | head -n 1)
gpg --armor --export "$K" > "$W/key.asc"
"$G/shared/make.sh" "$W/key.asc" "$W/new1"
"$G/test/key-qube.sh" "$W/new1"

echo "== the same package, made by a normal user of Debian"
docker run --rm -v "$G/shared:/shared:ro" -v "$W/key.asc:/key.asc:ro" debian:trixie bash -c '{ apt-get -q update && apt-get -yq install --no-install-recommends rpm gpg; } > /dev/null 2>&1
    useradd -m u && runuser -u u -- /shared/make.sh /key.asc /home/u/out > /tmp/said 2>&1; cat /tmp/said; ls /home/u/out/*.rpm && ! grep -i error /tmp/said'

echo "== published for the first time, and again"
if "$G/publish.sh" get "$W/none"; then exit 1; fi
other 1.9 "$W/new1"
"$G/sign.sh" "$K" "$W/new1" "$W/site"
put "$W/site"
other 1.10 "$W/new2"
"$G/publish.sh" get "$W/site2"
diff -r "$W/site" "$W/site2"
"$G/sign.sh" "$K" "$W/new2" "$W/site2"

run() { docker run --rm -i -e K="$K" -v "$W:/w" -v "$G/test:/test:ro" -v "$agent:/agent:ro" "$@"; }
echo "== a template"
docker run -d --name template -v "$W:/w" -v "$G/test:/test:ro" -v "$agent:/agent:ro" debian:trixie sleep 3600 > /dev/null
docker exec template bash /test/template.sh first
echo "== dom0"
docker run -d --name dom0 -e K="$K" -v "$W:/w" -v "$G/test:/test:ro" fedora:41 sleep 3600 > /dev/null
docker exec dom0 bash /test/dom0.sh first

echo "== a new version"
put "$W/site2"
docker exec template bash /test/template.sh second
docker exec dom0 bash /test/dom0.sh second

echo "== add.sh"
W=$W "$G/test/add.sh" "$K"

echo "== old versions go"
for v in 1.11 1.12; do other $v "$W/new3"; done
"$G/sign.sh" "$K" "$W/new3" "$W/site2"
put "$W/site2"
[ "$(cd "$ASSETS" && ls other_* | sort -V | paste -sd ' ')" = "other_1.10_all.deb other_1.11_all.deb other_1.12_all.deb" ]
printf x >> "$W/site2/deb/other_1.12_all.deb"
if "$G/publish.sh" put "$W/site2"; then echo "published another file under an old name"; exit 1; fi

echo "== what must not get in"
docker exec template bash /test/template.sh bad
echo "everything passed"

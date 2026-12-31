#!/bin/bash
# The part of run.sh for add.sh: add.sh KEY-FINGERPRINT. This machine is dom0, a
# container the template; URL, FILES and $W come from run.sh.
set -euo pipefail
G=$(cd "$(dirname "$0")/.." && pwd)
key=$1 N=arkenoi-qubes-repo S=$W/www/site
export PAUSE=0
docker run -d --name added -e ARKENOI_PROTO="=http" -e DEBIAN_FRONTEND=noninteractive debian:trixie sleep 3600 > /dev/null
docker exec added sh -c 'mkdir -p /run/qubes && touch /run/qubes/persistent-full'
mkdir "$W/addbin"
printf '#!/bin/bash\n[ "$1 $2" = "added klass" ] && echo TemplateVM\n' > "$W/addbin/qvm-prefs"
printf '#!/bin/bash\nexit 1\n' > "$W/addbin/qvm-check"
printf '#!/bin/bash\necho "$*" >> %s\n' "$W/addbin/off" > "$W/addbin/qvm-shutdown"
printf '#!/bin/bash\n[ "$*" = "--pass-io --no-gui -u root added $6" ] && exec docker exec -i added sh -c "$6"\n' > "$W/addbin/qvm-run"
# rpm does not know that this machine has a shell
printf '#!/bin/bash\n[ "$1 $2" != "rpm -U" ] || set -- rpm --nodeps "${@:2}"\nexec "$@"\n' > "$W/addbin/sudo"
chmod +x "$W"/addbin/*
export PATH=$W/addbin:$PATH
no() { local what=$1; if "$G/add.sh" "${2-$key}" added > "$W/said" 2>&1 || ! grep "$what" "$W/said"; then cat "$W/said"; exit 1; fi; [ ! -e /etc/yum.repos.d/$N.repo ]; ! docker exec added dpkg -s $N > /dev/null 2>&1; }
no "is not 0123" 0123456789012345678901234567890123456789
cp -r "$S" "$W/kept"
sed -i 's/^Version: 1$/Version: 7/' "$S/deb/Packages"; no "do not belong together"; cp "$W/kept/deb/Packages" "$S/deb/"
sed -i 's/^Suite: .*/Suite: x/' "$S/deb/InRelease"; no "no good signature"; cp "$W/kept/deb/InRelease" "$S/deb/"
f=$W/www/files/$N-1-1.noarch.rpm; cp "$f" "$W/kept/"; printf x | dd of="$f" bs=1 seek=$(($(stat -c %s "$f") - 9)) conv=notrunc status=none
no "has no good signature"; cp "$W/kept/$N-1-1.noarch.rpm" "$f"
"$G/add.sh" "$key" added
docker exec added apt-cache policy other | grep "Candidate: 1"
rpm -q $N-1-1; [ -s /etc/yum.repos.d/$N.repo ]
grep -q added "$W/addbin/off"
"$G/add.sh" "${key,,}" added | tee "$W/said"
[ "$(grep -c "is there already" "$W/said")" = 2 ]
rpm -e $N
docker rm -f added > /dev/null
echo "add.sh passed"

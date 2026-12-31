# Stand-ins for Qubes' commands, for tests without Qubes. A qube is a directory
# in $Q, and what runs in it runs here, with that as its home. Sourced, with $W
# and $Q set.
mkdir -p "$W/bin"
stub() { { echo '#!/bin/bash'; cat; } > "$W/bin/$1"; chmod +x "$W/bin/$1"; }
stub qvm-check << 'S'
[ -d "$Q/${!#}" ] || exit 1
[[ " $* " != *" --running "* ]] || [ -e "$Q/${!#}/running" ]
S
stub qvm-create << 'S'
mkdir "$Q/${!#}" && echo fw > "$Q/${!#}/netvm"
S
stub qvm-clone << 'S'
mkdir "$Q/$2" && echo fw > "$Q/$2/netvm"
S
stub qvm-ls << 'S'
ls "$Q"
S
stub qvm-remove << 'S'
[ ! -e "$Q/${!#}/running" ] && rm -r "$Q/${!#}"
S
stub qvm-shutdown << 'S'
rm -f "$Q/${!#}/running"
echo "off ${!#}" >> "$Q/log"
S
stub qvm-prefs << 'S'
if [ $# = 3 ]; then echo "$3" > "$Q/$1/$2"; else cat "$Q/$1/$2"; fi
S
stub qvm-features << 'S'
if [ $# = 3 ]; then echo "$3" > "$Q/$1/feature-$2"; else cat "$Q/$1/feature-$2" 2> /dev/null; fi
S
stub qvm-run << 'S'
while [[ $1 = -* ]]; do if [ "$1" = -u ]; then shift; fi; shift; done
[ -d "$Q/$1" ] || exit 1
touch "$Q/$1/running"
cd "$Q/$1" && HOME=$Q/$1 exec env -u GNUPGHOME bash -c "$2"
S
export PATH=$W/bin:$PATH

#!/bin/bash
# Brings what sign.sh has made to GitHub, and back. Runs in a qube with a
# network where git and gh may write to the repository; it has no key.
#
#   publish.sh get SITE-DIR     what is published now, for the next sign.sh
#   publish.sh put SITE-DIR     publishes it
#
# The packages are files of one release; the lists, which are small, are on the
# branch that GitHub Pages shows. First the packages go up, then the lists, and
# last go the packages that are in no list any more. So whoever looks in
# between finds everything that the lists name.
set -euo pipefail
shopt -s nullglob
REPO=${REPO:-arkenoi/qubes-packages}
TAG=packages BRANCH=gh-pages
REMOTE=${REMOTE:-https://github.com/$REPO.git}
[ $# = 2 ] || { sed -n '2,/^set /s/^# \{0,1\}//p' "$0"; exit 2; }
die() { echo "publish.sh: $*" >&2; exit 1; }
site=$(realpath -m "$2")
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
# "NAME SHA256" of each package that is up
up() { gh api --paginate "repos/$REPO/releases/tags/$TAG" --jq '.assets[] | select(.state == "uploaded") | "\(.name) \(.digest)"'; }
lists() { git clone -q --depth 1 --branch $BRANCH "$REMOTE" "$W/lists" 2> /dev/null; }

case $1 in
    get)
        [ ! -e "$site" ] || die "$site is there already"
        lists || die "nothing is published yet"
        mkdir -p "$site"
        cp -r "$W/lists"/{deb,rpm,key.asc} "$site/"
        up > "$W/up"
        gh release download $TAG --repo "$REPO" --dir "$W/files"
        for f in "$W"/files/*.deb; do mv "$f" "$site/deb/"; done
        for f in "$W"/files/*.rpm; do mv "$f" "$site/rpm/"; done
        echo "$(wc -l < "$W/up") packages are in $site" ;;
    put)
        [ -s "$site/deb/InRelease" ] && [ -s "$site/rpm/repodata/repomd.xml" ] && [ -s "$site/key.asc" ] || die "$site was not made by sign.sh"
        grep -q "^ $(sha256sum < "$site/deb/Packages" | cut -d' ' -f1) " "$site/deb/InRelease" || die "deb/Packages is not the one that was signed"
        if lists; then
            cmp -s "$W/lists/key.asc" "$site/key.asc" || die "this is signed with another key than what is published"
        else
            git init -q -b $BRANCH "$W/lists"
            git -C "$W/lists" remote add origin "$REMOTE"
        fi
        gh api "repos/$REPO/releases/tags/$TAG" > /dev/null 2>&1 ||
            gh release create $TAG --repo "$REPO" --title "Packages" --notes "Signed packages; apt and dnf fetch them from here. How to use them is in the README."
        up > "$W/up"
        for f in "$site"/deb/*.deb "$site"/rpm/*.rpm; do
            n=${f##*/} sum=sha256:$(sha256sum < "$f" | cut -d' ' -f1)
            there=$(awk -v n="$n" '$1 == n { print $2 }' "$W/up")
            if [ "$there" = "$sum" ]; then continue; fi
            [ -z "$there" ] || die "$n is published already, and is another one"
            echo "up: $n"
            gh release upload $TAG "$f" --repo "$REPO"
        done
        (
            cd "$W/lists"
            git rm -rq --ignore-unmatch . > /dev/null
            mkdir -p deb rpm
            cp "$site"/deb/{InRelease,Packages} deb/
            cp -r "$site/rpm/repodata" rpm/
            cp "$site/key.asc" .
            touch .nojekyll
            git add -A
            git diff --cached --quiet || git commit -q -m "Lists of $(sed -n 's/^Date: //p' deb/InRelease)"
            git push -q origin $BRANCH
        )
        # GitHub shows the branch only once it is told to
        gh api "repos/$REPO/pages" > /dev/null 2>&1 ||
            gh api -X POST "repos/$REPO/pages" -f "source[branch]=$BRANCH" -f "source[path]=/" > /dev/null
        echo "the lists are published"
        while read -r n _; do
            [ -e "$site/deb/$n" ] || [ -e "$site/rpm/$n" ] || { echo "goes: $n"; gh release delete-asset $TAG "$n" --repo "$REPO" --yes; }
        done < "$W/up" ;;
    *) die "get or put" ;;
esac

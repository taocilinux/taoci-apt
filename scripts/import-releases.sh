#!/bin/sh
# Fetch the .deb from the latest GitHub release of each project in releases.list, check it against
# that release's SHA256SUMS.txt and leave it in DEST (default release-debs/). build-repo.sh adds DEST
# to every suite. Needs gh (GH_TOKEN set in CI).
set -eu
dest=${1:-release-debs}
cd "$(dirname "$0")/.."
rm -rf "$dest"; mkdir -p "$dest"
grep -v '^\s*#' releases.list | while read -r repo glob; do
    [ -n "$repo" ] || continue
    tmp=$(mktemp -d)
    tag=$(gh release view -R "$repo" --json tagName -q .tagName)
    gh release download "$tag" -R "$repo" -D "$tmp" -p "$glob" -p SHA256SUMS.txt
    set -- "$tmp"/*.deb
    [ $# = 1 ] && [ -f "$1" ] || { echo "::error::$repo $tag: expected one .deb matching $glob"; exit 1; }
    f=$(basename "$1")
    case "$f" in *[!A-Za-z0-9._+~-]*|.*) echo "::error::$repo: bad file name '$f'"; exit 1 ;; esac
    (cd "$tmp" && grep "  $f\$" SHA256SUMS.txt > want && sha256sum -c want >/dev/null) ||
        { echo "::error::$repo $tag: $f does not match SHA256SUMS.txt"; exit 1; }
    mv "$tmp/$f" "$dest/"; rm -rf "$tmp"
    echo "$repo $tag: $f"
done

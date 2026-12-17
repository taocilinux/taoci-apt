#!/bin/sh
# Fetch one .deb per line of releases.list from that project's latest GitHub release, check it
# against the release's SHA256SUMS.txt (or, if the release has none, the sha256 digest GitHub keeps
# for each asset) and leave it in DEST (default release-debs/). build-repo.sh adds DEST to every
# suite. Needs gh (GH_TOKEN set in CI).
set -eu
dest=${1:-release-debs}
cd "$(dirname "$0")/.."
rm -rf "$dest"; mkdir -p "$dest"
grep -v '^\s*#' releases.list | while read -r repo glob; do
    [ -n "$repo" ] || continue
    tmp=$(mktemp -d)
    tag=$(gh release view -R "$repo" --json tagName -q .tagName)
    gh release download "$tag" -R "$repo" -D "$tmp" -p "$glob"
    set -- "$tmp"/*.deb
    [ $# = 1 ] && [ -f "$1" ] || { echo "::error::$repo $tag: expected one .deb matching $glob"; exit 1; }
    f=$(basename "$1")
    case "$f" in *[!A-Za-z0-9._+~-]*|.*) echo "::error::$repo: bad file name '$f'"; exit 1 ;; esac
    if gh release download "$tag" -R "$repo" -D "$tmp" -p SHA256SUMS.txt 2>/dev/null; then
        grep "  $f\$" "$tmp/SHA256SUMS.txt" > "$tmp/want" || true
    else
        sum=$(gh api "repos/$repo/releases/tags/$tag" -q ".assets[] | select(.name == \"$f\") | .digest" | sed -n 's/^sha256://p')
        [ -n "$sum" ] && printf '%s  %s\n' "$sum" "$f" > "$tmp/want"
    fi
    (cd "$tmp" && [ -s want ] && sha256sum -c want >/dev/null) ||
        { echo "::error::$repo $tag: $f has no matching checksum"; exit 1; }
    mv "$tmp/$f" "$dest/"; rm -rf "$tmp"
    echo "$repo $tag: $f"
done

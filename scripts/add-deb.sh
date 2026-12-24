#!/bin/sh
# Copy built .deb files into debs/ (suites forky and trixie), or with --forky into debs-forky/ (forky only),
# replacing older versions of the same package there.
#   scripts/add-deb.sh [--forky] FILE.deb...
set -eu
to=debs
if [ "${1:-}" = --forky ]; then to=debs-forky; shift; fi
[ $# -gt 0 ] || { echo "usage: scripts/add-deb.sh [--forky] FILE.deb..." >&2; exit 2; }
repo=$(cd "$(dirname "$0")/.." && pwd)
for f in "$@"; do
    pkg=$(dpkg-deb -f "$f" Package); arch=$(dpkg-deb -f "$f" Architecture); ver=$(dpkg-deb -f "$f" Version)
    # A package that already has a forky-only version must not reach trixie systems by a forgotten --forky.
    if [ "$to" = debs ] && ls "$repo/debs-forky/${pkg}"_*.deb >/dev/null 2>&1; then
        echo "add-deb: $pkg is published to forky only, use --forky" >&2; exit 1
    fi
    rm -f "$repo/$to/${pkg}"_*_"${arch}".deb
    cp "$f" "$repo/$to/${pkg}_${ver}_${arch}.deb"
    echo "added ${pkg} ${ver} (${arch}) to $to/"
done

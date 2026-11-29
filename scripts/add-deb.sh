#!/bin/sh
# Copy built .deb files into debs/, replacing older versions of the same package.
set -eu
cd "$(dirname "$0")/.."
for f in "$@"; do
    pkg=$(dpkg-deb -f "$f" Package); arch=$(dpkg-deb -f "$f" Architecture)
    rm -f debs/"${pkg}"_*_"${arch}".deb
    ver=$(dpkg-deb -f "$f" Version)
    cp "$f" "debs/${pkg}_${ver}_${arch}.deb"
    echo "added ${pkg} ${ver} (${arch})"
done

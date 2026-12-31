#!/bin/sh
# Build the signed APT repository from debs/*.deb (forky and trixie) and debs-forky/*.deb (forky) into OUT, plus
# what the import scripts fetched.
# Needs reprepro and a GnuPG secret key in the default keyring (CI imports APT_SIGNING_KEY).
set -eu
out=${1:-public}
cd "$(dirname "$0")/.."
fpr=$(gpg --batch --list-secret-keys --with-colons | awk -F: '/^fpr/{print $10; exit}')
[ -n "$fpr" ] || { echo "build-repo: no GnuPG secret key to sign with" >&2; exit 1; }
rm -rf "$out"; mkdir -p "$out"
cp -r conf "$out/conf"
found=0
for d in debs/*.deb extra-debs/*.deb release-debs/*.deb; do
    [ -f "$d" ] || continue
    for suite in forky trixie; do reprepro -b "$out" includedeb "$suite" "$d"; done; found=1
done
# Testing only: the Taoci kernel (scripts/import-kernel.sh, built from forky's linux), the desktop set
# (scripts/import-extras.sh, built against 26.12) and debs-forky/, packages that must not reach trixie systems
# (taoci-base >= 26.11-13 moves APT and os-release to forky and taoci-tuning breaks older ones; a trixie system
# moves with scripts/migrate-to-forky.sh in taocilinux/taoci-gnu-linux first).
for d in kernel-debs/*.deb extra-debs-forky/*.deb debs-forky/*.deb; do
    [ -f "$d" ] || continue
    reprepro -b "$out" includedeb forky "$d"
done
# Glaze built for trixie
for d in extra-debs-trixie/*.deb; do
    [ -f "$d" ] || continue
    reprepro -b "$out" includedeb trixie "$d"
done
[ "$found" = 1 ] || { echo "build-repo: debs/ has no packages" >&2; exit 1; }
rm -rf "$out/conf" "$out/db"
gpg --batch --export "$fpr" > "$out/taoci-archive-keyring.gpg"
gpg --batch --armor --export "$fpr" > "$out/taoci-archive-keyring.asc"
cp index.html "$out/index.html"
touch "$out/.nojekyll"
echo "Built $out (signed by $fpr)"

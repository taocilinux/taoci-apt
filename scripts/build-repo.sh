#!/bin/sh
# Build the signed APT repository from debs/*.deb into OUT (default: public).
# Needs reprepro and a GnuPG secret key in the default keyring (CI imports APT_SIGNING_KEY).
set -eu
out=${1:-public}
cd "$(dirname "$0")/.."
fpr=$(gpg --batch --list-secret-keys --with-colons | awk -F: '/^fpr/{print $10; exit}')
[ -n "$fpr" ] || { echo "build-repo: no GnuPG secret key to sign with" >&2; exit 1; }
rm -rf "$out"; mkdir -p "$out"
cp -r conf "$out/conf"
found=0
for d in debs/*.deb extra-debs/*.deb; do
    [ -f "$d" ] || continue
    for suite in forky trixie; do reprepro -b "$out" includedeb "$suite" "$d"; done; found=1
done
# Taoci kernel (scripts/import-kernel.sh): testing only, it is built from forky's linux
for d in kernel-debs/*.deb; do
    [ -f "$d" ] || continue
    reprepro -b "$out" includedeb forky "$d"
done
[ "$found" = 1 ] || { echo "build-repo: debs/ has no packages" >&2; exit 1; }
rm -rf "$out/conf" "$out/db"
gpg --batch --export "$fpr" > "$out/taoci-archive-keyring.gpg"
gpg --batch --armor --export "$fpr" > "$out/taoci-archive-keyring.asc"
cp index.html "$out/index.html"
touch "$out/.nojekyll"
echo "Built $out (signed by $fpr)"

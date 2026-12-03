#!/bin/sh
# Sign the Release files of the Taoci release snapshots (https://repo.taocilinux.org/taoci).
# ari-mirror builds the snapshots with aptly and stages each suite's unsigned Release at
# $RELEASE_STAGE/<suite>/Release (list in $RELEASE_STAGE/SUITES). This makes InRelease and
# Release.gpg with the archive key, into <out>/release-sign/<suite>/ on Pages; ari's
# release/push-signed.sh (taocilinux/taoci-infra) checks them and uploads the suite to R2.
# The archive key never leaves CI. A missing stage is not an error: the repo still publishes.
#   scripts/sign-releases.sh <out dir>
set -eu
out=${1:?usage: sign-releases.sh <out dir>}/release-sign
base=${RELEASE_STAGE:-https://iso.taocilinux.org/release-sign}
fpr=$(gpg --batch --list-secret-keys --with-colons | awk -F: '/^fpr/{print $10; exit}')
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
if ! curl -fsSL --retry 3 -o "$tmp/SUITES" "$base/SUITES"; then
  echo "::warning::sign-releases: $base unreachable, no release signatures this run"; exit 0
fi
mkdir -p "$out"
n=0
while read -r s; do
  case "$s" in ''|*[!A-Za-z0-9.-]*|.*) echo "sign-releases: bad suite name '$s'" >&2; exit 1 ;; esac
  mkdir -p "$tmp/$s" "$out/$s"
  curl -fsSL --retry 3 -o "$tmp/$s/Release" "$base/$s/Release"
  curl -fsSL --retry 3 -o "$tmp/$s/Release.sha256" "$base/$s/Release.sha256"
  (cd "$tmp/$s" && sha256sum -c --quiet Release.sha256)
  # Only sign what is plainly a Taoci release index for the suite it claims to be.
  [ "$(wc -c < "$tmp/$s/Release")" -lt 1048576 ] || { echo "sign-releases: $s/Release too large" >&2; exit 1; }
  grep -qx "Origin: Taoci" "$tmp/$s/Release" && grep -qx "Suite: $s" "$tmp/$s/Release" ||
    { echo "sign-releases: $s/Release is not a Taoci release index for $s" >&2; exit 1; }
  gpg --batch --yes --local-user "$fpr" --digest-algo SHA512 --clearsign -o "$out/$s/InRelease" "$tmp/$s/Release"
  gpg --batch --yes --local-user "$fpr" --digest-algo SHA512 --armor --detach-sign -o "$out/$s/Release.gpg" "$tmp/$s/Release"
  n=$((n+1))
done < "$tmp/SUITES"
cp "$tmp/SUITES" "$out/SUITES"
echo "sign-releases: signed $n suite(s): $(tr '\n' ' ' < "$tmp/SUITES")"

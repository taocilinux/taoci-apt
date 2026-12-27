#!/bin/sh
# Sign the Release files of the Taoci release snapshots (https://repo.taocilinux.org/taoci).
# ari-mirror builds the snapshots with aptly and stages each suite's unsigned Release at
# $RELEASE_STAGE/<suite>/Release (list in $RELEASE_STAGE/SUITES), with Release.sig made by its staging key
# (OpenSSH, namespace taoci-release). This makes InRelease and Release.gpg with the archive key, into
# <out>/release-sign/<suite>/ on Pages; ari's release/push-signed.sh (taocilinux/taoci-infra) checks them
# and uploads the suite to R2. The archive key never leaves CI.
# A Release is signed only if: Release.sig verifies against keys/stage-allowed-signers, Origin is Taoci,
# Suite is the staged name and a release suite (NN.NN or current, with -updates, -security or -source), and its Date is not older than the copy signed before (no replay). A suite that
# fails is skipped with a warning and keeps its previous signatures; a missing stage is not an error.
# Trust: for the release suites the archive key signs what ari's staging key signed; the suite allowlist
# keeps that delegation away from /apt (forky), which CI indexes itself.
#   scripts/sign-releases.sh <out dir>
set -eu
out=${1:?usage: sign-releases.sh <out dir>}/release-sign
base=${RELEASE_STAGE:-https://iso.taocilinux.org/release-sign}
prev=${RELEASE_SIGNED:-https://taocilinux.org/taoci-apt/release-sign}   # what Pages serves now
signers=${STAGE_SIGNERS:-"$(cd "$(dirname "$0")/.." && pwd)/keys/stage-allowed-signers"}
fpr=$(gpg --batch --list-secret-keys --with-colons | awk -F: '/^fpr/{print $10; exit}')
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir -p "$out"
ok_suite() { echo "$1" | grep -Eqx '([0-9]{2}\.[0-9]{2}|current)(-updates|-security|-source)?'; }
carry() {  # suite: keep serving the previous signatures, so ari's push-signed.sh still has a matching pair
  mkdir -p "$out/$1"
  for f in InRelease Release.gpg; do curl -fsSL --retry 3 -o "$out/$1/$f" "$prev/$1/$f" 2>/dev/null || rm -f "$out/$1/$f"; done
  rmdir "$out/$1" 2>/dev/null || true
}
if ! curl -fsSL --retry 3 -o "$tmp/SUITES" "$base/SUITES"; then
  # Stage unreachable: republish what was signed before, so the replay floor (previous InRelease) stays on Pages.
  echo "::warning::sign-releases: $base unreachable, carrying the previous signatures over"
  curl -fsSL --retry 3 -o "$tmp/SUITES" "$prev/SUITES" 2>/dev/null || { echo "sign-releases: nothing signed before"; exit 0; }
  while read -r s; do ok_suite "$s" && carry "$s"; done < "$tmp/SUITES"
  cp "$tmp/SUITES" "$out/SUITES"; exit 0
fi
field() { sed -n "s/^$1: //p" "$2" | head -1; }
epoch() { date -u -d "$1" +%s 2>/dev/null || echo 0; }

sign_one() {  # suite: 0 signed, 1 refused
  s=$1; d="$tmp/$s"; mkdir -p "$d"
  curl -fsSL --retry 3 -o "$d/Release" "$base/$s/Release" && curl -fsSL --retry 3 -o "$d/Release.sig" "$base/$s/Release.sig" ||
    { echo "not staged completely"; return 1; }
  [ "$(wc -c < "$d/Release")" -lt 1048576 ] || { echo "Release too large"; return 1; }
  ssh-keygen -q -Y verify -f "$signers" -I taoci-build-host -n taoci-release -s "$d/Release.sig" < "$d/Release" >/dev/null 2>&1 ||
    { echo "Release.sig is not the build host's taoci-release signature"; return 1; }
  [ "$(field Origin "$d/Release")" = Taoci ] && [ "$(field Suite "$d/Release")" = "$s" ] ||
    { echo "not a Taoci release index for $s"; return 1; }
  new=$(epoch "$(field Date "$d/Release")")
  [ "$new" -gt 0 ] || { echo "no readable Date"; return 1; }
  code=$(curl -sSL --retry 3 -o "$d/prev" -w '%{http_code}' "$prev/$s/InRelease" 2>/dev/null) || code=000
  case "$code" in
    200) old=$(epoch "$(field Date "$d/prev")")
         [ "$new" -ge "$old" ] || { echo "Date $(field Date "$d/Release") is older than the signed $(field Date "$d/prev")"; return 1; } ;;
    404) ;;   # never signed before
    *) echo "previous InRelease unreadable (HTTP $code), cannot check for replay"; return 1 ;;
  esac
  mkdir -p "$out/$s"
  gpg --batch --yes --local-user "$fpr" --digest-algo SHA512 --clearsign -o "$out/$s/InRelease" "$d/Release" || { echo "gpg failed"; return 1; }
  gpg --batch --yes --local-user "$fpr" --digest-algo SHA512 --armor --detach-sign -o "$out/$s/Release.gpg" "$d/Release" || { echo "gpg failed"; return 1; }
}

signed=""; skipped=""
while read -r s; do
  ok_suite "$s" || { echo "::warning::sign-releases: '$s' is not a release suite, skipped"; continue; }
  if why=$(sign_one "$s"); then signed="$signed $s"; continue; fi
  echo "::warning::sign-releases: $s not signed: $why"
  skipped="$skipped $s"
  carry "$s"
done < "$tmp/SUITES"
cp "$tmp/SUITES" "$out/SUITES"
echo "sign-releases: signed:${signed:- none}${skipped:+; skipped:$skipped}"

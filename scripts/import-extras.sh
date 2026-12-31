#!/bin/sh
# Fetch packages the build host builds from other projects' sources (no releases
# upstream), verify them against SHA256SUMS and leave them in DEST (default
# extra-debs/) or DEST-forky. build-repo.sh adds DEST to every suite and DEST-forky to forky only.
#   achilles: aupl (achillesorg/AUPL), ah (achillesorg/AchillesHub client)
#   taoci:    packages too big or too foreign for this git (taoci-grub-theme, grub-btrfs)
#   desktop:  Glaze and the Taoci apps, forky only: they are built against Taoci 26.12
#   desktop-trixie: Glaze built against Debian trixie, trixie only
#   init:     dinit and taoci-dinit, forky only: an init system must match the libraries it was built against
#   (builder: taoci-gnu-linux packages/achilles/)
set -eu
base=${TAOCI_EXTRAS_URL:-https://iso.taocilinux.org/extras}
dest=${1:-extra-debs}
cd "$(dirname "$0")/.."
rm -rf "$dest" "$dest-forky" "$dest-trixie"; mkdir -p "$dest" "$dest-forky" "$dest-trixie"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
verify_sums() { # dir: SHA256SUMS must carry the build host's signature (keys/stage-allowed-signers)
    ssh-keygen -q -Y verify -f "$(dirname "$0")/../keys/stage-allowed-signers" -I taoci-build-host -n taoci-stage \
        -s "$1/SHA256SUMS.sig" < "$1/SHA256SUMS" >/dev/null ||
        { echo "::error::SHA256SUMS in $1 is not signed by the Taoci build host"; exit 1; }
}
for set in achilles taoci desktop desktop-trixie init; do
    case "$set" in desktop|init) into=$dest-forky ;; desktop-trixie) into=$dest-trixie ;; *) into=$dest ;; esac
    if ! curl -fsSL --retry 5 --retry-connrefused --connect-timeout 20 "$base/$set/SHA256SUMS" -o "$tmp/SHA256SUMS"; then
        echo "::warning::$base/$set has no staged packages; skipped"; continue
    fi
    curl -fsSL --retry 5 --retry-connrefused --connect-timeout 20 "$base/$set/SHA256SUMS.sig" -o "$tmp/SHA256SUMS.sig"
    verify_sums "$tmp"
    if [ ! -s "$tmp/SHA256SUMS" ]; then   # an empty set: the build host withdrew this set's packages
        echo "$set: empty set, nothing imported"; rm -f "$tmp/SHA256SUMS" "$tmp/SHA256SUMS.sig"; continue
    fi
    awk '{print $2}' "$tmp/SHA256SUMS" | while read -r f; do
        case "$f" in *[!A-Za-z0-9._+~-]*|''|.*) echo "import-extras: bad file name '$f'" >&2; exit 1 ;; esac
        curl -fsSL --retry 5 --retry-connrefused --connect-timeout 20 "$base/$set/$f" -o "$tmp/$f"
    done
    (cd "$tmp" && sha256sum -c --quiet SHA256SUMS)
    mv "$tmp"/*.deb "$into/"; rm -f "$tmp/SHA256SUMS" "$tmp/SHA256SUMS.sig"
done
ls "$dest" "$dest-forky" "$dest-trixie"

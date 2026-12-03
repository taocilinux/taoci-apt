#!/bin/sh
# Fetch packages the build host builds from other projects' sources (no releases
# upstream), verify them against SHA256SUMS and leave them in DEST (default
# extra-debs/). build-repo.sh adds DEST to every suite.
#   achilles: aupl (achillesorg/AUPL), ah (achillesorg/AchillesHub client)
#   taoci:    third-party packages Debian lacks (grub-btrfs)
#   (builder: taoci-gnu-linux packages/achilles/)
set -eu
base=${TAOCI_EXTRAS_URL:-https://iso.taocilinux.org/extras}
dest=${1:-extra-debs}
cd "$(dirname "$0")/.."
rm -rf "$dest"; mkdir -p "$dest"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for set in achilles taoci; do
    if ! curl -fsSL "$base/$set/SHA256SUMS" -o "$tmp/SHA256SUMS"; then
        echo "::warning::$base/$set has no staged packages; skipped"; continue
    fi
    awk '{print $2}' "$tmp/SHA256SUMS" | while read -r f; do
        case "$f" in *[!A-Za-z0-9._+~-]*|''|.*) echo "import-extras: bad file name '$f'" >&2; exit 1 ;; esac
        curl -fsSL "$base/$set/$f" -o "$tmp/$f"
    done
    (cd "$tmp" && sha256sum -c --quiet SHA256SUMS)
    mv "$tmp"/*.deb "$dest/"; rm -f "$tmp/SHA256SUMS"
done
ls "$dest"

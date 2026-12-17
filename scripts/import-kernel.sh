#!/bin/sh
# Fetch the newest Taoci kernel build staged by the build host, verify it, sign
# vmlinuz with the Taoci Secure Boot MOK and leave the packages in DEST
# (default: kernel-debs/). build-repo.sh adds DEST to the forky suite.
# Needs curl, sbsigntool, dpkg-deb. Secrets: MOK_KEY, MOK_CERT (PEM; see
# taoci-gnu-linux kernel/mok/gen-mok.sh). Without them the kernel is skipped:
# an unsigned kernel would not boot with Secure Boot on.
set -eu
base=${TAOCI_KERNEL_URL:-https://iso.taocilinux.org/kernel}
dest=${1:-kernel-debs}
cd "$(dirname "$0")/.."
rm -rf "$dest"; mkdir -p "$dest"
if [ -z "${MOK_KEY:-}" ] || [ -z "${MOK_CERT:-}" ]; then
    echo "::warning::MOK_KEY/MOK_CERT secrets not set: the Taoci kernel is not published (see kernel/mok/gen-mok.sh)"
    exit 0
fi
verify_sums() { # dir: SHA256SUMS must carry the build host's signature (keys/stage-allowed-signers)
    ssh-keygen -q -Y verify -f "$(dirname "$0")/../keys/stage-allowed-signers" -I taoci-build-host -n taoci-stage \
        -s "$1/SHA256SUMS.sig" < "$1/SHA256SUMS" >/dev/null ||
        { echo "::error::SHA256SUMS in $1 is not signed by the Taoci build host"; exit 1; }
}
name=$(curl -fsSL --retry 5 --retry-connrefused --connect-timeout 20 "$base/latest" | tr -d '[:space:]')
case "$name" in ''|*/*|.*) echo "import-kernel: bad latest pointer '$name'" >&2; exit 1 ;; esac
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
curl -fsSL --retry 5 --retry-connrefused --connect-timeout 20 "$base/$name/SHA256SUMS" -o "$tmp/SHA256SUMS"
curl -fsSL --retry 5 --retry-connrefused --connect-timeout 20 "$base/$name/SHA256SUMS.sig" -o "$tmp/SHA256SUMS.sig"
verify_sums "$tmp"
awk '{print $2}' "$tmp/SHA256SUMS" | while read -r f; do
    case "$f" in *[!A-Za-z0-9._+~-]*|'') echo "import-kernel: bad file name '$f'" >&2; exit 1 ;; esac
    curl -fsSL --retry 5 --retry-connrefused --connect-timeout 20 "$base/$name/$f" -o "$tmp/$f"
done
(cd "$tmp" && sha256sum -c --quiet SHA256SUMS)
umask 077
printf '%s\n' "$MOK_KEY" > "$tmp/mok.key"; printf '%s\n' "$MOK_CERT" > "$tmp/mok.crt"
umask 022
for f in "$tmp"/linux-image-[0-9]*.deb; do
    x="$tmp/x"; rm -rf "$x"; dpkg-deb -R "$f" "$x"
    for v in "$x"/boot/vmlinuz-*; do
        sbsign --key "$tmp/mok.key" --cert "$tmp/mok.crt" --output "$v.signed" "$v"
        sbverify --cert "$tmp/mok.crt" "$v.signed" >/dev/null
        mv "$v.signed" "$v"
        rel=${v#"$x"/}
        sed -i "s|^[0-9a-f]\{32\}  $rel\$|$(md5sum "$v" | cut -d' ' -f1)  $rel|" "$x/DEBIAN/md5sums"
        echo "signed $rel"
    done
    dpkg-deb --root-owner-group -Zxz --build "$x" "$f" >/dev/null
done
rm -f "$tmp/mok.key"
mv "$tmp"/*.deb "$dest/"
echo "import-kernel: $name -> $dest"; ls "$dest"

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
# Signing is not reproducible (sbsign stamps the time, dpkg-deb the mtimes): re-signing every hour published the
# same version with new bytes, so apt caches and mirrors saw hash mismatches and aptly on the build host refused
# the package. Reuse the signed .deb already published for this exact version: the release archive first (what
# installed systems have), then this repository. Each index is checked against the archive key (imported by the
# workflow before this step) and each candidate against the MOK certificate. Sign only a version not seen before.
gpg --batch --export > "$tmp/archive.gpg"
reuse_urls=${TAOCI_KERNEL_REUSE:-"https://repo.taocilinux.org/taoci/dists/current https://repo.taocilinux.org/taoci/dists/current-updates https://taocilinux.org/taoci-apt/dists/forky"}
reuse() { # staged.deb: replace it with a published, MOK-signed copy of the same package and version
    pkg=$(dpkg-deb -f "$1" Package); ver=$(dpkg-deb -f "$1" Version); arch=$(dpkg-deb -f "$1" Architecture)
    for d in $reuse_urls; do
        r="$tmp/reuse"; rm -rf "$r"; mkdir -p "$r"
        curl -fsSL --retry 3 --connect-timeout 20 "$d/InRelease" -o "$r/InRelease" 2>/dev/null || continue
        gpgv --keyring "$tmp/archive.gpg" --output "$r/Release" "$r/InRelease" 2>/dev/null || continue
        curl -fsSL --retry 3 --connect-timeout 20 "$d/main/binary-$arch/Packages" -o "$r/Packages" 2>/dev/null || continue
        want=$(awk -v f="main/binary-$arch/Packages" '/^SHA256:/{s=1;next} /^[^ ]/{s=0} s && $3==f {print $1}' "$r/Release")
        [ -n "$want" ] && [ "$(sha256sum < "$r/Packages" | cut -d' ' -f1)" = "$want" ] || continue
        set -- "$1" $(awk -v p="$pkg" -v v="$ver" '/^Package: /{q=($2==p)} /^Version: /{w=($2==v)}
            /^Filename: /{f=$2} /^SHA256: /{h=$2} /^$/{if(q&&w&&f!=""){print f, h; exit} q=w=0; f=h=""}
            END{if(q&&w&&f!="")print f, h}' "$r/Packages" | head -1)
        [ -n "${2:-}" ] || continue
        curl -fsSL --retry 3 --connect-timeout 20 "${d%/dists/*}/$2" -o "$r/pkg.deb" 2>/dev/null || continue
        [ "$(sha256sum < "$r/pkg.deb" | cut -d' ' -f1)" = "$3" ] || continue
        dpkg-deb -x "$r/pkg.deb" "$r/x"
        for v in "$r"/x/boot/vmlinuz-*; do sbverify --cert "$tmp/mok.crt" "$v" >/dev/null 2>&1 || continue 2; done
        mv "$r/pkg.deb" "$1"; echo "reused the published $pkg $ver from $d"; return 0
    done
    return 1
}
for f in "$tmp"/linux-image-[0-9]*.deb; do
    reuse "$f" && continue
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

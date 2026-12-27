# taoci-apt

Signed APT repository for Taoci GNU/Linux (Debian testing "forky", amd64 and arm64; suite `trixie` kept for older installs), published with GitHub Pages at
`https://taocilinux.org/taoci-apt` (the taocilinux Pages domain).

## How it works

- `debs/` holds the released `.deb` files (small, architecture `all` for now).
- `debs-forky/` holds packages published to forky (testing) only: taoci-base from 26.11-13 on, which moves APT and os-release to forky, and the packages that need it (taoci-tuning, taoci-security-defaults, taoci-snapshot, taoci-tools-helper, taoci-no-glaze, taoci-no-apps). Trixie systems keep taoci-base 26.11-11 from `debs/` until they migrate (`scripts/migrate-to-forky.sh` in taoci-gnu-linux).
- On every push to `main`, `.github/workflows/publish.yml` imports the signing key from the `APT_SIGNING_KEY`
  secret, runs `scripts/import-kernel.sh` and `scripts/build-repo.sh` (reprepro, suites `forky` and `trixie`, component `main`) and deploys the result to Pages,
  together with the public key as `taoci-archive-keyring.gpg` / `.asc`.
- The generated repository is never committed; only the `.deb` inputs are.
- The Taoci kernel is too big for git. The build host stages each build at
  `https://iso.taocilinux.org/kernel/` (taoci-gnu-linux `kernel/`); the workflow, also run daily, fetches the newest,
  checks `SHA256SUMS`, signs `vmlinuz` with the Secure Boot MOK (secrets `MOK_KEY`, `MOK_CERT`) and adds it to `forky`
  only. Without those secrets the kernel is skipped with a warning.
- Packages built from other projects that publish no `.deb` (`aupl` from achillesorg/AUPL, `ah`, the AchillesHub
  client) are built by the build host when upstream changes (taoci-gnu-linux `packages/achilles/`) and staged at
  `https://iso.taocilinux.org/extras/`; `scripts/import-extras.sh` adds them to every suite, together with the
  `taoci` set (grub-btrfs, taoci-grub-theme). The `desktop` set (Glaze and the Taoci apps) and
  the `init` set (dinit, taoci-dinit) are built against Taoci 26.12 and go to
  `forky` only. A set that is not staged is skipped with a warning.
- Projects that ship their own `.deb` on GitHub releases (AbsentMotion, sing-box) are listed in `releases.list`, checked against the release checksums.
  `scripts/import-releases.sh` takes the `.deb` from each latest release, checks it against that release's
  `SHA256SUMS.txt` and adds it to every suite, so a new release lands within the hour.
- The workflow runs on push and every 3 hours. The build host mirrors the published repository to R2
  (`https://repo.taocilinux.org/apt`) every hour.

## Releasing a package

```bash
scripts/add-deb.sh --forky path/to/taoci-base_26.12-7_all.deb   # without --forky: debs/, both suites
git add debs debs-forky && git commit -m "taoci-base 26.12-7" && git push
```

Installed systems read `https://repo.taocilinux.org/taoci`, which takes new versions from the `forky` suite here once
a day (taoci-infra `release/refresh.sh`).

## One-time setup (maintainer)

1. Signing key, kept off any shared machine:
   `gpg --batch --passphrase '' --quick-gen-key "Taoci GNU/Linux Archive <apt@taocilinux.org>" ed25519 sign never`
2. Store it as a repository secret:
   `gpg --armor --export-secret-keys apt@taocilinux.org | gh secret set APT_SIGNING_KEY -R taocilinux/taoci-apt`

The key in use was generated before the rename, so its user ID still reads "Kiln GNU/Linux Archive <apt@kiln.mandrusia.tech>". The fingerprint is what apt checks; the name does not matter.

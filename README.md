# taoci-apt

Signed APT repository for Taoci GNU/Linux (Debian 13 "trixie", amd64 and arm64), published with GitHub Pages at
`https://taocilinux.org/taoci-apt` (the taocilinux Pages domain).

## How it works

- `debs/` holds the released `.deb` files (small, architecture `all` for now).
- On every push to `main`, `.github/workflows/publish.yml` imports the signing key from the `APT_SIGNING_KEY`
  secret, runs `scripts/build-repo.sh` (reprepro, suite `trixie`, component `main`) and deploys the result to Pages,
  together with the public key as `taoci-archive-keyring.gpg` / `.asc`.
- The generated repository is never committed; only the `.deb` inputs are.

## Releasing a package

```bash
scripts/add-deb.sh path/to/taoci-base_26.11-6_all.deb
git add debs && git commit -m "taoci-base 26.11-6" && git push
```

## One-time setup (maintainer)

1. Signing key, kept off any shared machine:
   `gpg --batch --passphrase '' --quick-gen-key "Taoci GNU/Linux Archive <apt@taocilinux.org>" ed25519 sign never`
2. Store it as a repository secret:
   `gpg --armor --export-secret-keys apt@taocilinux.org | gh secret set APT_SIGNING_KEY -R taocilinux/taoci-apt`

The key in use was generated before the rename, so its user ID still reads "Kiln GNU/Linux Archive <apt@kiln.mandrusia.tech>". The fingerprint is what apt checks; the name does not matter.

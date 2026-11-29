# kiln-apt

Signed APT repository for Kiln GNU/Linux (Debian 13 "trixie", amd64 and arm64), published with GitHub Pages at
`https://apt.kiln.mandrusia.tech`.

## How it works

- `debs/` holds the released `.deb` files (small, architecture `all` for now).
- On every push to `main`, `.github/workflows/publish.yml` imports the signing key from the `APT_SIGNING_KEY`
  secret, runs `scripts/build-repo.sh` (reprepro, suite `trixie`, component `main`) and deploys the result to Pages,
  together with the public key as `kiln-archive-keyring.gpg` / `.asc`.
- The generated repository is never committed; only the `.deb` inputs are.

## Releasing a package

```bash
scripts/add-deb.sh path/to/kiln-base_26.11-6_all.deb
git add debs && git commit -m "kiln-base 26.11-6" && git push
```

## One-time setup (maintainer)

1. Signing key, kept off any shared machine:
   `gpg --batch --passphrase '' --quick-gen-key "Kiln GNU/Linux Archive <apt@kiln.mandrusia.tech>" ed25519 sign never`
2. Store it as a repository secret:
   `gpg --armor --export-secret-keys apt@kiln.mandrusia.tech | gh secret set APT_SIGNING_KEY -R kilnorg/kiln-apt`
3. DNS: `apt.kiln.mandrusia.tech` CNAME `kilnorg.github.io`, then set the custom domain in the repository's Pages settings.

# Releasing

A release is one tag. Pushing `vX.Y.Z` runs `.github/workflows/release.yml`, which:

1. checks that the tag matches the version in `debian/changelog`,
2. builds `pve-tty-dashboard_X.Y.Z_all.deb` in a Debian trixie container and runs lintian,
3. attaches the `.deb` to a GitHub Release,
4. adds it to the signed APT repository on the `gh-pages` branch, which GitHub Pages serves at
   `https://owenorcan.github.io/pve-tty-dashboard`.

## One-time setup

### 1. APT signing key

apt refuses unsigned repositories, so the workflow signs the repository metadata with a key
kept in the `APT_SIGNING_KEY` Actions secret. The key has no passphrase because CI has to use it
unattended. Treat the exported file like any other secret.

```sh
gpg --batch --passphrase '' --quick-gen-key \
  "pve-tty-dashboard APT signing key <owenorcan@gmail.com>" rsa4096 sign 5y
gpg --list-secret-keys --keyid-format long "pve-tty-dashboard APT signing key"
FPR=<the fingerprint printed above>
gpg --armor --export-secret-keys "$FPR" > ~/.secrets/pve-tty-dashboard-apt-signing.asc
gh secret set APT_SIGNING_KEY -R OwenOrcan/pve-tty-dashboard < ~/.secrets/pve-tty-dashboard-apt-signing.asc
```

Keep the backup in `~/.secrets/`. If the key is lost, users have to download a new public key.

### 2. GitHub Pages

The first release run creates the `gh-pages` branch. After that run, turn on Pages for it once:

```sh
gh api -X POST repos/OwenOrcan/pve-tty-dashboard/pages \
  -f "source[branch]=gh-pages" -f "source[path]=/"
```

Pages needs the repository to be public, unless the account has a paid plan.

## Each release

1. Update `debian/changelog`: a new entry on top with the new version (run `dch -v X.Y.Z` on a
   Debian machine, or edit by hand in the same format).
2. Update `PTD_VERSION` in `bin/pve-tty-dashboard` and the version in `debian/pve-tty-dashboard.1`.
3. Merge to `main` with CI green.
4. Tag and push:

   ```sh
   git tag -a vX.Y.Z -m "pve-tty-dashboard X.Y.Z"
   git push origin vX.Y.Z
   ```

5. Check on a node: `apt update && apt install --only-upgrade pve-tty-dashboard`. A running
   dashboard restarts on its own during the upgrade.

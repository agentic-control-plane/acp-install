# install.sh is a mirror

`install.sh` in this repo is **not authored here**. It is a byte-for-byte
mirror of the canonical installer served at:

> https://agenticcontrolplane.com/install.sh

The canonical source lives in the **agenticcontrolplane.com marketing repo**,
because that is where harness integrations land (a new harness ships its
detection block there and deploys). This repo carries an identical copy so the
GitHub install path and the raw-repo path never disagree.

## Why a canonical + a mirror, not one file

The `curl -sf https://agenticcontrolplane.com/install.sh | bash` one-liner
doesn't follow redirects (`-sf`, no `-L`), so the file has to physically exist
at both locations. Keeping them identical is enforced by CI rather than by
memory — the two copies drifted for weeks once, in both directions, before this
gate existed (2026-08).

## The rule

1. **Author install.sh changes in the marketing repo**, deploy them, so the
   canonical URL updates.
2. **Resync this mirror** from canonical:
   ```bash
   curl -fsS https://agenticcontrolplane.com/install.sh -o install.sh
   git add install.sh && git commit -m "sync install.sh from canonical"
   ```
3. `.github/workflows/install-sync-check.yml` fails the build if this repo's
   `install.sh` differs from the live canonical — on push, on PR, and daily —
   so drift in either direction is caught, not discovered. Once this repo
   carries `install.ps1`, the same job checks it against
   https://agenticcontrolplane.com/install.ps1, and it is resynced the same way.

## The npm package

`packages/install` is published to npm as `@agenticcontrolplane/install`
(`npx -y @agenticcontrolplane/install`). The tarball bundles this repo's
`install.sh` (and `install.ps1` when present) byte for byte, with a
`scripts/manifest.json` of their sha256 that the package checks before running
anything. The chain is canonical site → this mirror → npm tarball.

To release:

1. Resync the mirror (above) and let `install-sync-check.yml` pass.
2. Bump `version` in `packages/install/package.json` and commit it to `main`.
3. Tag that commit and push the tag:
   ```bash
   v="$(node -p 'require("./packages/install/package.json").version')"
   git tag "install-v$v" && git push origin "install-v$v"
   ```
4. `.github/workflows/publish-install.yml` checks the tagged commit is on
   `main`, runs `node --test "test/*.test.mjs"`, checks the tag equals
   `install-v<version>`, checks each mirrored installer's sha256
   against `https://agenticcontrolplane.com/<file>.sha256`, then runs
   `npm publish --provenance --access public` through npm trusted publishing
   (no npm token is stored in this repo).

Tagging stays a manual step: an installer release is a critical path.

`.github/workflows/npm-drift.yml` runs daily. It downloads the latest published
tarball and fails when its bundled installer differs from the live checksums.
That failure means the package is behind the site: resync and release.

The first publish is manual, from a real terminal. First run the tests and
compare `install.sh` with the live checksum, then publish from
`packages/install`:

```bash
node --test "test/*.test.mjs"
test "$(shasum -a 256 install.sh | awk '{print $1}')" = \
     "$(curl -fsS https://agenticcontrolplane.com/install.sh.sha256 | awk '{print $1}')" \
  && echo "install.sh matches the live checksum"
cd packages/install && npm publish --access public
```

After it, set the package's trusted publisher
on npmjs.com to repository `agentic-control-plane/acp-install`, workflow
`publish-install.yml`.

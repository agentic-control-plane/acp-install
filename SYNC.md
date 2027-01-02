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

1. Before deploy, run `node scripts/check-hook-release.mjs /path/to/reviewed-plugin /path/to/site` to compare the candidate installer and its website checksum with the reviewed plugin. After deploy, resync the mirror (above), including the identical `bin/decide.mjs` from the pinned plugin commit as `decide.mjs`. Run `node scripts/check-hook-release.mjs /path/to/reviewed-plugin` without a site path to check the actual mirror. Let `install-sync-check.yml` pass.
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

Tagging stays a manual step: an installer release is a critical path. Retire superseded pending releases before approving a new one. After publishing, verify `npm view @agenticcontrolplane/install dist-tags.latest --prefer-online` matches the approved version and run the npm drift workflow against the published tarball. A successful tag push alone does not mean users can install the update.

`.github/workflows/npm-drift.yml` runs daily and immediately after npm publication. The post-publish check waits for the registry's `latest` tag to propagate without retrying publication. It compares the actual served bytes as well as the published digest. A separate Ubuntu job runs the public `npx` upgrade in a temporary home with terminal input open, a mock Hermes prompt and no real workspace key. A 90-second timeout catches invisible reads. The real Hermes installation is tested separately by `harness-canary.yml`. It downloads the latest published
tarball and fails when its bundled installer differs from the live checksums.
That failure means the package is behind the site: resync and release.

The first publish is manual, from a real terminal at the repo root, with
Node 22 (the glob form of `node --test` needs Node 21 or newer). The chain
stops before `npm publish` if a test fails or the checksum differs:

```bash
node --test "test/*.test.mjs" \
&& { have="$(shasum -a 256 install.sh | awk '{print $1}')"; \
     want="$(curl -fsS https://agenticcontrolplane.com/install.sh.sha256 | awk '{print $1}')"; \
     if [ -n "$want" ] && [ "$have" = "$want" ]; then echo "install.sh matches the live checksum"; \
     else echo "install.sh ($have) does not match the live checksum (${want:-none}). Resync first." >&2; false; fi; } \
&& cd packages/install \
&& npm pack --dry-run \
&& npm publish --access public
```

The `npm pack --dry-run` listing must contain `scripts/install.sh` and
`scripts/manifest.json` (and `scripts/install.ps1` once the mirror has it).
If they are missing, stop: the build did not run.

After it, set the package's trusted publisher
on npmjs.com to repository `agentic-control-plane/acp-install`, workflow
`publish-install.yml`, environment `npm-publish`. That environment (repo
Settings → Environments) has a required reviewer, so every tagged release
waits for an approval before it publishes.

Before the first publish, also:

- Restrict who can create `install-v*` tags (a tag ruleset), or run the
  publish job in a protected environment and name that environment in the
  npm trusted-publisher settings. The workflow's checks live in the workflow
  file of the tagged commit, so whoever can push a tag can change them.
- Do not publish a version whose bundled installer does not yet write
  `~/.acp/bin/acp-connect` (`acp-connect.cjs` on Windows). Otherwise `connect` tells a user who has ACP
  installed that it is not installed.

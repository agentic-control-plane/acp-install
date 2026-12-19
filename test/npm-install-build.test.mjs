// packages/install: build.mjs bundles the installer scripts byte for byte and
// records their sha256 and revisions; package.json keeps the shape the npx
// entry point depends on (one bin, no dependencies, no install scripts).

import { test } from "node:test";
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { existsSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import { tmpdir } from "node:os";
import { build } from "../packages/install/build.mjs";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..");
const PKG_DIR = join(ROOT, "packages", "install");
const sha = (buf) => createHash("sha256").update(buf).digest("hex");

function fakeSource({ ps1 = true } = {}) {
  const dir = mkdtempSync(join(tmpdir(), "acp-npm-src-"));
  // Bytes that a text-mode copy would change: CRLF, a tab, non-ASCII.
  writeFileSync(join(dir, "install.sh"), '#!/usr/bin/env bash\r\nACP_INSTALLER_REV="2026-11-25"\n\techo "héllo"\n');
  if (ps1) writeFileSync(join(dir, "install.ps1"), "param()\r\n$AcpInstallerRev = '2026-11-24'\r\nWrite-Host 'ok'\r\n");
  return dir;
}

test("build copies both scripts byte for byte and records hashes and revisions", () => {
  const src = fakeSource();
  const out = join(mkdtempSync(join(tmpdir(), "acp-npm-out-")), "scripts");
  const m = build({ srcDir: src, outDir: out });
  for (const name of ["install.sh", "install.ps1"]) {
    const a = readFileSync(join(src, name));
    const b = readFileSync(join(out, name));
    assert.ok(a.equals(b), `${name} is not byte-identical`);
    assert.equal(m.files[name].sha256, sha(a));
  }
  assert.equal(m.rev_sh, "2026-11-25");
  assert.equal(m.rev_ps1, "2026-11-24");
  assert.deepEqual(JSON.parse(readFileSync(join(out, "manifest.json"), "utf8")), m);
});

test("build without install.ps1 bundles install.sh only", () => {
  const src = fakeSource({ ps1: false });
  const out = join(mkdtempSync(join(tmpdir(), "acp-npm-out-")), "scripts");
  const m = build({ srcDir: src, outDir: out });
  assert.deepEqual(Object.keys(m.files), ["install.sh"]);
  assert.equal(m.rev_ps1, "");
  assert.equal(existsSync(join(out, "install.ps1")), false);
});

test("build clears a stale install.ps1 from an earlier build", () => {
  const out = join(mkdtempSync(join(tmpdir(), "acp-npm-out-")), "scripts");
  build({ srcDir: fakeSource(), outDir: out });
  assert.ok(existsSync(join(out, "install.ps1")));
  build({ srcDir: fakeSource({ ps1: false }), outDir: out });
  assert.equal(existsSync(join(out, "install.ps1")), false);
});

test("a missing revision is recorded as an empty string", () => {
  const src = mkdtempSync(join(tmpdir(), "acp-npm-src-"));
  writeFileSync(join(src, "install.sh"), "#!/usr/bin/env bash\necho hi\n");
  writeFileSync(join(src, "install.ps1"), "Write-Host hi\n");
  const m = build({ srcDir: src, outDir: join(src, "out") });
  assert.equal(m.rev_sh, "");
  assert.equal(m.rev_ps1, "");
});

test("build fails when install.sh is missing", () => {
  const src = mkdtempSync(join(tmpdir(), "acp-npm-src-"));
  assert.throws(() => build({ srcDir: src, outDir: join(src, "out") }), /install\.sh not found/);
});

test("the repo's install.sh revision is readable by build", () => {
  const src = readFileSync(join(ROOT, "install.sh"), "utf8");
  assert.match(src, /^ACP_INSTALLER_REV="[^"]+"/m);
});

test("package.json keeps the published shape", () => {
  const pkg = JSON.parse(readFileSync(join(PKG_DIR, "package.json"), "utf8"));
  assert.equal(pkg.name, "@agenticcontrolplane/install");
  assert.equal(pkg.type, "module");
  assert.deepEqual(pkg.bin, { "acp-install": "bin/acp-install.mjs" });
  assert.equal(pkg.dependencies, undefined);
  assert.equal(pkg.optionalDependencies, undefined);
  assert.equal(pkg.peerDependencies, undefined);
  for (const hook of ["preinstall", "install", "postinstall", "prepare"]) {
    assert.equal(pkg.scripts?.[hook], undefined, `${hook} script must not exist`);
  }
  assert.equal(pkg.scripts.prepack, "node build.mjs");
  assert.equal(pkg.engines.node, ">=18");
  assert.deepEqual(pkg.files, ["bin", "lib", "scripts", "README.md", "LICENSE"]);
  assert.equal(pkg.repository.directory, "packages/install");
});

test("the package licence matches the repo licence", () => {
  assert.equal(readFileSync(join(PKG_DIR, "LICENSE"), "utf8"), readFileSync(join(ROOT, "LICENSE"), "utf8"));
});

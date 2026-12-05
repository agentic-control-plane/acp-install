// Copies the installer scripts from the repo root into scripts/ byte for byte
// and writes scripts/manifest.json with each file's sha256 and the installer
// revisions. Runs on `npm pack` / `npm publish` (prepack). scripts/ is not
// committed; it exists only in the published tarball.

import { createHash } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const HERE = dirname(fileURLToPath(import.meta.url));

const REV_SH = /^ACP_INSTALLER_REV="([^"]*)"/m;
const REV_PS1 = /^\$AcpInstallerRev\s*=\s*'([^']*)'/m;

export function sha256(buf) {
  return createHash("sha256").update(buf).digest("hex");
}

export function build({ srcDir = resolve(HERE, "../.."), outDir = join(HERE, "scripts") } = {}) {
  const shPath = join(srcDir, "install.sh");
  if (!existsSync(shPath)) {
    throw new Error(`install.sh not found in ${srcDir}`);
  }
  rmSync(outDir, { recursive: true, force: true });
  mkdirSync(outDir, { recursive: true });

  const manifest = { rev_sh: "", rev_ps1: "", files: {} };
  for (const name of ["install.sh", "install.ps1"]) {
    const src = join(srcDir, name);
    if (!existsSync(src)) continue;
    const buf = readFileSync(src);
    writeFileSync(join(outDir, name), buf, { mode: name === "install.sh" ? 0o755 : 0o644 });
    manifest.files[name] = { sha256: sha256(buf) };
    const text = buf.toString("utf8");
    if (name === "install.sh") manifest.rev_sh = (text.match(REV_SH) || [])[1] || "";
    else manifest.rev_ps1 = (text.match(REV_PS1) || [])[1] || "";
  }
  writeFileSync(join(outDir, "manifest.json"), JSON.stringify(manifest, null, 2) + "\n");
  return manifest;
}

if (process.argv[1] && realpathSync(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const m = build();
  const names = Object.keys(m.files).join(", ");
  console.log(`bundled ${names} (installer ${m.rev_sh || "unknown"}${m.rev_ps1 ? `, ps1 ${m.rev_ps1}` : ""})`);
}

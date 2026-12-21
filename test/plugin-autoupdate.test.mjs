// The installer turns on Claude Code's marketplace auto-update for the
// `acp` marketplace (off by default for third-party marketplaces), so a
// machine never sits on an old governance hook. Evidence: a machine ran
// 0.31.0 while 0.36.2 was current and an enforcement-divergence alert
// fired on it. This pins the settings.json write: on by default, a user's
// explicit autoUpdate:false is kept, other settings are untouched.
//
// Run with: node --test test/plugin-autoupdate.test.mjs

import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, writeFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..");
const SRC = readFileSync(join(ROOT, "install.sh"), "utf8");
const m = SRC.match(/CLAUDE_PLUGIN_AUTOUPDATE="\$\(node -e "\n([\s\S]*?)\n\s*" "\$\(_acp_np "\$CLAUDE_SETTINGS"\)"/);
assert.ok(m, "auto-update block found in install.sh");
const SCRIPT = m[1];

function run(initial) {
  const dir = mkdtempSync(join(tmpdir(), "acp-autoupdate-"));
  const p = join(dir, "settings.json");
  if (initial !== undefined) writeFileSync(p, typeof initial === "string" ? initial : JSON.stringify(initial));
  try {
    const out = execFileSync(process.execPath, ["-e", SCRIPT, p], { encoding: "utf8" });
    let after = null;
    try { after = JSON.parse(readFileSync(p, "utf8")); } catch {}
    return { out, after };
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

test("fresh settings: acp marketplace gets autoUpdate:true with its github source", () => {
  const { out, after } = run({ hooks: { Stop: [] }, theme: "dark" });
  assert.equal(out, "on");
  assert.deepEqual(after.extraKnownMarketplaces.acp, {
    source: { source: "github", repo: "agentic-control-plane/claude-code-acp-plugin" },
    autoUpdate: true,
  });
  assert.equal(after.theme, "dark");
  assert.deepEqual(after.hooks, { Stop: [] });
});

test("other marketplaces and an existing acp source are preserved", () => {
  const other = { source: { source: "github", repo: "someone/else" } };
  const src = { source: "git", url: "https://example.invalid/fork.git" };
  const { after } = run({ extraKnownMarketplaces: { other, acp: { source: src } } });
  assert.deepEqual(after.extraKnownMarketplaces.other, other);
  assert.deepEqual(after.extraKnownMarketplaces.acp, { source: src, autoUpdate: true });
});

test("a user's explicit autoUpdate:false is kept", () => {
  const initial = { extraKnownMarketplaces: { acp: { source: { source: "github", repo: "agentic-control-plane/claude-code-acp-plugin" }, autoUpdate: false } } };
  const { out, after } = run(initial);
  assert.equal(out, "kept-off");
  assert.deepEqual(after, initial);
});

test("already on: reports on, file unchanged", () => {
  const initial = { extraKnownMarketplaces: { acp: { source: { source: "github", repo: "x/y" }, autoUpdate: true } } };
  const { out, after } = run(initial);
  assert.equal(out, "on");
  assert.deepEqual(after, initial);
});

test("unreadable settings.json is never overwritten", () => {
  const { out } = run("{ not json");
  assert.equal(out, "unreadable");
});

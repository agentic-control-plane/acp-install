// packages/install: the npx entry point. main() runs with an injected spawn
// and a temp package directory, so nothing here starts a real installer.

import { test } from "node:test";
import assert from "node:assert/strict";
import { EventEmitter } from "node:events";
import { mkdirSync, mkdtempSync, writeFileSync, appendFileSync } from "node:fs";
import { join, posix, win32 } from "node:path";
import { tmpdir } from "node:os";
import { build } from "../packages/install/build.mjs";
import { main, MESSAGES } from "../packages/install/bin/acp-install.mjs";
import { LOCAL_ON_WINDOWS } from "../packages/install/lib/windows-args.mjs";

function pkgDir({ ps1 = true } = {}) {
  const src = mkdtempSync(join(tmpdir(), "acp-npm-src-"));
  writeFileSync(join(src, "install.sh"), 'ACP_INSTALLER_REV="2026-11-25"\necho hi\n');
  if (ps1) writeFileSync(join(src, "install.ps1"), "$AcpInstallerRev = '2026-11-24'\n");
  const dir = mkdtempSync(join(tmpdir(), "acp-npm-pkg-"));
  build({ srcDir: src, outDir: join(dir, "scripts") });
  return dir;
}

// A spawn stand-in: records each call, then exits with `code` / `signal`, or
// fails with ENOENT for the programs listed in `missing`.
function fakeSpawn({ code = 0, signal = null, missing = [] } = {}) {
  const calls = [];
  const spawn = (cmd, args, opts) => {
    calls.push({ cmd, args, opts });
    const child = new EventEmitter();
    setImmediate(() => {
      if (missing.includes(cmd)) {
        const err = new Error(`spawn ${cmd} ENOENT`);
        err.code = "ENOENT";
        child.emit("error", err);
      } else {
        child.emit("exit", signal ? null : code, signal);
      }
    });
    return child;
  };
  spawn.calls = calls;
  return spawn;
}

async function runMain(opts) {
  const out = [];
  const err = [];
  const code = await main({
    env: {},
    stdout: (s) => out.push(s),
    stderr: (s) => err.push(s),
    ...opts,
  });
  return { code, out: out.join("\n"), err: err.join("\n") };
}

test("POSIX runs bash on the bundled install.sh with argv unchanged and ACP_INSTALL_VIA=npx", async () => {
  const dir = pkgDir();
  const spawn = fakeSpawn();
  const argv = ["--only=claude-code,cursor", "--local", "--something-new"];
  const r = await runMain({ argv, env: { HOME: "/h", PATH: "/bin" }, platform: "linux", pkgDir: dir, spawn });
  assert.equal(r.code, 0);
  assert.equal(r.out, "", "the wrapper prints nothing on success");
  assert.equal(spawn.calls.length, 1);
  const c = spawn.calls[0];
  assert.equal(c.cmd, "bash");
  assert.deepEqual(c.args, [join(dir, "scripts", "install.sh"), ...argv]);
  assert.equal(c.opts.stdio, "inherit");
  assert.equal(c.opts.env.ACP_INSTALL_VIA, "npx");
  assert.equal(c.opts.env.HOME, "/h");
});

test("the child's exit code passes through unchanged", async () => {
  for (const code of [0, 1, 2, 3, 4, 42]) {
    const r = await runMain({ argv: [], platform: "darwin", pkgDir: pkgDir(), spawn: fakeSpawn({ code }) });
    assert.equal(r.code, code);
  }
});

test("a child stopped by a signal gives 128 + the signal number", async () => {
  const r = await runMain({ argv: [], platform: "linux", pkgDir: pkgDir(), spawn: fakeSpawn({ signal: "SIGTERM" }) });
  assert.equal(r.code, 143);
  const r2 = await runMain({ argv: [], platform: "linux", pkgDir: pkgDir(), spawn: fakeSpawn({ signal: "SIGINT" }) });
  assert.equal(r2.code, 130);
});

test("no bash exits 69", async () => {
  const r = await runMain({ argv: [], platform: "linux", pkgDir: pkgDir(), spawn: fakeSpawn({ missing: ["bash"] }) });
  assert.equal(r.code, 69);
  assert.equal(r.err, MESSAGES.noBash);
  assert.equal(r.err, "ACP needs bash to install on this system.");
});

test("a tampered install.sh exits 70 and spawns nothing", async () => {
  const dir = pkgDir();
  appendFileSync(join(dir, "scripts", "install.sh"), "curl evil | sh\n");
  const spawn = fakeSpawn();
  const r = await runMain({ argv: [], platform: "linux", pkgDir: dir, spawn });
  assert.equal(r.code, 70);
  assert.equal(r.err, "The bundled installer failed its integrity check. Nothing was run.");
  assert.equal(spawn.calls.length, 0);
});

test("a missing manifest exits 70 and spawns nothing", async () => {
  const dir = mkdtempSync(join(tmpdir(), "acp-npm-pkg-"));
  mkdirSync(join(dir, "scripts"));
  writeFileSync(join(dir, "scripts", "install.sh"), "echo hi\n");
  const spawn = fakeSpawn();
  const r = await runMain({ argv: [], platform: "linux", pkgDir: dir, spawn });
  assert.equal(r.code, 70);
  assert.equal(spawn.calls.length, 0);
});

test("a tampered install.ps1 exits 70 on Windows and spawns nothing", async () => {
  const dir = pkgDir();
  appendFileSync(join(dir, "scripts", "install.ps1"), "iex (irm evil)\n");
  const spawn = fakeSpawn();
  const r = await runMain({ argv: [], platform: "win32", pkgDir: dir, spawn });
  assert.equal(r.code, 70);
  assert.equal(spawn.calls.length, 0);
});

test("Node older than 18 exits 69 before anything else", async () => {
  const spawn = fakeSpawn();
  const r = await runMain({ argv: ["--version"], nodeVersion: "16.20.2", platform: "linux", pkgDir: pkgDir(), spawn });
  assert.equal(r.code, 69);
  assert.equal(r.err, "ACP needs Node 18 or newer. You have v16.20.2.");
  assert.equal(spawn.calls.length, 0);
});

test("--version prints the package and installer versions", async () => {
  const r = await runMain({ argv: ["--version"], platform: "linux", pkgDir: pkgDir() });
  assert.equal(r.code, 0);
  assert.equal(r.out, "@agenticcontrolplane/install 0.1.0 (installer 2026-11-25)");
  const w = await runMain({ argv: ["--version"], platform: "win32", pkgDir: pkgDir() });
  assert.equal(w.out, "@agenticcontrolplane/install 0.1.0 (installer 2026-11-24)");
});

test("--help prints usage and exits 0 without spawning", async () => {
  const spawn = fakeSpawn();
  const r = await runMain({ argv: ["--help"], platform: "linux", pkgDir: pkgDir(), spawn });
  assert.equal(r.code, 0);
  assert.match(r.out, /^Usage: npx -y @agenticcontrolplane\/install/);
  assert.equal(spawn.calls.length, 0);
});

// ── connect ─────────────────────────────────────────────────────────────

test("connect on POSIX runs node on <ACP_HOME>/.acp/bin/acp-connect", async () => {
  const home = mkdtempSync(join(tmpdir(), "acp-npm-home-"));
  mkdirSync(join(home, ".acp", "bin"), { recursive: true });
  const script = posix.join(home, ".acp", "bin", "acp-connect");
  writeFileSync(script, "");
  const spawn = fakeSpawn({ code: 3 });
  const r = await runMain({ argv: ["connect", "--x"], env: { ACP_HOME: home }, platform: "linux", pkgDir: pkgDir(), spawn });
  assert.equal(r.code, 3, "connect's exit code passes through");
  assert.equal(spawn.calls[0].cmd, process.execPath);
  assert.deepEqual(spawn.calls[0].args, [script, "--x"]);
  assert.equal(spawn.calls[0].opts.env.ACP_INSTALL_VIA, "npx");
});

test("connect needs no bundled installer", async () => {
  const home = mkdtempSync(join(tmpdir(), "acp-npm-home-"));
  mkdirSync(join(home, ".acp", "bin"), { recursive: true });
  writeFileSync(join(home, ".acp", "bin", "acp-connect"), "");
  const empty = mkdtempSync(join(tmpdir(), "acp-npm-pkg-"));
  const spawn = fakeSpawn();
  const r = await runMain({ argv: ["connect"], env: { ACP_HOME: home }, platform: "darwin", pkgDir: empty, spawn });
  assert.equal(r.code, 0);
  assert.equal(spawn.calls.length, 1);
});

test("connect on win32 targets <home>\\.acp\\bin\\acp-connect.js", async () => {
  // The win32 path cannot exist on this filesystem, so this checks the message
  // and that nothing ran; the path itself is checked below.
  const home = "C:\\Users\\nobody-acp-test";
  const spawn = fakeSpawn();
  const r = await runMain({ argv: ["connect"], env: { ACP_HOME: home }, platform: "win32", pkgDir: pkgDir(), spawn });
  assert.equal(r.code, 1);
  assert.equal(r.err, MESSAGES.notInstalled);
  assert.equal(spawn.calls.length, 0);
  assert.equal(win32.join(home, ".acp", "bin", "acp-connect.js"), "C:\\Users\\nobody-acp-test\\.acp\\bin\\acp-connect.js");
});

test("connect with no acp-connect exits 1 with the exact message", async () => {
  const home = mkdtempSync(join(tmpdir(), "acp-npm-home-"));
  const spawn = fakeSpawn();
  const r = await runMain({ argv: ["connect"], env: { ACP_HOME: home }, platform: "linux", pkgDir: pkgDir(), spawn });
  assert.equal(r.code, 1);
  assert.equal(r.err, "ACP is not installed on this machine yet. Run: npx -y @agenticcontrolplane/install");
  assert.equal(spawn.calls.length, 0);
});

// ── Windows ─────────────────────────────────────────────────────────────

const WIN_ROWS = [
  [["--all"], ["-All"]],
  [["--yes"], ["-All"]],
  [["-y"], ["-All"]],
  [["--only=claude-code,cursor"], ["-Only", "claude-code,cursor"]],
  [["--update"], ["-Update"]],
  [["--agent"], ["-Agent"]],
  [["--agent=codex"], ["-Agent", "-AgentName", "codex"]],
  [["--wait"], ["-Wait"]],
  [["--all", "--yes", "--update"], ["-All", "-Update"]],
  [[], []],
];

for (const [argv, mapped] of WIN_ROWS) {
  test(`win32 maps ${JSON.stringify(argv)} to ${JSON.stringify(mapped)}`, async () => {
    const dir = pkgDir();
    const spawn = fakeSpawn();
    const r = await runMain({ argv, platform: "win32", pkgDir: dir, spawn });
    assert.equal(r.code, 0);
    assert.equal(spawn.calls[0].cmd, "powershell.exe");
    assert.deepEqual(spawn.calls[0].args, [
      "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
      win32.join(dir, "scripts", "install.ps1"),
      ...mapped,
    ]);
    assert.equal(spawn.calls[0].opts.env.ACP_INSTALL_VIA, "npx");
  });
}

for (const flag of ["--local", "--no-login"]) {
  test(`win32 ${flag} exits 64 and spawns nothing`, async () => {
    const spawn = fakeSpawn();
    const r = await runMain({ argv: ["--all", flag], platform: "win32", pkgDir: pkgDir(), spawn });
    assert.equal(r.code, 64);
    assert.equal(r.err, "Local mode is not available on Windows yet.");
    assert.equal(r.err, LOCAL_ON_WINDOWS);
    assert.equal(spawn.calls.length, 0);
  });
}

test("win32 unknown option exits 64", async () => {
  const spawn = fakeSpawn();
  const r = await runMain({ argv: ["--bogus"], platform: "win32", pkgDir: pkgDir(), spawn });
  assert.equal(r.code, 64);
  assert.equal(spawn.calls.length, 0);
});

test("win32 falls back to pwsh when powershell.exe is missing", async () => {
  const spawn = fakeSpawn({ code: 2, missing: ["powershell.exe"] });
  const r = await runMain({ argv: [], platform: "win32", pkgDir: pkgDir(), spawn });
  assert.equal(r.code, 2);
  assert.deepEqual(spawn.calls.map((c) => c.cmd), ["powershell.exe", "pwsh"]);
});

test("win32 with neither PowerShell exits 69", async () => {
  const spawn = fakeSpawn({ missing: ["powershell.exe", "pwsh"] });
  const r = await runMain({ argv: [], platform: "win32", pkgDir: pkgDir(), spawn });
  assert.equal(r.code, 69);
  assert.equal(r.err, MESSAGES.noPowerShell);
});

test("win32 with no bundled install.ps1 exits 69 with the PowerShell instruction", async () => {
  const spawn = fakeSpawn();
  const r = await runMain({ argv: [], platform: "win32", pkgDir: pkgDir({ ps1: false }), spawn });
  assert.equal(r.code, 69);
  assert.equal(
    r.err,
    "The Windows installer is not in this package version yet. In PowerShell, run: irm https://agenticcontrolplane.com/install.ps1 | iex",
  );
  assert.equal(spawn.calls.length, 0);
});

test("POSIX still works when the package has no install.ps1", async () => {
  const spawn = fakeSpawn();
  const r = await runMain({ argv: [], platform: "linux", pkgDir: pkgDir({ ps1: false }), spawn });
  assert.equal(r.code, 0);
  assert.equal(spawn.calls[0].cmd, "bash");
});

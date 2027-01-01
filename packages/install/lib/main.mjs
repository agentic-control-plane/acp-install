// Runs the Agentic Control Plane installer bundled in this package.
// The script in scripts/ is checked against scripts/manifest.json before
// anything runs. Exit codes of our own: 64 usage, 69 missing prerequisite,
// 70 integrity. Otherwise the installer's exit code is passed through.

import { spawn as nodeSpawn } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync, readFileSync } from "node:fs";
import { constants as osConstants, homedir } from "node:os";
import { dirname, join, posix, win32 } from "node:path";
import { fileURLToPath } from "node:url";
import { mapWindowsArgs } from "./windows-args.mjs";

const PKG_DIR = join(dirname(fileURLToPath(import.meta.url)), "..");
const PKG = JSON.parse(readFileSync(join(PKG_DIR, "package.json"), "utf8"));

export const MESSAGES = {
  oldNode: (v) => `ACP needs Node 18 or newer. You have ${v}.`,
  notInstalled: "ACP is not installed on this machine yet. Run: npx -y @agenticcontrolplane/install@latest",
  integrity: "The bundled installer failed its integrity check. Nothing was run.",
  noBash: "ACP needs bash to install on this system.",
  noPowerShell: "ACP needs PowerShell to install on this system.",
  noDryRun: "There is no dry run. Nothing was run.",
  noWindowsInstaller:
    "The Windows installer is not in this package version yet. In PowerShell, run: irm https://agenticcontrolplane.com/install.ps1 | iex",
};

const HELP = `Usage: npx -y @agenticcontrolplane/install@latest [options]
       npx -y @agenticcontrolplane/install@latest connect

Runs the Agentic Control Plane installer bundled in this package, after
checking it against the sha256 recorded when the package was built.
On macOS and Linux, options are passed to the installer unchanged. On
Windows, the options listed here are translated for the PowerShell
installer (except --local) and others are refused.

  --all, --yes, -y   set up every agent found, without asking
  --only=a,b         set up only these agents, for example --only=claude-code,cursor
  --update           refresh hooks and launchers for agents already set up;
                     no sign-in, and the saved key is left as it is
  --agent            tell ACP a coding agent is running the install (only reported)
  --agent=<name>     the same, naming the agent
  --local            no account; everything stays on this machine (macOS and Linux only)

Commands of this package:
  connect            as the first word: run ~/.acp/bin/acp-connect (on Windows,
                     %USERPROFILE%\\.acp\\bin\\acp-connect.cjs), written by the installer
  --version          print the package and installer versions
  --help, -h         print this help

--version and --help work anywhere on the line, and then nothing else runs.
There is no dry run: --dry-run is refused and nothing runs.

Remove ACP: acp-uninstall
Source: https://github.com/agentic-control-plane/acp-install`;

// The first of the given values that is an absolute Windows path, else the default.
function absWin(values, fallback) {
  return values.find((v) => typeof v === "string" && v && win32.isAbsolute(v)) || fallback;
}

export function powershellCandidates(env) {
  const root = absWin([env.SystemRoot, env.windir], "C:\\Windows");
  const programFiles = absWin([env.ProgramFiles], "C:\\Program Files");
  return [
    win32.join(root, "System32", "WindowsPowerShell", "v1.0", "powershell.exe"),
    win32.join(programFiles, "PowerShell", "7", "pwsh.exe"),
  ];
}

function readManifest(pkgDir) {
  try {
    return JSON.parse(readFileSync(join(pkgDir, "scripts", "manifest.json"), "utf8"));
  } catch {
    return null;
  }
}

function verified(pkgDir, manifest, name) {
  const want = manifest?.files?.[name]?.sha256;
  if (typeof want !== "string" || !want) return false;
  let buf;
  try {
    buf = readFileSync(join(pkgDir, "scripts", name));
  } catch {
    return false;
  }
  return createHash("sha256").update(buf).digest("hex") === want;
}

// Spawns and resolves with the exit code; rejects with the spawn error
// (ENOENT when the program is missing) so the caller can fall back.
function run(spawn, cmd, args, env) {
  return new Promise((resolve, reject) => {
    let child;
    try {
      child = spawn(cmd, args, { stdio: "inherit", env });
    } catch (err) {
      reject(err);
      return;
    }
    let settled = false;
    child.on("error", (err) => {
      if (settled) return;
      settled = true;
      reject(err);
    });
    child.on("exit", (code, signal) => {
      if (settled) return;
      settled = true;
      if (signal) resolve(128 + (osConstants.signals[signal] || 0));
      else resolve(code ?? 1);
    });
  });
}

export async function main({
  argv = process.argv.slice(2),
  env = process.env,
  platform = process.platform,
  pkgDir = PKG_DIR,
  spawn = nodeSpawn,
  nodeVersion = process.versions.node,
  exists = existsSync,
  stdout = (s) => process.stdout.write(s + "\n"),
  stderr = (s) => process.stderr.write(s + "\n"),
} = {}) {
  if (Number(String(nodeVersion).split(".")[0]) < 18) {
    stderr(MESSAGES.oldNode(`v${String(nodeVersion).replace(/^v/, "")}`));
    return 69;
  }

  const isWin = platform === "win32";
  const manifest = readManifest(pkgDir);
  const childEnv = { ...env, ACP_INSTALL_VIA: "npx" };
  const first = argv[0];

  // These are the wrapper's own wherever they appear. The installer ignores
  // flags it does not know, so passing one on would run a real install.
  if (argv.includes("--help") || argv.includes("-h")) {
    stdout(HELP);
    return 0;
  }
  if (argv.includes("--version")) {
    const rev = (isWin ? manifest?.rev_ps1 : manifest?.rev_sh) || "unknown";
    stdout(`${PKG.name} ${PKG.version} (installer ${rev})`);
    return 0;
  }
  // Any spelling of a dry run: the installer would ignore it and install for real.
  if (argv.some((a) => /^--(dry-?run|check|plan)($|=)/i.test(a))) {
    stderr(MESSAGES.noDryRun);
    return 64;
  }

  if (first === "connect") {
    const home = env.ACP_HOME || homedir();
    // A relative or empty home would resolve against the current directory
    // and run whatever a project put at .acp/bin there.
    if (!(isWin ? win32.isAbsolute(home) : posix.isAbsolute(home))) {
      stderr(MESSAGES.notInstalled);
      return 1;
    }
    let script = isWin
      ? win32.join(home, ".acp", "bin", "acp-connect.cjs")
      : posix.join(home, ".acp", "bin", "acp-connect");
    if (isWin && !exists(script)) {
      // Older name, used only when the .cjs file is absent.
      const legacy = win32.join(home, ".acp", "bin", "acp-connect.js");
      if (exists(legacy)) script = legacy;
    }
    if (!exists(script)) {
      stderr(MESSAGES.notInstalled);
      return 1;
    }
    return run(spawn, process.execPath, [script, ...argv.slice(1)], childEnv);
  }

  if (isWin) {
    const mapped = mapWindowsArgs(argv);
    if (mapped.code) {
      stderr(mapped.message);
      return mapped.code;
    }
    if (!manifest?.files?.["install.ps1"] && !exists(join(pkgDir, "scripts", "install.ps1"))) {
      stderr(MESSAGES.noWindowsInstaller);
      return 69;
    }
    if (!verified(pkgDir, manifest, "install.ps1")) {
      stderr(MESSAGES.integrity);
      return 70;
    }
    const ps1 = win32.join(pkgDir, "scripts", "install.ps1");
    const psArgs = ["-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ps1, ...mapped.args];
    // Absolute paths only: on Windows a bare name is looked up in the current
    // directory before PATH.
    for (const exe of powershellCandidates(env)) {
      if (!exists(exe)) continue;
      try {
        return await run(spawn, exe, psArgs, childEnv);
      } catch (err) {
        if (err?.code !== "ENOENT") throw err;
      }
    }
    stderr(MESSAGES.noPowerShell);
    return 69;
  }

  if (!verified(pkgDir, manifest, "install.sh")) {
    stderr(MESSAGES.integrity);
    return 70;
  }
  try {
    return await run(spawn, "bash", [join(pkgDir, "scripts", "install.sh"), ...argv], childEnv);
  } catch (err) {
    if (err?.code === "ENOENT") {
      stderr(MESSAGES.noBash);
      return 69;
    }
    throw err;
  }
}

// The command's entry: bin/acp-install.mjs calls this and nothing else.
export function runCli() {
  // The terminal sends Ctrl-C to the installer too; let it decide how to stop
  // and report its own exit code. Forward termination requests to it.
  let child = null;
  const trackingSpawn = (...a) => (child = nodeSpawn(...a));
  process.on("SIGINT", () => {});
  for (const sig of ["SIGTERM", "SIGHUP"]) {
    process.on(sig, () => {
      if (child && child.exitCode === null) child.kill(sig);
      else process.exit(128 + osConstants.signals[sig]);
    });
  }
  main({ spawn: trackingSpawn }).then(
    (code) => process.exit(code),
    (err) => {
      process.stderr.write(`acp-install: ${err?.message || err}\n`);
      process.exit(1);
    },
  );
}

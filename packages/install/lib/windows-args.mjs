// Maps the POSIX installer flags onto install.ps1 parameters.
// Returns { args } or { code, message } for a flag Windows cannot take.

export const LOCAL_ON_WINDOWS = "Local mode is not available on Windows yet.";

// A value must not be empty and must not start with "-", so it can never be
// read by PowerShell as another parameter.
const VALUE = /^[A-Za-z0-9][A-Za-z0-9_,.-]*$/;

export function mapWindowsArgs(argv) {
  const out = [];
  const seen = new Set();
  const add = (...items) => {
    const key = items[0];
    if (seen.has(key)) return;
    seen.add(key);
    out.push(...items);
  };
  const usage = (message) => ({ code: 64, message });
  for (const a of argv) {
    if (a === "--all" || a === "--yes" || a === "-y") add("-All");
    else if (a.startsWith("--only=")) {
      const v = a.slice("--only=".length);
      if (!VALUE.test(v)) return usage("Invalid value for --only.");
      if (seen.has("-Only")) return usage("Give --only= once.");
      add("-Only", v);
    } else if (a === "--update") add("-Update");
    else if (a === "--agent") add("-Agent");
    else if (a.startsWith("--agent=")) {
      const v = a.slice("--agent=".length);
      if (!VALUE.test(v)) return usage("Invalid value for --agent.");
      if (seen.has("-AgentName")) return usage("Give --agent= once.");
      add("-Agent");
      add("-AgentName", v);
    } else if (a === "--local" || a === "--no-login") return usage(LOCAL_ON_WINDOWS);
    else return usage(`Unknown option on Windows: ${a}. Run: npx -y @agenticcontrolplane/install@latest --help`);
  }
  return { args: out };
}

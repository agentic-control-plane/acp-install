// Maps the POSIX installer flags onto install.ps1 parameters.
// Returns { args } or { code, message } for a flag Windows cannot take.

export const LOCAL_ON_WINDOWS = "Local mode is not available on Windows yet.";

export function mapWindowsArgs(argv) {
  const out = [];
  const seen = new Set();
  const add = (...items) => {
    const key = items[0];
    if (seen.has(key)) return;
    seen.add(key);
    out.push(...items);
  };
  for (const a of argv) {
    if (a === "--all" || a === "--yes" || a === "-y") add("-All");
    else if (a.startsWith("--only=")) add("-Only", a.slice("--only=".length));
    else if (a === "--update") add("-Update");
    else if (a === "--agent") add("-Agent");
    else if (a.startsWith("--agent=")) {
      add("-Agent");
      add("-AgentName", a.slice("--agent=".length));
    } else if (a === "--wait") add("-Wait");
    else if (a === "--local" || a === "--no-login") return { code: 64, message: LOCAL_ON_WINDOWS };
    else return { code: 64, message: `Unknown option on Windows: ${a}. Run: npx -y @agenticcontrolplane/install --help` };
  }
  return { args: out };
}

# @agenticcontrolplane/install

Installs Agentic Control Plane (ACP), which puts the same allow, ask and deny rules in front of every coding agent on your machine: Claude Code, Cursor, Codex and the others listed in the [coverage matrix](https://agenticcontrolplane.com/coverage).

```bash
npx -y @agenticcontrolplane/install@latest
```

To refresh an existing installation without repeating sign-in, run `npx -y @agenticcontrolplane/install@latest --update`. Restart the affected agents to load the new hook. `@latest` selects the published npm release, not an unreleased GitHub commit.

## What it runs

The package contains the ACP installer, `install.sh` (and `install.ps1` on Windows, once it is in a release), copied byte for byte from [agentic-control-plane/acp-install](https://github.com/agentic-control-plane/acp-install) when the package is built. Before running anything, it checks the script's sha256 against `scripts/manifest.json` in the package. If they differ, it stops and runs nothing.

It has no dependencies and no install scripts. On macOS and Linux, options are passed to the installer unchanged. On Windows, the options below are translated for the PowerShell installer, except `--local`, and others are refused.

| Option | What it does |
|---|---|
| `--all`, `--yes`, `-y` | Set up every agent found, without asking. |
| `--only=a,b` | Set up only these agents, for example `--only=claude-code,cursor`. |
| `--update` | Refresh hooks and launchers for agents already set up. No sign-in, and the saved key is left as it is. |
| `--agent`, `--agent=<name>` | Tell ACP that a coding agent is running the install, optionally naming it. It is only reported. |
| `--local` | No account; everything stays on this machine. macOS and Linux only. |

`--version` and `--help` (or `-h`) are the package's own wherever they appear on the line, and nothing else runs. There is no dry run: `--dry-run` is refused and nothing runs. What the installer writes is described in the [repository README](https://github.com/agentic-control-plane/acp-install#what-the-installer-does) and, file by file, at [agenticcontrolplane.com/install-explained](https://agenticcontrolplane.com/install-explained).

```bash
npx -y @agenticcontrolplane/install@latest --version   # package and installer versions
npx -y @agenticcontrolplane/install@latest connect     # runs ~/.acp/bin/acp-connect (Windows: %USERPROFILE%\.acp\bin\acp-connect.cjs)
```

Needs Node 18 or newer, and bash on macOS and Linux.

## Exit codes

The installer's exit code is passed through unchanged (128 plus the signal number if it is stopped by a signal). The package's own codes are 64 for an option it cannot use, 69 for a missing prerequisite and 70 when the integrity check fails.

## Remove ACP

```bash
acp-uninstall --dry-run   # preview what would be removed
acp-uninstall
```

If `~/.acp/bin` is not on your PATH: `curl -sf https://agenticcontrolplane.com/uninstall.sh | bash`

## Source

[github.com/agentic-control-plane/acp-install](https://github.com/agentic-control-plane/acp-install), in `packages/install`. MIT licence.

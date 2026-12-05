# @agenticcontrolplane/install

Installs Agentic Control Plane (ACP), which puts the same allow, ask and deny rules in front of every coding agent on your machine: Claude Code, Cursor, Codex and the others listed in the [coverage matrix](https://agenticcontrolplane.com/coverage).

```bash
npx -y @agenticcontrolplane/install
```

## What it runs

The package contains the ACP installer, `install.sh` (and `install.ps1` on Windows, once it is in a release), copied byte for byte from [agentic-control-plane/acp-install](https://github.com/agentic-control-plane/acp-install) when the package is built. Before running anything, it checks the script's sha256 against `scripts/manifest.json` in the package. If they differ, it stops and runs nothing.

It has no dependencies and no install scripts. On macOS and Linux, options are passed to the installer unchanged, for example `--all`, `--only=claude-code,cursor` or `--local`. On Windows, `--all`, `--yes`, `-y`, `--only=` and `--update` are translated for the PowerShell installer, and other options, including `--local`, are refused. What the installer writes is described in the [repository README](https://github.com/agentic-control-plane/acp-install#what-the-installer-does) and, file by file, at [agenticcontrolplane.com/install-explained](https://agenticcontrolplane.com/install-explained).

```bash
npx -y @agenticcontrolplane/install --version   # package and installer versions
npx -y @agenticcontrolplane/install connect     # runs ~/.acp/bin/acp-connect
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

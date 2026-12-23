---
_layout: landing
title: bash-scripts
description: Portable Bash ports of Shmuelie PowerShell modules for Git, GitHub Copilot CLI, Dev Tunnels, Node.js, .NET SDK, and Linux/WSL developer tooling.
---

# bash-scripts

A portable Bash port of the [Shmuelie PowerShell modules](https://github.com/shmuelie/powershell-modules) for Linux and WSL — providing consistent kebab-case commands, `--dry-run` previews, `--json` output, and Bash/zsh completion across Git, GitHub Copilot CLI, Dev Tunnels, Node.js, .NET SDK, package updates, and declarative setup.

## Highlights

- **Consistent CLI conventions** — every command lives in `bin/`, supports `--dry-run`/`--whatif` previews for state changes, emits structured `--json` output where applicable, and prints target directories for scriptable `cd`.
- **Bash and zsh completion** — static, zero-mutation completion contracts for every public command, subcommand, flag, enum value, quoted path, and locally scoped Git/Copilot identifier.
- **Git & worktree workflows** — standard `<root>/<org>/<repo>/<branch>` layouts, worktree creation/navigation/cleanup, bulk updates, branch/tag/stash helpers, and multi-account sync.
- **GitHub Copilot CLI tooling** — session-aware launcher with OSC `9;4` terminal progress support, filtered discovery, lossless session merges/repairs, MCP/plugin/marketplace/config/skill management.
- **Developer environment tooling** — `dev-tunnel` wrapper, `dev-setup` declarative machine provisioning, user-local `dotnet-sdk-install`, `nvm.sh` Node helpers, and provider-neutral `package-update`.

## Quick start

Install directly into `~/.local/bin` with Bash/zsh completions:

```bash
curl -fsSL https://raw.githubusercontent.com/shmuelie/bash-scripts/main/install.sh | bash
```

Or clone and install locally:

```bash
git clone https://github.com/shmuelie/bash-scripts.git
cd bash-scripts
./install.sh
```

See the [Getting Started guide](guides/getting-started.md) for installer options (`--method path`, `--install-deps`, `--uninstall`), requirements, and conventions.

## Documentation

| Section | Description |
| --- | --- |
| [Guides](guides/index.md) | Installation, conventions, shell completion, and declarative machine setup |
| [Commands](commands/index.md) | Reference documentation for Git, Copilot CLI, Dev Tunnels, Node.js, .NET SDK, package updates, and utilities |
| [Changelog](../CHANGELOG.md) | Release history and notable changes |

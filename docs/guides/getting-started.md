---
title: Getting Started
description: Install bash-scripts, configure shell integration, learn core CLI conventions, and run the validation suite.
---

# Getting Started

`bash-scripts` ships kebab-case Bash executables in `bin/`, sourceable libraries in `lib/`, and Bash/zsh completions in `completions/`.

## Install

Quick install (clones to `~/.local/share/bash-scripts`, symlinks commands into `~/.local/bin`, and wires up completions):

```bash
curl -fsSL https://raw.githubusercontent.com/shmuelie/bash-scripts/main/install.sh | bash
```

Pass installer flags to the quick install with `bash -s --`:

```bash
curl -fsSL https://raw.githubusercontent.com/shmuelie/bash-scripts/main/install.sh \
  | bash -s -- --install-deps --deps all
```

Or install from a local clone:

```bash
git clone https://github.com/shmuelie/bash-scripts.git
cd bash-scripts
./install.sh                 # symlink bin/* into ~/.local/bin (default)
./install.sh --method path   # add <repo>/bin to your shell rc instead
./install.sh --update        # fast-forward the clone, then refresh the install
./install.sh --install-deps  # opt-in install of missing required dependencies
./install.sh --install-deps --deps all --dry-run
./install.sh --uninstall     # remove whatever the installer added
```

### Installer options

- `--prefix DIR` — symlink target directory (default `~/.local/bin`).
- `--rc FILE` — shell rc file to edit.
- `--no-completions` — skip or remove managed Bash/zsh completion activation.
- `--no-worktree-navigation` — skip or remove interactive `cd` wrappers for `git-worktree-new` / `git-worktree-add`.
- `--install-deps` / `--deps required|all` — explicitly opt in to installing missing dependencies via `apt`, `dnf`/`yum`, `pacman`, `zypper`, or Homebrew.
- `--update` — fast-forward the clone and re-link.
- `--dry-run` — preview changes without modifying the system.
- `--uninstall` — cleanly remove symlinks and the managed shell rc block.

### Manual install

Add `bin/` directly to your `PATH` (commands self-locate `lib/`, so you may also symlink individual executables onto `PATH`, but never copy a command out of the repository on its own):

```bash
export PATH="/path/to/bash-scripts/bin:$PATH"
```

## Conventions

- **Kebab-case executables** live in `bin/` (for example `git-worktree-new`, `start-copilot`).
- **`--dry-run` / `--whatif`** previews state-changing operations (equivalent to PowerShell `-WhatIf`).
- **`--json`** emits structured JSON output where supported; otherwise a human-readable summary or table is printed.
- **Directory-changing commands** print the target path to stdout so scripts can compose them with `cd`:

```bash
cd "$(git-worktree-switch main)"
git-worktree-new my-feature                 # interactive wrapper: create and enter
git-worktree-new --stay-in-directory other  # create without changing directory
```

## Requirements

- **Required:** `bash` 4+, `git`, and `jq`.
- **Optional:**
  - `fzf` for searchable pickers (Copilot session selection also includes a built-in paginated console picker).
  - `node` for Copilot session maintenance (`copilot-session-maintenance`).
  - `python3` and Microsoft `devtunnel` `1.0.2115` (or compatible `1.x`) for `dev-tunnel`.

## Development and validation

```bash
./build/test.sh     # syntax check + shellcheck + public-content scan + bats
./build/lint.sh     # shellcheck only
./build/scan.sh     # public-content policy scan + local Markdown link check
```

Local validation requires `shellcheck`, `jq`, and `bats-core` (plus `zsh`, `cc`, `python3`, `tmux`, and `pwsh` for optional regression suites).

To build and preview this documentation site locally:

```bash
dotnet tool restore
dotnet docfx docs/docfx.json --warningsAsErrors
dotnet docfx docs/docfx.json --serve
```

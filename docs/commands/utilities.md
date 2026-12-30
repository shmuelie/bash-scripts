---
title: Utilities Commands
description: Bash port of Shmuelie.Utilities for .NET tools, Python pip/uv, VS Code extensions, terminal reset/config, systemd services, perf, and app inventory.
---

# Utilities commands

See [shell completion](../guides/completions.md) for Bash/zsh command flags, enumerated
values, quoted paths, and package/SDK completion without native mutations.

A bash port of the `Shmuelie.Utilities` PowerShell module. Cross-platform
helpers are ported directly; Windows-only commands are re-implemented with Linux
equivalents. Executables live in `bin/`; a few shell-only helpers are sourceable
from `lib/utils/shell-integration.sh`.

## Commands

| Area | Command |
|---|---|
| Core | `is-elevated`, `is-ssh-session`, `in-location`, `repair-global-json`, `reset-terminal`, `format-duration`, `compare-package-version` |
| Shell integration (sourced) | `shm_global_constant`, `shm_path_constant`, `shm_prepend_path`, `shm_session_title`, `shm_source_safe` |
| .NET tools | `dotnet-tool list/install/update/uninstall` |
| .NET SDK | [`dotnet-sdk-install`](dotnet-sdk.md), sourceable `shm_install_dotnet_sdk` |
| Aggregate updates | [`package-update`](packages.md) |
| Python | `pip-package list/update`, `uv-package list/update`, `uv-tool list/install/update` |
| VS Code | `start-vscode`, `vscode-chat`, `vscode-ext list/install/uninstall/update` |
| Services | `service-process` (systemd) |
| Diagnostics | `perf-record start/stop` (perf) |
| Inventory | `installed-apps` (dpkg/rpm/flatpak/snap) |
| Terminal | `terminal-config` |

## Cross-platform ports

- `is-elevated` — exits 0 as root (the non-Windows branch of `Test-IsElevated`).
- `is-ssh-session` — prints `true` and exits 0 when any of `SSH_CONNECTION`,
  `SSH_CLIENT`, or `SSH_TTY` is set to a non-whitespace value, and `false`
  (exit 1) otherwise while ignoring `SSH_AUTH_SOCK` (`Test-SshSession`).
- `in-location` — runs a command in a directory and always returns, even on
  interrupt (`Invoke-InLocation`).
- `repair-global-json` — sets `sdk.rollForward` to `disable` in `./global.json`.
- `reset-terminal` — emits the DEC private-mode, kitty-keyboard, and OSC `9;4`
  progress reset sequence (`Reset-TerminalModes`); no-ops when stdout is
  redirected.
- `dotnet-tool`, `pip-package`, `uv-package`, `vscode-ext` — tool management
  wrappers with `--json` output and `--dry-run` previews.
- `format-duration` — compact elapsed-time formatting from seconds or
  milliseconds (`H:MM:SS.mmm`, `M:SS.mmm`, or `<seconds> seconds`).
- `compare-package-version` — compares dot-separated non-negative ASCII integer
  version strings of arbitrary segment length (1, 2, 3, 4, 5+ segments) with
  zero right-padding, printing `-1`, `0`, or `1` and failing closed on empty or
  non-numeric segments (`Compare-PackageVersion`).
- `pip-package` and `uv-package` extract a complete JSON payload even when the
  underlying tool prints warning lines around it, and fail clearly if none is
  present.
- Package discovery and updates retain native failures; failed discovery is not
  an empty inventory. Python and .NET updates accept registry identifiers only.
- `uv-tool update NAME` uses `uv tool upgrade`, preserving recorded tool
  constraints instead of reinstalling the tool.
- `vscode-ext update [--profile NAME] [--dry-run]` updates one profile in bulk.
  Omitting the profile selects the default. Profile names are validated before
  native calls, and preview never invokes `code --update-extensions`.

## Shell integration

`New-GlobalConstant`, `New-PathVariable`, `Get-SessionTitle`, and
`Import-ModuleSafe` create shell state, so they are provided as sourceable bash
functions rather than executables:

```bash
source /path/to/lib/utils/shell-integration.sh
shm_global_constant REPO_ROOT "$HOME/src"
shm_prepend_path "$HOME/.local/bin"
```

## Windows-only commands, re-implemented for Linux

| PowerShell | Linux port | Notes |
|---|---|---|
| `Get-ServiceProcess` | `service-process` | Resolves a systemd service to its `MainPID`. |
| `Get-InstalledApplications` | `installed-apps` | Aggregates dpkg, rpm, flatpak, snap. |
| `Start/Stop-WindowsPerformanceRecorder` | `perf-record start/stop` | Wraps `perf record` with a stateful start/stop model. |
| `Get-WindowsTerminalSettings/Profile` | `terminal-config` | Best-effort: Windows Terminal has no Linux equivalent, so this reports the active emulator and its config path. |

## Examples

```bash
is-elevated && echo admin
is-ssh-session && echo remote
dotnet-tool list --json | jq -r '.[].packageId'
service-process cron --pid-only | xargs -r kill
installed-apps --source snap
reset-terminal
format-duration --milliseconds 61005
compare-package-version 2.56.1.0.10 2.56.1.0.2
```

## Requirements

- Per-command tools on `PATH`: `dotnet`, `pip`, `uv`, `code`, `systemctl`,
  `perf`, and one of `dpkg`/`rpm`/`flatpak`/`snap`.
- `jq` for `--json` output.

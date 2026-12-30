# Changelog

All notable changes to this project are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Added resource-grouped GitHub CLI (`gh`) workflow wrappers
  (`github-account`, `github-repo`, `github-issue`, `github-label`,
  `github-milestone`, `github-pr`, `github-release`, `github-workflow`,
  `github-run`, backed by `lib/github/*.sh`), ported from `Shmuelie.GitHub`
  (upstream `shmuelie/powershell-modules#554`), with strict argument validation,
  stderr token redaction, process-scoped ephemeral `GH_TOKEN` multi-account
  selection, high-impact confirmation gates, Bash/zsh completions, and opt-in
  `install.sh --install-deps --deps all` `gh` package mappings.
- Added `compare-package-version` (`lib/utils/package-version.sh`), ported from
  `Shmuelie.Utilities` `Compare-PackageVersion`, to compare arbitrary-length
  dot-separated non-negative ASCII integer package versions with zero
  right-padding and fail-closed validation.
- Added `.github/workflows/cleanup-pr-caches.yml` to automatically delete
  GitHub Actions caches scoped to closed pull request refs.
- Added `tmux-resurrect-copilot-save` and `tmux-restore-copilot`
  (`lib/copilot/tmux-resurrect.sh`) to capture live Copilot CLI session UUIDs
  and flags per tmux pane during `tmux-resurrect` saves, stagger pane restores,
  clean stale dead-PID session locks, guard against live locks, and fall back
  cleanly to an interactive shell if a session is missing.

### Fixed

- `tmux-resurrect-copilot-save` and `tmux-restore-copilot` now recognize both
  `inuse.<pid>.lock` and `inuse.<pid>.hold` session marker files so `.hold`-only
  live sessions are captured, protected by the live-lock guard, and cleaned when
  stale.

## [0.7.0] - 2026-12-26

### Added

- Added the `copilot` provider to `package-update` (`lib/packages/copilot.sh`),
  supporting explicit `channel` selection (`stable` default, or `prerelease`),
  Copilot CLI version observation, and bulk plugin updates via
  `copilot-plugin update --all` when plugins are installed.
- Added separate `rustup` and `cargo` providers to `package-update`
  (`lib/packages/rust.sh`), supporting per-toolchain `rustup update` with
  `rustc --version` observation and per-crate Cargo updates via
  `cargo-install-update` (falling back to plain crates.io `cargo install -q`
  while skipping git/local-path installs).
- Added the opt-in `apt` provider to `package-update` (`lib/packages/apt.sh`),
  omitted from bare user-space runs unless explicitly selected with
  `--provider apt`, with unprivileged read-only `--dry-run` simulation and
  root/`sudo` upgrade orchestration (`fullUpgrade`, `autoremove`,
  `nonInteractive`).

## [0.6.0] - 2026-12-23

### Added

- Added `is-ssh-session` (ported from `Shmuelie.Utilities` `Test-SshSession`)
  to detect inbound SSH sessions via non-whitespace `SSH_CONNECTION`,
  `SSH_CLIENT`, or `SSH_TTY` while ignoring `SSH_AUTH_SOCK`, with Bash/zsh
  completions and documentation.
- Added a DocFX documentation site (`docs/docfx.json`, `modern` template with
  custom `docs/template/` overlay, `assets/` icon/social-preview set, pinned
  `.config/dotnet-tools.json`, and least-privilege `.github/workflows/pages.yml`
  CI/CD) published to GitHub Pages, organizing documentation into
  `docs/guides/` and `docs/commands/` and surfacing `CHANGELOG.md`.

### Fixed

- `dotnet-tool install` no longer pipes `parse_tool_list` directly into
  `grep -q`, fixing a `pipefail` SIGPIPE race (`SC2337` on ShellCheck 0.12+).
- Hardened `.github/workflows/ci.yml` with explicit `permissions: contents: read`,
  SHA-pinned `actions/checkout`, and `persist-credentials: false`.
- Isolated `PATH` in `test/devtunnel.bats` missing-CLI tests and made
  `test/node-utils.bats` `is-elevated` assertions aware of root execution.
- Git bare-repository commands (`git-worktree-list`, `git-branch-list`,
  `git-branch-remove`, `git-tag-list`, `git-config-set`) now pass `--git-dir`
  for explicit bare repositories so they work with `safe.bareRepository=explicit`.
- `git_restore_owned_stash` (used by `git-worktree-update`) now applies stashes
  with `--index`, preserving staged vs. unstaged state and retaining the stash
  if index restoration fails.
- `git_worktrees` now parses `git worktree list --porcelain -z` and decodes
  Git C-quoted paths and reasons so worktrees with special characters resolve
  reliably.
- `perf-record` now stores state in a private mode-`0700` per-user directory,
  refuses symlinked state paths, verifies recorded PID start time and `perf`
  identity before signaling, surfaces immediate startup failures, and verifies
  output creation on `stop`.
- `copilot-marketplace remove`, `dotnet-tool uninstall`, and `vscode-ext uninstall`
  now parse `--dry-run`/`--whatif` in any argument position and reject unknown
  flags or extra operands instead of silently executing the removal.
- `install.sh` now checks for conflicting targets in `--prefix` before creating
  any symlinks, refuses directory targets (avoiding misplaced nested links),
  adds `--force` to replace existing non-directory files/unrelated symlinks
  safely via `ln -sfn`, and ensures a trailing newline before appending its RC
  marker block.
- `lib/copilot/session-maintenance.js` now writes `events.jsonl` and
  `rewind-snapshots/index.json` atomically via same-directory temp files +
  rename and preserves existing `.bak` backups using numbered `.bak.<n>` files
  on subsequent runs.
- `lib/copilot/workspace-yaml.sh` now restricts key lookups and mutations to
  top-level indentation so nested YAML keys are never matched or overwritten.
- `copilot-mcp add --transport stdio` now preserves empty `--arg ''` values
  instead of dropping them.

## [0.5.0] - 2026-12-23

### Added

- `start-copilot` and `copilot-launch-plan` now support OSC `9;4` terminal
  progress indicators for Windows Terminal over SSH/WSL and inside `tmux`:
  automatic `tmux` detection (via shell/tmux `WT_SESSION` or `progressbar` in
  `#{client_termfeatures}` for generic `xterm*` clients), explicit
  `--terminal-progress` / `--no-terminal-progress` flags and
  `SHM_COPILOT_TERMINAL_PROGRESS=auto|on|off` override, Bash/zsh completion,
  and `env` visibility in `--json`, `--passthru`, and `--dry-run` plans.
- `reset-terminal` now appends `\033]9;4;0;0\007` to clear stuck OSC `9;4`
  progress indicators after a crashed TUI.

## [0.4.1] - 2026-12-23

### Fixed

- Copilot session selection now handles long session lists and short/narrow
  terminals cleanly: `fzf` mode runs fullscreen (`--no-height`) with all
  matching sessions in one scrollable list, a single-line header, and a
  responsive per-session `--preview` pane instead of stuffing all session
  metadata into `--header`; console fallback dynamically sizes each page to
  terminal height with wrap-aware line packing (up to 22 items per page) and
  pages/pauses interactive `?` detail output before redrawing.

## [0.4.0] - 2026-12-18

### Added

- Added `copilot-config` (`list`/`get`/`set`/`rm` across `global`, `repo`, and
  `local` scopes with automatic `--` insertion for dash-prefixed values),
  `copilot-skill` (`list`/`add`/`remove`/`enable`/`disable` with `--project`
  and `removable` metadata), `copilot-instruction list`, and `copilot-lsp list`
  with strict JSON validation, `--dry-run`, and Bash/zsh completion.
- `start-copilot` and `copilot-launch-plan` now expose `--sandbox`,
  `--sync-session <on|off>`, `--trust-folder`, `--decision <boolean|choice>`,
  repeatable `--choice`, `--blind`, `--disable-client-telemetry`, and
  repeatable `--extension-preload` with native precondition checks, and relax
  `--auto-tier` to forward arbitrary catalog routing profile IDs.
- `copilot-mcp` now supports `enable <name>`, `disable <name>` (with symlink
  protection and `--dry-run`), `get <name>` / `list <name> --detailed` with
  `--show-secrets`, and `--show-secrets` / `--pass-thru` on `add`.
- `copilot-session` now supports `list --remote [--repository <owner/repo>] [--limit <1..100>]`,
  `list --skip-event-count` (also used internally for non-picker `select --first 1` /
  `--dry-run`, `rename`, and `remove` lookups), and
  `import <transcript.jsonl> [--name] [--working-directory] [--validate-only] [--dry-run]`.
- `copilot-plugin` now supports `enable <name>`, `disable <name>`,
  `update --all`, and verified `install --from-github <resource@revision>` with
  strict `--descriptor-digest` / `--bundle-digest` (`sha256:<64 hex>`) and
  optional `--schema-version` validation.
- `copilot-marketplace` now prefers native `--json` output (with schema
  validation and legacy text fallback only when `--json` is unsupported) for
  `list` and `browse`, and adds `update [name]` to refresh one or all
  registered marketplace catalogs.
- `git-repo-switch` navigates to existing local Git working trees under
  `<root>/<org>/<repo>` (`--root` overrides `SOURCE_REPOS`), supporting
  `org/name` or `--org`, exact `--branch`/`--worktree` selection, default
  worktree preference (`origin/HEAD` then primary worktree), `--confirm`,
  `--dry-run`, and repository-scoped Bash/zsh completion for organizations,
  repositories, branches, and worktrees.

### Changed

- Optimized Copilot session listing, automatic resume, completion, and
  maintenance via a single-pass `session-store-scanner.js` (parsing each
  `workspace.yaml` once, evaluating recorded metadata and age filters before
  identity recovery, sharing an invocation-scoped Git origin cache per
  normalized directory path, and retaining parsed event objects in
  `session-maintenance.js` without duplicate `JSON.parse` passes).

### Fixed

- Copilot Azure DevOps session discovery now recognizes username-prefixed
  modern (`dev.azure.com`) and legacy (`*.visualstudio.com`) HTTPS origins
  (deriving the organization only from the host/path) and project-omitted HTTPS
  forms including `DefaultCollection` (deriving the omitted project from the
  decoded repository name without `.git`), while rejecting password-bearing,
  malformed, and ambiguous authorities and preserving GitHub-only `--remote`.
- Copilot session discovery now performs read-only, complete streaming identity
  recovery for missing fields and legacy Azure DevOps shapes (`Project/Repo`,
  `DefaultCollection/Project/Repo`) from `events.jsonl` lifecycle records
  (without whole-journal byte/line cutoffs, using fixed-size buffers over UTF-8
  and UTF-16 journals) or a single compatible surviving recorded Git origin.
  Recorded metadata is preserved, incomplete trailing writes report only via
  verbose diagnostics, malformed evidence emits diagnostics without failing
  healthy sessions, and recovered identities enter canonical launch preference
  consistently across listing, resume, selectors, completion, and `-C`.

## [0.3.1] - 2026-11-27

### Fixed

- Copilot session selection works with older fzf versions that lack the
  `start` event, while still focusing Help instead of a session by default.

## [0.3.0] - 2026-10-18

### Added

- `dev-tunnel` wraps Microsoft devtunnel 1.0.2115/compatible 1.x for account,
  tunnel, port, access, token, default-selection, cluster/limit, and foreground
  hosting/connection/diagnostic workflows, with offline previews, explicit
  destructive approval, protected token output, and owned-process cancellation.
- Bash/zsh completion and deterministic fake-CLI coverage for dev tunnels.
- Copilot remote control now requires an explicit request and one recognized
  GitHub origin in the effective launch worktree; ineligible requests warn and
  remain local, and explicit disabling always takes precedence.

## [0.2.0] - 2026-10-11

### Fixed

- Workspace metadata reading and rewriting preserve block-scalar boundaries
  and original line endings; malformed session timestamps are reported and
  isolated from healthy inventory results.
- Copilot launch planning resolves the requested directory before executable
  discovery, session selection, and MCP policy, forwarding it exactly once.
- Copilot plugin and marketplace discovery distinguish native failures from
  empty inventories, and setup checks match exact managed plugin sources.
- Git status summaries and worktree listings retain the original branch during
  a paused rebase, while preserving the actual detached HEAD state and keeping
  unrelated detached worktrees and merge targets unchanged.

### Added

- **Breaking interactive default:** installed Bash/zsh `git-worktree-new` and
  `git-worktree-add` wrappers enter successfully created worktrees. Use
  `--stay-in-directory` per invocation or installer `--no-worktree-navigation`
  to opt out. Executables and noninteractive scripts retain print-path behavior.
- Added explicit `--confirm` creation approval; preview, failure, and declined
  confirmation never navigate.
- Bash and zsh completion for every public command, with operation-specific
  flags and values, quoted paths, safe canonical Git/session discovery, and
  fresh-shell installer activation including zsh autoload.
- Origin-and-branch session discovery survives GitHub and Azure DevOps worktree
  moves, with conservative directory fallback for incomplete metadata.
- Descriptive 22-session picker pages with next/previous navigation, explicit
  new/cancel actions, Unicode-aware labels, and full candidate reachability.
- Strict native JSON plugin inventory with a safe legacy fallback, MCP tool
  filters, bounded timeouts, and enabled/tool-state reporting.
- Validated, nonauthenticating plans for scoped GitHub MCP authentication.
- Typed Copilot fleet, Auto routing, dynamic-retrieval, and mouse controls,
  retaining compatibility flags.

## [0.1.0] - 2026-09-18

### Changed

- **Breaking:** `git-worktree-remove` deletes the backing local branch after
  successful removal, including unmerged branches. Use `--keep-branch` or
  `--delete-branch=false` to retain it; `--confirm` approves each step separately.
- Changed-only bulk worktree output wraps complete details on narrow terminals;
  `--table` retains the overview and JSON output is unchanged.

### Fixed

- Copilot session merges preflight artifact collisions, preserve checkpoint
  bodies (including unindexed and nested files), and verify copied content
  before removing any source sessions.
- Session event repair rejects malformed completions before relocating them,
  preserving valid payloads, backups, and one-pass idempotence.
- MCP mutations protect managed configuration symlinks, including dangling
  links; removal previews work before or after the server name.
- The Copilot launcher exposes native foreground identity to tmux while
  retaining exit statuses, terminal recovery, interrupts, and repeated
  suspend/foreground-resume behavior.
- Canonical package helpers preserve native failures and reject invalid update
  identifiers; VS Code updates honor profile selection and dry-run flags.
- Worktree updates now restore only a newly created, owned stash and retain
  entries on conflicts, ownership changes, or cleanup failures.
- Repository-layout repair skips occupied destinations and never treats the
  destination as a container during a rename.
- Explicit worktree target paths resolve their owning repository, including
  branch cleanup after removal; Bash and zsh completion respect repository
  selectors and exclude branches already checked out.
- Git status summaries and prompt segments count tracked type changes as
  modifications in the index and working tree.
- Secured Git worktree maintenance by removing the predictable `/tmp` result
  file, using a unique repository-layout staging directory, and reporting
  missing worktrees instead of dropping them from results.
- `git-worktree-update` now skips behind worktrees with an in-progress merge,
  rebase, cherry-pick, revert, or bisect, returning `InProgress` plus the
  operation string. Failed remote checks leave `NoUpstream` rows unchanged.
- `git-stale-branch` now errors outside a repository and on configured remote
  lookup failures, and excludes never-pushed branches by default; use
  `--include-never-pushed` to opt in.
- `git-status-summary` reports the correct unborn branch (including empty
  clones with an upstream), and `git-sync` parses fetch output under a stable C
  locale.
- Fixed the no-`fzf` picker fallback to read choices from the controlling
  terminal and report a clear error when no terminal is available.
- Hardened Copilot session maintenance against invalid `--keep` values and
  malformed/truncated JSONL, with validation before writes and backup-first
  repair/compression.
- Suppressed automatic resume selection for explicit `--session-id` and
  launcher dry-runs while preserving explicit `--resume-session`.
- Added safe focused YAML scalar parsing/writing for Copilot workspace metadata,
  including single-line/multiline quoted and block scalars used by list,
  rename, launch, and merge.
- Made npm, pip, and uv package listing tolerate warning text around JSON output
  and report a clear error when no valid payload exists.

### Added

- Added `package-update` with npm, pip, .NET global-tool, uv package/tool,
  profile-aware VS Code, and configured PowerShell-resource providers,
  structured outcomes, read-only previews, confirmation, and fail-fast control.
- Added authenticated, idempotent user-local .NET SDK installation with
  architecture checks, existing-host preservation, and opt-in sourceable
  process PATH integration.
- Added shared Copilot metadata and elapsed-age filters plus validated JSON
  selector callbacks without changing automatic-resume preferences.
- Preserved canonical PowerShell-resource prerelease versions and repository
  provenance through the optional resource-provider bridge.
- Added structured branch/tag listing, explicit branch switching and guarded
  deletion, stash save/restore, scoped Git configuration, and literal-path
  restoration with an explicit index opt-in.
- Added `--changed-only` to the single-repository worktree updater.
- Added consistent Git repository path targeting, complete worktree state and
  path addressing, custom worktree destinations, worktree prune/repair/lock/
  unlock/move helpers, bulk worktree updates, and multi-account GitHub fetch.
- Added global Copilot session selection, assisted approval, allow-all-tools,
  usage-output, native MCP enable flags, and canonical session path guards.
- Added `git-status-segment` and `format-duration` prompt-formatting helpers.
- Added opt-in dependency installation to `install.sh` with package-manager
  detection, dependency tiers, dry-run, and post-install checks.
- Added `dev-setup` declarative check/apply support for symlinks, Copilot
  plugins/marketplaces, and uv tools, plus `uv-tool`.
- Foundation: repository scaffolding, `lib/common.sh` shared helpers
  (logging, dry-run/ShouldProcess, JSON, dependency checks, fzf/`select`
  picker), `build/` lint + public-content scan + test runner, and CI.
- Git module (`bin/git-*`), a bash port of `Shmuelie.Git`:
  - `git-repo-new` — clone into the `<root>/<org>/<repo>/<branch>` layout,
    parsing GitHub and Azure DevOps URLs.
  - `git-repo-repair` — conform existing clones and worktrees to that layout.
  - `git-sync` — fetch all remotes with pruning and report ref changes,
    restoring tracking config on pruned branches for `[gone]` detection.
  - `git-worktree-list`, `git-worktree-current`, `git-worktree-root`,
    `git-worktree-path`, `git-worktree-new`, `git-worktree-add`,
    `git-worktree-remove`, `git-worktree-switch` — worktree lifecycle.
  - `git-worktree-update` — fast-forward every worktree from upstream.
  - `git-stale-branch` — find local branches whose upstream is gone, with
    optional Azure DevOps PR status.
  - `git-status-summary` — parse `git status` into a structured summary.
  - bash and zsh completion suggesting worktree branch names (substring match),
    replacing the compiled PSReadLine predictor.
- Copilot module (`bin/copilot-*`, `bin/start-copilot`), a bash port of
  `Shmuelie.Copilot`:
  - `start-copilot` and `copilot-launch-plan` — the shared launcher core with
    automatic session resume, default `--allow-all --experimental`, the
    destructive-git deny-tool set, MCP `autoConnect` glob policy, and
    `--passthru`/`--json` plan inspection.
  - `copilot-session list/resume/rename/remove` — session CRUD over
    `~/.copilot/session-state`.
  - `copilot-session-maintenance merge/compress/repair-events` — event-stream
    maintenance (Node helper).
  - `copilot-plugin`, `copilot-marketplace`, `copilot-mcp` — wrappers over the
    `copilot` CLI.
- Node module (`bin/node-*`, `bin/nvm-config`, `bin/npm-package`,
  `bin/ado-npm-token`), a bash port of `Shmuelie.Node` re-targeted to `nvm.sh`:
  Node version/alias management, npm package list/update, and an
  `ado-npm-token` that prints an `export` line for the refreshed token.
- Utilities module (`bin/*`), a bash port of `Shmuelie.Utilities`:
  - Cross-platform: `is-elevated`, `in-location`, `repair-global-json`,
    `reset-terminal`, `dotnet-tool`, `pip-package`, `uv-package`, `vscode-ext`,
    `start-vscode`, `vscode-chat`.
  - Sourceable shell helpers in `lib/utils/shell-integration.sh`
    (`shm_global_constant`, `shm_prepend_path`, `shm_session_title`, ...).
  - Windows-only commands re-implemented for Linux: `service-process`
    (systemd), `installed-apps` (dpkg/rpm/flatpak/snap), `perf-record` (perf),
    and `terminal-config`.

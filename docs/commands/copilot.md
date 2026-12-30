---
title: Copilot CLI Commands
description: Bash port of Shmuelie.Copilot for start-copilot, launch plans, OSC 9;4 terminal progress, session management, merges, plugins, marketplaces, and MCP servers.
---

# Copilot commands

A bash port of the `Shmuelie.Copilot` PowerShell module. Wraps the public
`copilot` CLI and reads `~/.copilot` session state. Every command is an
executable in `bin/`.

## Commands

All commands support [Bash and zsh completion](../guides/completions.md). Session
identifier completion reuses canonical scope and metadata filters, including
worktree-move identity, without launching a picker or the native CLI.

| Area | Command |
|---|---|
| Launcher | `start-copilot`, `copilot-launch-plan` |
| tmux-resurrect | `tmux-resurrect-copilot-save`, `tmux-restore-copilot` |
| Sessions | `copilot-session list/select/resume/rename/remove/import` |
| Session maintenance | `copilot-session-maintenance merge/compress/repair-events` |
| Plugins | `copilot-plugin list/install/update/uninstall/enable/disable` |
| Marketplaces | `copilot-marketplace list/add/remove/browse/update` |
| MCP servers | `copilot-mcp list/get/add/remove/enable/disable` |
| Config | `copilot-config list/get/set/rm` |
| Skills | `copilot-skill list/add/remove/enable/disable` |
| Instructions | `copilot-instruction list` |
| LSP servers | `copilot-lsp list` |

## start-copilot

Wraps `copilot` and adds:

- **Automatic session resume** for the current repository/branch — a single session
  resumes automatically, multiple show a picker, and a lone named session
  auto-resumes. Control it with `--no-resume`, `--resume-latest`,
  `--resume-session <id>`, `--no-auto-resume`, and `--include-unnamed`.
  An explicit `--session-id` or launcher `--dry-run` suppresses automatic
  resume and the picker; `--resume-session` remains explicit and takes priority.
- **Sensible defaults** (`--allow-all --experimental`), each disablable with
  `--no-allow-all` / `--no-experimental`.
- **Approval/output controls** — `--assisted-approval`,
  `--allow-all-tools` (suppresses the broader default `--allow-all`), and
  `--usage-output-file <path>`.
- **Default deny rules** for destructive git operations (force push, hard
  reset, rebase, amend, `git pull`, and similar); disable with
  `--no-default-deny-tools`.
- **Autopilot** when a prompt is provided; interactive otherwise.
- **`--passthru`** prints the resolved launch plan without launching.
  `copilot-launch-plan` exposes the same plan directly (add `--json`).
- **`update` / `help`** pass straight through to the executable.

```bash
start-copilot "Add unit tests for the auth module"
start-copilot --resume-latest
start-copilot --no-resume --whatif            # preview the command line
copilot-launch-plan --no-resume --json        # inspect the built args
start-copilot "fix" -- --model claude-opus-4.7 --reasoning-effort high
```

### Argument contract

`start-copilot` recognizes its own resume/permission/MCP flags plus a few common
copilot value-flags (`--model`, `--reasoning-effort`, `--agent`, `--mode`,
`--context`, `--add-dir`, `--log-level`, `--output-format`, `--session-id`,
`--name`, `-C`/`--change-dir`, `--plan`). A single bare argument is the autopilot
**prompt**. Any other copilot flags go after `--`; remote-control flags are
normalized for eligibility even there.

### Remote session control

`--remote` opts into GitHub web/mobile control only when the effective launch
directory is a Git worktree with exactly one recognized GitHub `origin` URL.
HTTPS (`https://github.com/owner/repo[.git]`), SCP-style SSH
(`git@github.com:owner/repo[.git]`), and
`ssh://git@github.com/owner/repo[.git]` are supported. No network or login check
is performed. Local-only, non-Git, non-GitHub, ambiguous, and unknown contexts
produce a warning and `--no-remote` instead, leaving local sessions usable.

`-C`/`--change-dir` controls this check. Resuming a session does not change the
launch directory; stale recorded repository metadata cannot grant eligibility.
Explicit `--no-remote` (or native `--no-remote-export`) always wins, including
after `--`. Eligible repositories do not opt in automatically. Remote export
and remote MCP authentication are separate features. Plans, `--passthru`, and
`--dry-run` use the same gated arguments as a real launch.

### Terminal progress indicators (OSC 9;4)

`start-copilot` and `copilot-launch-plan` support OSC `9;4` taskbar/tab progress
indicators for Windows Terminal sessions over SSH/WSL and inside `tmux`:

- **Default (`auto`)**: outside `tmux`, no environment override is added
  (Copilot CLI uses `WT_SESSION` natively when set). Inside `tmux`, when
  `COPILOT_MULTIPLEXER` is unset (or already `none`), the launch plan injects
  `WT_SESSION` (preserving the shell or `tmux show-environment WT_SESSION`
  value, else `1`) and `COPILOT_MULTIPLEXER=none` if either `WT_SESSION` is
  present or the attached `tmux` client advertises `progressbar` in
  `#{client_termfeatures}` with a generic `xterm*` identity (skipping non-WT
  terminals such as Kitty, Ghostty, or WezTerm).
- **Explicit overrides**: pass `--terminal-progress` (or set
  `SHM_COPILOT_TERMINAL_PROGRESS=on`) to ensure `WT_SESSION` (and
  `COPILOT_MULTIPLEXER=none` inside `tmux`, overriding any existing
  `COPILOT_MULTIPLEXER`). Pass `--no-terminal-progress` (or
  `SHM_COPILOT_TERMINAL_PROGRESS=off`) to disable launch environment overrides;
  `--no-terminal-progress` always takes precedence.
- **Launch plan visibility**: `copilot-launch-plan --json` includes an `env`
  object (`{}` when no overrides apply), while `--passthru` and `--dry-run`
  display active overrides before executing. Passthrough commands (`update` /
  `help`) skip launch environment overrides.

### MCP autoConnect policy

`start-copilot` reads the `autoConnect` field of each server in
`~/.copilot/mcp-config.json` and decides which to disable for the current
directory:

| `autoConnect` value | Behavior |
|---|---|
| `true` or omitted | Always enabled. |
| `false` | Left to the CLI's native lazy handling. |
| `["glob", ...]` | Enabled only when the current directory matches a glob. |

Use `--enable-mcp-server <name>` to force one on and forward the CLI's native
enable flag, or `--disable-mcp-server <name>` to force one off.

### Managed MCP configuration

Registration accepts `--tools '*'` for all tools, `--tools ''` for none, or a
comma-separated list such as `--tools read,write`. `--timeout` accepts
1-4294967295 milliseconds. `copilot-mcp list --json` reports Boolean `enabled`
and the exact `tools` filter; invalid native inventory is an error, not partial
or empty success.

`copilot-mcp add/remove` refuses native mutation when
`$COPILOT_HOME/mcp-config.json` (default `~/.copilot/mcp-config.json`) is a
symbolic link, including a dangling link. Manage the target directly instead;
the native CLI may replace the link during an atomic save. Ordinary or absent
configuration files retain native behavior. `--dry-run`/`--whatif` previews do
not inspect or change the target; removal accepts the preview flag before or
after the server name.

### Scoped GitHub authentication for remote MCP

Repeat `--mcp-github-auth server=https://host[:port]` to approve independent
server origins. Every server must be explicitly defined in
`--additional-mcp-config JSON|@path` as HTTP or SSE with a matching origin.
HTTPS is required, except HTTP on literal `127.0.0.1` or `[::1]`. Credentials,
paths, queries, fragments, duplicate scopes, and mismatched origins are rejected
before launch. `@~/file` resolves under `COPILOT_HOME`.

```bash
copilot-launch-plan --no-resume --additional-mcp-config @/path/to/mcp.json \
  --mcp-github-auth example=https://mcp.example.com --json
```

Planning and previews never authenticate or acquire tokens. Human previews
redact inline configuration, but reusable JSON plans retain the supplied
configuration verbatim. Prefer a configuration file and do not embed or share
credentials in plan output.

### Fleet, routing, and retrieval

`--fleet` requires a prompt (bare, `--prompt`, or `-p`) or an interactive prompt
(`--interactive`/`-i`). `--auto-tier efficiency|balance|intelligence` works with
an omitted model or `--model auto`. Repeat
`--dynamic-retrieval skills=on|skills=off` to forward ordered native settings;
the CLI persists these settings. `--mouse on|off` and `--no-mouse` are mutually
exclusive. All combinations are validated before launch, including previews.

The hidden compatibility flags `--prefer-version` and
`--enable-reasoning-summaries` remain accepted; prefer-version also suppresses
auto-update. `--no-eager-powershell-resolution` is Windows-only and is rejected
on Linux without discovering or invoking PowerShell.

### Plugin and marketplace inventories

Plugin discovery prefers strict native JSON and falls back to the legacy text
format only when the CLI explicitly rejects `--json`. Plugin objects preserve
name, full marketplace identity, version, enabled state, source, original install
source, and whether the entry is managed. Built-in and `--plugin-dir` entries
are not managed installs. Exact source matching prevents same-named plugins
from satisfying a different installation request; ambiguous direct-source
entries fail closed.

Plugin and marketplace native failures retain diagnostics and emit no inventory,
even if partial output resembles valid data. Dependent setup checks stop rather
than installing or registering something based on a failed lookup.

## Session discovery and filtering

`copilot-session list` defaults to the single GitHub `origin` repository and
the exact checked-out branch, so sessions remain visible after worktree moves.
HTTPS, SCP-style SSH, and `ssh://git@github.com/` origins normalize to
`owner/repository` (case-insensitive repository identity; case-sensitive branch).
Both session identity fields must be present to match across directories.
Incomplete metadata and unresolved current identity fall back to the recorded
current directory, but any known conflicting repository/branch excludes a
candidate. Automatic resume prefers complete identity matches over local legacy
candidates and preserves newest-first ordering within that set.
Multiple origins and unsupported remotes do not establish a repository identity.
Detached HEAD cannot establish a complete scope, but a known origin still
excludes conflicting repositories during directory fallback. `--all` is explicit
global discovery and `--id` remains an exact, directory-independent lookup.
List and select share case-insensitive `--repository`, `--branch`, `--cwd`,
and `--summary` glob filters, combined with AND. Metadata and age filters are
evaluated before identity recovery so non-matching sessions skip journal reads
and Git origin probes, and surviving recorded Git origin lookups are cached per
normalized directory path within each invocation. Pass `--skip-event-count` to
`copilot-session list` when event line counts are not needed (`eventSize` is
still reported without reading `events.jsonl`); non-picker `select --first 1` /
`--dry-run`, `rename`, and `remove` use it automatically. An explicit `--cwd` replaces
the implicit current-directory scope and matches recorded paths literally
(without resolving or normalizing them). Repository/branch/summary filters
alone do not expand the implicit scope. Missing repository, branch, or directory
metadata never matches an explicit filter, even `*`. Summary means the displayed
name, then legacy summary, then `(no summary)`.

Azure DevOps origins also normalize to `organization/project/repository`:
`https://dev.azure.com/org/project/_git/repo`,
`https://org.visualstudio.com/project/_git/repo`, and
`git@ssh.dev.azure.com:v3/org/project/repo` (or its `ssh://` spelling).
HTTPS may include a username prefix (the organization is always derived from
the host/path, never the username), `DefaultCollection/`, encoded
project/repository names, an optional `.git` suffix, and project-omitted forms
(`https://dev.azure.com/org/_git/repo` or
`https://org.visualstudio.com/[DefaultCollection/]_git/repo`) where the decoded
repository name without `.git` supplies the omitted project. Invalid escapes,
extra path segments, password-bearing/malformed authorities, query/fragment
components, decoded separators/control characters, omitted SSH projects, and
ambiguous or multiple origins fail closed to local-directory discovery.
Normalization uses Node (v12 or newer) without network access.

When recorded `workspace.yaml` metadata is missing `repository`/`branch`/`cwd`
or uses legacy Azure DevOps shapes (`Project/Repo` or
`DefaultCollection/Project/Repo`), discovery attempts read-only recovery from
the latest `session.start`/`session.resume`/`session.context_changed` lifecycle
context in `events.jsonl` (streaming the full journal with bounded buffers and
no size/line cutoffs) or a single compatible surviving recorded Git origin.
Organization is never inferred from the current checkout alone, and today's
branch never substitutes for a missing historical branch. Recorded metadata is
never rewritten, known conflicts are preserved, incomplete trailing journal
writes report only through verbose diagnostics, and malformed evidence emits an
error while keeping healthy sessions usable. Recovered identities enter
canonical launch-candidate preference consistently across listing, automatic
and latest resume, selectors, completion, and `-C`/`--change-dir`.

`--updated-before` accepts an ISO 8601 date or timestamp. `Z` or an explicit
`+HH:MM`/`-HH:MM` offset identifies an instant; omitted offsets use the local
timezone and date-only input means local midnight. `--older-than` takes a
positive integer (1-999999999) with `s`, `m`, `h`, `d`, or `w`, such as `30d`.
Days mean elapsed 24-hour periods, not calendar days. Both age cutoffs are
exclusive and combine with AND; the age clock is sampled once per invocation.
Missing update times never match age filters; creation and filesystem times
are never substituted. A malformed `created_at` **or** `updated_at` excludes
that session from discovery and prints a visible stderr diagnostic identifying
the session, field, and workspace file, without blocking healthy sessions.
Missing optional timestamps remain `null`, not errors. Sorting compares normalized
update instants, newest first, with undated sessions last.

```bash
copilot-session list --all --repository 'owner/*' --branch 'feature/*' --json
copilot-session list --cwd '/work/*' --summary '*cleanup*' --older-than 30d --json
copilot-session list --all --updated-before '2026-08-01T00:00:00Z' --json |
  jq -r '.[].id' |
  while IFS= read -r id; do copilot-session remove "$id" --dry-run; done
```

Discovery never deletes anything. Removal remains a separate explicit,
previewable operation and revalidates each session ID against the session root.

## Global session selection

`copilot-session select` searches all recorded sessions, filters by
the shared metadata/age filters plus an `--id` glob, and resumes from the
selected session's recorded directory. `--first` limits newest-first candidates
only after all filters have matched:

```bash
copilot-session select
copilot-session select --repository 'shmuelie/*' --branch main --first 1
copilot-session select --stay-in-directory "continue" -- --model fast
copilot-session select --dry-run --first 1
```

Multiple matches use the configured fzf or console picker with descriptive
summaries and no default selection:

- **fzf mode** opens fullscreen (`--no-height`) with **all matching sessions**
  in a single scrollable, fuzzy-searchable list, a single-line header, and a
  responsive `--preview` pane showing the highlighted session's full name, ID,
  repository, branch, directory, update time, and event count. It initially
  focuses `? - Full session details` rather than a session; `N` starts new and
  `C` (or Esc) cancels (status 130).
- **Console fallback** paginates with single-letter keys (up to **22 sessions
  per page**), adapting each page to terminal height and line wrapping so the
  context header, choices, and prompt fit without scrolling off-screen. `M`
  moves forward, `P` moves back, `N` starts new, and `C` cancels (status 130);
  new and cancel are available on every page. No blank/numeric input selects a
  default. `?` shows full page details and `?A` shows one session's metadata,
  paging or pausing on interactive terminals before redrawing the menu.

Labels sanitize terminal controls and line separators and retain up to
80 Unicode text elements including `...`. Only duplicate displayed names
(including truncation collisions) receive branch suffixes, computed across all
candidates. Literal ampersands remain session data; selections always map to the
original session ID, not the displayed label.
Dry-run requires the
filters or `--first 1` to resolve exactly one session and never opens a picker.

### Replaceable session picker

`start-copilot`, `copilot-launch-plan`, and `copilot-session select` accept
`--selector <executable>` (a single executable path or PATH command, not a shell
command string). It receives a JSON array on stdin with the same original
session objects as `copilot-session list --json`: `id`, displayed `name`, `cwd`,
`branch`, `repository`, `createdAt`, `updatedAt`, `eventCount`, `eventSize`, and
`path`. Missing metadata is `null`. Diagnostics belong on stderr; stdout must
contain exactly one JSON object:

| Result | Meaning |
|---|---|
| `{"id":"candidate-id"}` | Resume that exact original candidate. |
| `{"action":"new"}` | Start a new session (in the current directory). |
| `{"action":"cancel"}` | Abort with status 130, without launching. |

Returned metadata is never trusted: only the ID is used, and it must belong to
the original candidate set. Invalid output, unknown IDs, and executable failures
are errors with no automatic fallback. Selectors work without a console and
introduce no UI dependency. The default fzf/console picker remains available;
an unavailable console or failed picker aborts instead of silently launching.

Launchers call the selector **only when existing resume policy needs a picker**:
origin/branch identity and legacy-directory preference, ignored names, unnamed
filtering, automatic single session and lone named-session resume,
`--resume-latest`, explicit resume,
`--session-id`, `--no-resume`, and `--defer-resume` still apply. Selection changes
only resume, not model, MCP, deny-tool, or passthrough arguments.
Global `select` calls a supplied selector even for one candidate, after shared
filtering and `--first`. With no candidates the launcher starts new, while
global `select` reports no matches; neither invokes the callback. Dry-run never
invokes any selector.

For example, an executable `choose-session` can select the newest already
filtered candidate without interpreting shell code:

```bash
#!/usr/bin/env bash
jq 'if length > 0 then {id: .[0].id} else {action: "new"} end'
```

```bash
copilot-session select --summary '*cleanup*' --older-than 7d --selector ./choose-session
start-copilot --no-auto-resume --selector ./choose-session --model fast
```

## Directory changes

`start-copilot -C <directory>` (also `--change-dir`) resolves a relative target
once against the caller and requires an existing filesystem directory.
Session/branch selection, selector callbacks, executable discovery (including
relative PATH entries), and MCP path policy use that effective directory,
including preview and plan-only calls. Planning never changes the caller's
directory, even on errors or cancellation. Normal launch arguments contain one
absolute native directory option; help/update retain their passthrough spelling.
The JSON launch plan includes `cwd`, the absolute effective directory.
`copilot-session resume` execs `copilot` directly.

### Terminal lifecycle

With terminal stdin and stdout, `start-copilot` temporarily enables Bash job
control so the native CLI owns its foreground process group. tmux's
`pane_current_command` and default automatic window naming therefore show the
native `copilot`, without changing tmux configuration. The wrapper remains
available to run `reset-terminal` on a nonzero exit and preserves the original
exit status; successful exits do not reset the terminal.

Ctrl+C interrupts the native foreground job, with status 130 and recovery when
it terminates from that signal. Ctrl+Z suspends both native job and wrapper;
use the calling shell's `fg` to resume the same process. Stops are not treated as
failed exits, including repeated suspend/resume. Background interaction is not a
replacement for `fg`: a terminal-reading CLI must run in the foreground.
Redirected execution does not enable job control. The launcher's prior monitor
setting is restored before terminal recovery. Native process naming applies to
native executables; shell-script shims may still identify as their interpreter.

Terminal regression coverage uses a compiled native mock and a private tmux
socket, including actual reset escape sequences. It requires `cc`, `python3`,
and `tmux`; that optional suite explicitly skips when they are unavailable.

## Session maintenance

The event-stream algorithms (relocating orphaned tool events, synthesizing
missing tool completions, compacting, and merging) are implemented in
`lib/copilot/session-maintenance.js` and run under Node, which is always present
where the Copilot CLI runs.

Workspace scalar fields are decoded from plain, single-line or multiline
quoted, literal-block, and folded-block YAML. Rename and merge operations safely
quote updated values while preserving unrelated workspace metadata.
Lookup and rewriting share block boundaries: mapping-looking text within a
literal/folded scalar never shadows real fields. LF, CRLF, and CR line endings
and the indentation of untouched fields are retained, including when a
multiline name is renamed back to one line.

```bash
copilot-session list --json
copilot-session-maintenance repair-events <id>
copilot-session-maintenance compress <id> --keep 10
copilot-session-maintenance merge <id1> <id2> --remove-source
```

`--keep` must be a positive integer. Repair, compress, and merge drop malformed
or truncated JSONL lines when a valid session remains and report the count.
Invalid empty-ID records and unknown-model tool completions are filtered before
relocation, so out-of-order malformed completions cannot reappear after repair.
Valid raw start/completion records retain their payloads.
Commands that rewrite existing files create `.bak` copies unless
`--no-backup` is supplied.

All destructive session operations resolve IDs through a canonical direct-child
guard under `COPILOT_HOME/session-state`; path-like IDs and symlink escapes are
rejected. Failed merges clean their partial destination and preserve sources.
Merge preflights files, research, and rewind artifacts before creating the
destination. Differing contents, incompatible case-only paths, file/directory
conflicts, symbolic links (including dangling links), and special files abort
without removing sources. Overlapping regular files require matching SHA-256
hashes. Hidden files and nested backup directories are retained, and copied
contents are verified before optional source removal. Preview skips artifact
inspection and copying. Merge inactive sessions only; concurrent source changes
and rollback of partially completed source deletion are not supported.

Checkpoint bodies use the same collision and SHA-256 checks, including hidden,
nested, and unindexed files. Only the root `checkpoints/index.md` is regenerated.
Its supported format is a plain three-column `# | Title | File` Markdown table:
numbers are reassigned, while titles and relative file references are retained.
Markdown links, absolute/traversing paths, missing bodies, linked paths, and
non-file bodies are rejected. The generated index and all body copies are read
back and verified before source removal; nested `index.md` files remain ordinary
checkpoint bodies.

## tmux-resurrect session capture and restore

`tmux-resurrect-copilot-save` and `tmux-restore-copilot` preserve exact Copilot
CLI session UUIDs across `tmux-resurrect` save/restore cycles without colliding
when multiple panes share a working directory or re-running one-shot flags.

Add the post-save hook to `~/.tmux.conf`:

```tmux
set -g @resurrect-hook-post-save-layout 'tmux-resurrect-copilot-save'
```

- **`tmux-resurrect-copilot-save`** inspects active
  `${COPILOT_HOME:-$HOME/.copilot}/session-state/*/inuse.<pid>.{lock,hold}` files,
  traces each live `copilot` process up to its tmux `pane_pid`, distinguishes
  `start-copilot` vs raw `copilot`, preserves user flags (such as `--model`,
  `--agent`, `--mode`, `--remote`, `--no-allow-all`), strips conflicting or
  one-shot flags (`--no-resume`, `--resume-latest`, `--resume-session`,
  `--resume`, `--session-id`, `--continue`, `-p`/`--prompt`, `-i`/`--interactive`,
  and positional autopilot prompts), and atomically rewrites matching `pane`
  rows to invoke `tmux-restore-copilot`. When multiple Copilot panes are
  captured, startup is staggered by `--delay`/`--stagger` (default `2` seconds
  per additional pane; pass `0` or set `SHM_TMUX_RESURRECT_COPILOT_DELAY=0` to
  disable).
- **`tmux-restore-copilot`** removes stale dead-PID `inuse.<pid>.lock` and
  `inuse.<pid>.hold` files
  (only when `/proc/<pid>` is missing or not a `copilot` process), aborts
  cleanly to the interactive shell if a live `copilot` process already holds
  the session or if the session directory no longer exists, waits for any
  `--delay`, and `exec`s `start-copilot --resume-session <uuid> [flags]` (or
  `copilot --resume <uuid> [flags]`).

## Requirements

- `copilot` and `jq` on `PATH`.
- `node` (v12 or newer) for the native session picker, Azure origin
  normalization, and session-maintenance subcommands.

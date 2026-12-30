---
title: GitHub CLI Commands
description: Bash port of Shmuelie.GitHub wrapping gh for accounts, repositories, issues, labels, milestones, pull requests, releases, and Actions workflows with process-scoped multi-account auth.
---

# GitHub CLI commands

A bash port of the `Shmuelie.GitHub` PowerShell module wrapping the official
[GitHub CLI (`gh`)](https://cli.github.com/). All commands support
[Bash and zsh completion](../guides/completions.md) without invoking `gh` or
performing network calls.

## Commands

| Area | Command | Subcommands |
| --- | --- | --- |
| Accounts | `github-account` | `list`, `switch` |
| Repositories | `github-repo` | `list`, `view` |
| Issues | `github-issue` | `list`, `view`, `create`, `edit`, `close` |
| Labels | `github-label` | `list`, `set` |
| Milestones | `github-milestone` | `list` |
| Pull requests | `github-pr` | `list`, `view`, `create`, `edit`, `checks`, `merge`, `close` |
| Releases | `github-release` | `list`, `view`, `create`, `delete` |
| Actions workflows | `github-workflow` | `list`, `run` |
| Actions runs | `github-run` | `list`, `view`, `rerun` |

## Process-scoped multi-account selection

Pass `--account <login>` (and optionally `--hostname <host>`, default
`github.com`) to any workflow command to resolve an ephemeral token via
`gh auth token` and scope `GH_TOKEN` / `GH_HOST` strictly to the child `gh`
process:

- Global `gh auth switch` state is **never** mutated (only explicit
  `github-account switch` switches the active account).
- Caller environment variables (`GH_TOKEN`, `GH_HOST`) are never modified.
- Tokens are never passed on process command lines (`argv`) and known token
  formats/headers are redacted from stderr and error output.

## Safety and validation

- Sourcing `lib/github/*.sh` never launches `gh`, performs network calls, or
  mutates authentication state.
- Hostnames, owners/accounts, repositories (`owner/repo` or `host/owner/repo`),
  Git refs, label hex colors, positive integer IDs/limits, and free-text
  parameters (rejecting control characters and unintended leading dashes) are
  validated before invoking `gh`.
- All state-changing commands support `--dry-run` / `--whatif` previews without
  invoking `gh` or resolving tokens.
- High-impact destructive operations (`github-pr merge` and
  `github-release delete`) fail closed in non-interactive shells unless `--yes`
  is supplied explicitly, and prompt on interactive terminals.
- `github-account list` accepts exit codes `0` and `1` from `gh auth status`;
  `github-pr checks` accepts exit codes `0`, `1`, and `8` from `gh pr checks`.

## Examples

```bash
github-account list --hostname github.com --json
github-repo list octocat --limit 20
github-issue list --repo octocat/Hello-World --state open --label bug --json
github-pr checks 12 --repo octocat/Hello-World --account octocat
github-release create v1.0.0 --repo octocat/Hello-World --generate-notes --verify-tag --dry-run
github-workflow run ci.yml --repo octocat/Hello-World --ref main --field env=staging --dry-run
github-run rerun 12345 --repo octocat/Hello-World --failed-only --dry-run
```

## Requirements

- [GitHub CLI (`gh`)](https://cli.github.com/) installed on `PATH` and
  authenticated (`gh auth login`).
- `jq` on `PATH`.

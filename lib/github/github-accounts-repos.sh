#!/usr/bin/env bash
# github-accounts-repos.sh — account and repository commands ported from
# Shmuelie.GitHub (Get-GitHubAccount, Switch-GitHubAccount, Get-GitHubRepository).
#
# Source lib/common.sh and lib/github/github-common.sh first.
# shellcheck disable=SC2034  # DRY_RUN and JSON are consumed by lib/common.sh helpers.

if [[ -n "${_SHM_GITHUB_ACCOUNTS_REPOS_SOURCED:-}" ]]; then
    return 0
fi
_SHM_GITHUB_ACCOUNTS_REPOS_SOURCED=1

# --- github-account ---------------------------------------------------------

_github_account_usage() { cat <<'EOF'
Usage: github-account <list|switch> [options]

Manage authenticated GitHub CLI (gh) accounts.

Subcommands:
  list    [--hostname HOST] [--active-only] [--json]
  switch  <account> [--hostname HOST] [--dry-run] [--json]
EOF
}

_github_account_list() {
    local hostname='' active_only=0
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_account_usage; return 0 ;;
            --json) JSON=1; shift ;;
            --hostname) [[ $# -ge 2 ]] || die "Option $1 requires a value."; hostname="$2"; shift 2 ;;
            --hostname=*) hostname="${1#*=}"; shift ;;
            --active-only) active_only=1; shift ;;
            *) die "Unknown option or argument: $1" ;;
        esac
    done

    require_cmd jq
    [[ -z "$hostname" ]] || github_assert_hostname "$hostname" 'Hostname'

    local -a gh_args=(auth status --json hosts)
    if [[ -n "$hostname" ]]; then
        gh_args+=(--hostname "$hostname")
    fi

    github_invoke_cli '' '' '0,1' '1' "${gh_args[@]}"
    local normalized='[]'
    if [[ -n "${GH_LAST_STDOUT//[[:space:]]/}" ]]; then
        normalized="$(printf '%s' "$GH_LAST_STDOUT" | jq \
            --arg host "$hostname" \
            --argjson activeOnly "$([[ "$active_only" == "1" ]] && echo true || echo false)" '
            def nz: if . == null or . == "" then null else . end;
            def parse_scopes:
                if . == null then []
                elif type == "string" then (split(",") | map(gsub("^\\s+|\\s+$"; "") | gsub("^'\''|'\''$"; "")) | map(select(length > 0)))
                elif type == "array" then .
                else [] end;
            [
                (.hosts // {}) | to_entries[]
                | select($host == "" or (.key | ascii_downcase) == ($host | ascii_downcase))
                | .key as $h
                | (.value // [])[]
                | select((.active // false) or ($activeOnly | not))
                | {
                    hostname: $h,
                    login: (.login // "" | tostring),
                    active: (.active // false | if . then true else false end),
                    state: (.state // "" | tostring),
                    tokenSource: (.tokenSource // "" | tostring),
                    gitProtocol: (.gitProtocol // "" | tostring),
                    scopes: (.scopes | parse_scopes)
                }
            ]
        ')"
    fi

    if [[ "${JSON:-0}" == "1" ]]; then
        printf '%s\n' "$normalized"
    else
        printf '%s' "$normalized" | jq -r '.[] | [.hostname, .login, (if .active then "true" else "false" end), .state, .gitProtocol] | @tsv' \
            | github_print_table $'HOSTNAME\tLOGIN\tACTIVE\tSTATE\tPROTOCOL'
    fi
}

_github_account_switch() {
    local account='' hostname='github.com'
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_account_usage; return 0 ;;
            --dry-run|--whatif) DRY_RUN=1; shift ;;
            --json) JSON=1; shift ;;
            --hostname) [[ $# -ge 2 ]] || die "Option $1 requires a value."; hostname="$2"; shift 2 ;;
            --hostname=*) hostname="${1#*=}"; shift ;;
            -*) die "Unknown option: $1" ;;
            *)
                [[ -z "$account" ]] || die "Unexpected extra argument: $1"
                account="$1"; shift
                ;;
        esac
    done

    [[ -n "$account" ]] || die "github-account switch requires an account login."
    github_assert_owner "$account" 'Account'
    github_assert_hostname "$hostname" 'Hostname'

    if ! should_process "Switch active GitHub CLI account ($account@$hostname)"; then
        return 0
    fi

    github_invoke_cli '' '' '0' '1' auth switch --hostname "$hostname" --user "$account"

    if [[ "${JSON:-0}" == "1" ]]; then
        require_cmd jq
        jq -n --arg hostname "$hostname" --arg login "$account" \
            '{hostname: $hostname, login: $login, switched: true}'
    else
        printf 'Switched active GitHub CLI account on %s to %s.\n' "$hostname" "$account"
    fi
}

github_account_main() {
    local sub="${1:-}"
    case "$sub" in
        -h|--help|'') _github_account_usage; [[ -n "$sub" ]] ;;
        list) shift; _github_account_list "$@" ;;
        switch) shift; _github_account_switch "$@" ;;
        *) die "Unknown subcommand: $sub (expected list or switch)" ;;
    esac
}

# --- github-repo ------------------------------------------------------------

_github_repo_usage() { cat <<'EOF'
Usage: github-repo <list|view> [options]

List or inspect GitHub repositories via gh.

Subcommands:
  list  [owner] [--owner OWNER] [--fork] [--source] [--archived]
        [--visibility public|private|internal] [--limit N]
        [--account LOGIN] [--hostname HOST] [--json]
  view  <owner/repo> [--account LOGIN] [--hostname HOST] [--json]
EOF
}

_GITHUB_REPO_FIELDS='name,nameWithOwner,description,url,isPrivate,isArchived,isFork,defaultBranchRef,parent,visibility,updatedAt,pushedAt,stargazerCount,forkCount,primaryLanguage'

_github_repo_normalize_jq() {
    cat <<'EOF'
def nz: if . == null or . == "" then null else . end;
def norm_repo:
    {
        name: (.name // "" | tostring),
        nameWithOwner: (.nameWithOwner // "" | tostring),
        description: (.description // "" | tostring),
        url: (.url // "" | tostring),
        visibility: (.visibility // "" | tostring),
        isPrivate: (.isPrivate // false),
        isArchived: (.isArchived // false),
        isFork: (.isFork // false),
        defaultBranch: ((.defaultBranchRef.name // "") | nz),
        parent: (
            if .parent == null then null
            elif (.parent.owner.login // "") != "" and (.parent.name // "") != "" then "\(.parent.owner.login)/\(.parent.name)"
            elif (.parent.nameWithOwner // "") != "" then .parent.nameWithOwner
            else null end
        ),
        primaryLanguage: ((.primaryLanguage.name // "") | nz),
        stargazerCount: (.stargazerCount // 0),
        forkCount: (.forkCount // 0),
        updatedAt: .updatedAt,
        pushedAt: .pushedAt
    };
EOF
}

_github_repo_list() {
    local owner='' fork=0 source_only=0 archived=0 visibility='' limit=30 account='' hostname=''
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_repo_usage; return 0 ;;
            --json) JSON=1; shift ;;
            --owner) [[ $# -ge 2 ]] || die "Option $1 requires a value."; owner="$2"; shift 2 ;;
            --owner=*) owner="${1#*=}"; shift ;;
            --fork) fork=1; shift ;;
            --source) source_only=1; shift ;;
            --archived) archived=1; shift ;;
            --visibility) [[ $# -ge 2 ]] || die "Option $1 requires a value."; visibility="$2"; shift 2 ;;
            --visibility=*) visibility="${1#*=}"; shift ;;
            --limit) [[ $# -ge 2 ]] || die "Option $1 requires a value."; limit="$2"; shift 2 ;;
            --limit=*) limit="${1#*=}"; shift ;;
            --account) [[ $# -ge 2 ]] || die "Option $1 requires a value."; account="$2"; shift 2 ;;
            --account=*) account="${1#*=}"; shift ;;
            --hostname) [[ $# -ge 2 ]] || die "Option $1 requires a value."; hostname="$2"; shift 2 ;;
            --hostname=*) hostname="${1#*=}"; shift ;;
            -*) die "Unknown option: $1" ;;
            *)
                [[ -z "$owner" ]] || die "Unexpected extra argument: $1"
                owner="$1"; shift
                ;;
        esac
    done

    require_cmd jq
    github_assert_positive_int "$limit" 'Limit' 1000
    [[ -z "$owner" ]] || github_assert_owner "$owner" 'Owner'
    if [[ -n "$visibility" ]]; then
        case "$visibility" in
            public|private|internal) ;;
            *) die "Invalid --visibility '$visibility': expected public, private, or internal." ;;
        esac
    fi

    local -a gh_args=(repo list)
    [[ -z "$owner" ]] || gh_args+=("$owner")
    [[ "$fork" == "1" ]] && gh_args+=(--fork)
    [[ "$source_only" == "1" ]] && gh_args+=(--source)
    [[ "$archived" == "1" ]] && gh_args+=(--archived)
    [[ -z "$visibility" ]] || gh_args+=(--visibility "$visibility")
    gh_args+=(--limit "$limit" --json "$_GITHUB_REPO_FIELDS")

    github_invoke_cli "$account" "$hostname" '0' '0' "${gh_args[@]}"
    local normalized='[]'
    if [[ -n "${GH_LAST_STDOUT//[[:space:]]/}" ]]; then
        normalized="$(printf '%s' "$GH_LAST_STDOUT" | jq "$(_github_repo_normalize_jq) [.[] | norm_repo]")"
    fi

    if [[ "${JSON:-0}" == "1" ]]; then
        printf '%s\n' "$normalized"
    else
        printf '%s' "$normalized" | jq -r '.[] | [.nameWithOwner, .visibility, (.defaultBranch // ""), (.primaryLanguage // ""), (.stargazerCount | tostring)] | @tsv' \
            | github_print_table $'REPOSITORY\tVISIBILITY\tDEFAULT BRANCH\tLANGUAGE\tSTARS'
    fi
}

_github_repo_view() {
    local repo='' account='' hostname=''
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_repo_usage; return 0 ;;
            --json) JSON=1; shift ;;
            --account) [[ $# -ge 2 ]] || die "Option $1 requires a value."; account="$2"; shift 2 ;;
            --account=*) account="${1#*=}"; shift ;;
            --hostname) [[ $# -ge 2 ]] || die "Option $1 requires a value."; hostname="$2"; shift 2 ;;
            --hostname=*) hostname="${1#*=}"; shift ;;
            -*) die "Unknown option: $1" ;;
            *)
                [[ -z "$repo" ]] || die "Unexpected extra argument: $1"
                repo="$1"; shift
                ;;
        esac
    done

    require_cmd jq
    [[ -n "$repo" ]] || die "github-repo view requires <owner/repo>."
    github_assert_repository "$repo" 'Repository'

    github_invoke_cli "$account" "$hostname" '0' '0' repo view "$repo" --json "$_GITHUB_REPO_FIELDS"
    local normalized='{}'
    if [[ -n "${GH_LAST_STDOUT//[[:space:]]/}" ]]; then
        normalized="$(printf '%s' "$GH_LAST_STDOUT" | jq "$(_github_repo_normalize_jq) norm_repo")"
    fi

    if [[ "${JSON:-0}" == "1" ]]; then
        printf '%s\n' "$normalized"
    else
        printf '%s' "$normalized" | jq -r '[.nameWithOwner, .visibility, (.defaultBranch // ""), (.primaryLanguage // ""), .url] | @tsv' \
            | github_print_table $'REPOSITORY\tVISIBILITY\tDEFAULT BRANCH\tLANGUAGE\tURL'
    fi
}

github_repo_main() {
    local sub="${1:-}"
    case "$sub" in
        -h|--help|'') _github_repo_usage; [[ -n "$sub" ]] ;;
        list) shift; _github_repo_list "$@" ;;
        view) shift; _github_repo_view "$@" ;;
        *) die "Unknown subcommand: $sub (expected list or view)" ;;
    esac
}

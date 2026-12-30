#!/usr/bin/env bash
# github-issues.sh — issue, label, and milestone commands ported from
# Shmuelie.GitHub (Get/New/Set/Close-GitHubIssue, Get/Set-GitHubLabel,
# Get-GitHubMilestone).
#
# Source lib/common.sh and lib/github/github-common.sh first.
# shellcheck disable=SC2034  # DRY_RUN and JSON are consumed by lib/common.sh helpers.

if [[ -n "${_SHM_GITHUB_ISSUES_SOURCED:-}" ]]; then
    return 0
fi
_SHM_GITHUB_ISSUES_SOURCED=1

_GITHUB_ISSUE_FIELDS='number,title,body,state,url,author,labels,assignees,milestone,createdAt,updatedAt,closedAt'

# --- github-issue -----------------------------------------------------------

_github_issue_usage() { cat <<'EOF'
Usage: github-issue <list|view|create|edit|close> [options]

Manage GitHub issues via gh with strict validation and process-scoped auth.

Subcommands:
  list   [--repo OWNER/REPO] [--state open|closed|all] [--label L]...
         [--assignee A] [--author U] [--milestone M] [--search Q] [--limit N]
         [--account LOGIN] [--hostname HOST] [--json]
  view   <number> [--repo OWNER/REPO] [--account LOGIN] [--hostname HOST] [--json]
  create <title> [--body TEXT] [--label L]... [--assignee A]... [--milestone M]
         [--repo OWNER/REPO] [--account LOGIN] [--hostname HOST] [--dry-run] [--json]
  edit   <number> [--title T] [--body TEXT] [--add-label L]... [--remove-label L]...
         [--add-assignee A]... [--remove-assignee A]... [--milestone M]
         [--repo OWNER/REPO] [--account LOGIN] [--hostname HOST] [--dry-run] [--json]
  close  <number> [--reason completed|"not planned"] [--comment TEXT]
         [--repo OWNER/REPO] [--account LOGIN] [--hostname HOST] [--dry-run] [--json]
EOF
}

_github_issue_norm_jq() {
    cat <<'EOF'
def nz: if . == null or . == "" then null else . end;
def norm_issue($repo):
    {
        number: (.number // 0),
        title: (.title // "" | tostring),
        body: (.body // "" | tostring),
        state: (.state // "" | tostring),
        url: (.url // "" | tostring),
        author: ((.author.login // "") | nz),
        labels: [(.labels // [])[] | (.name // "" | tostring)],
        assignees: [(.assignees // [])[] | (.login // "" | tostring)],
        milestone: ((.milestone.title // "") | nz),
        repository: ($repo | nz),
        createdAt: .createdAt,
        updatedAt: .updatedAt,
        closedAt: .closedAt
    };
EOF
}

_github_issue_list() {
    local repo='' state='open' assignee='' author='' milestone='' search='' limit=30 account='' hostname=''
    local -a labels=()
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_issue_usage; return 0 ;;
            --json) JSON=1; shift ;;
            --repo|-R) [[ $# -ge 2 ]] || die "Option $1 requires a value."; repo="$2"; shift 2 ;;
            --repo=*) repo="${1#*=}"; shift ;;
            --state) [[ $# -ge 2 ]] || die "Option $1 requires a value."; state="$2"; shift 2 ;;
            --state=*) state="${1#*=}"; shift ;;
            --label) [[ $# -ge 2 ]] || die "Option $1 requires a value."; labels+=("$2"); shift 2 ;;
            --label=*) labels+=("${1#*=}"); shift ;;
            --assignee) [[ $# -ge 2 ]] || die "Option $1 requires a value."; assignee="$2"; shift 2 ;;
            --assignee=*) assignee="${1#*=}"; shift ;;
            --author) [[ $# -ge 2 ]] || die "Option $1 requires a value."; author="$2"; shift 2 ;;
            --author=*) author="${1#*=}"; shift ;;
            --milestone) [[ $# -ge 2 ]] || die "Option $1 requires a value."; milestone="$2"; shift 2 ;;
            --milestone=*) milestone="${1#*=}"; shift ;;
            --search) [[ $# -ge 2 ]] || die "Option $1 requires a value."; search="$2"; shift 2 ;;
            --search=*) search="${1#*=}"; shift ;;
            --limit) [[ $# -ge 2 ]] || die "Option $1 requires a value."; limit="$2"; shift 2 ;;
            --limit=*) limit="${1#*=}"; shift ;;
            --account) [[ $# -ge 2 ]] || die "Option $1 requires a value."; account="$2"; shift 2 ;;
            --account=*) account="${1#*=}"; shift ;;
            --hostname) [[ $# -ge 2 ]] || die "Option $1 requires a value."; hostname="$2"; shift 2 ;;
            --hostname=*) hostname="${1#*=}"; shift ;;
            *) die "Unknown option or argument: $1" ;;
        esac
    done

    require_cmd jq
    case "$state" in
        open|closed|all) ;;
        *) die "Invalid --state '$state': expected open, closed, or all." ;;
    esac
    github_assert_positive_int "$limit" 'Limit' 1000
    [[ -z "$repo" ]] || github_assert_repository "$repo" 'Repository'

    local -a gh_args=(issue list)
    [[ -z "$repo" ]] || gh_args+=(--repo "$repo")
    gh_args+=(--state "$state")
    local l
    for l in "${labels[@]+"${labels[@]}"}"; do
        github_assert_token_text "$l" 'Label' 1 0
        gh_args+=(--label "$l")
    done
    if [[ -n "$assignee" ]]; then
        github_assert_token_text "$assignee" 'Assignee' 1 0
        gh_args+=(--assignee "$assignee")
    fi
    if [[ -n "$author" ]]; then
        github_assert_token_text "$author" 'Author' 1 0
        gh_args+=(--author "$author")
    fi
    if [[ -n "$milestone" ]]; then
        github_assert_token_text "$milestone" 'Milestone' 1 0
        gh_args+=(--milestone "$milestone")
    fi
    if [[ -n "$search" ]]; then
        github_assert_token_text "$search" 'Search' 0 0
        gh_args+=(--search "$search")
    fi
    gh_args+=(--limit "$limit" --json "$_GITHUB_ISSUE_FIELDS")

    github_invoke_cli "$account" "$hostname" '0' '0' "${gh_args[@]}"
    local normalized='[]'
    if [[ -n "${GH_LAST_STDOUT//[[:space:]]/}" ]]; then
        normalized="$(printf '%s' "$GH_LAST_STDOUT" | jq --arg repo "$repo" "$(_github_issue_norm_jq) [.[] | norm_issue(\$repo)]")"
    fi

    if [[ "${JSON:-0}" == "1" ]]; then
        printf '%s\n' "$normalized"
    else
        printf '%s' "$normalized" | jq -r '.[] | ["#\(.number)", .state, (.labels | join(",")), .title] | @tsv' \
            | github_print_table $'NUMBER\tSTATE\tLABELS\tTITLE'
    fi
}

_github_issue_view() {
    local number='' repo='' account='' hostname=''
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_issue_usage; return 0 ;;
            --json) JSON=1; shift ;;
            --repo|-R) [[ $# -ge 2 ]] || die "Option $1 requires a value."; repo="$2"; shift 2 ;;
            --repo=*) repo="${1#*=}"; shift ;;
            --account) [[ $# -ge 2 ]] || die "Option $1 requires a value."; account="$2"; shift 2 ;;
            --account=*) account="${1#*=}"; shift ;;
            --hostname) [[ $# -ge 2 ]] || die "Option $1 requires a value."; hostname="$2"; shift 2 ;;
            --hostname=*) hostname="${1#*=}"; shift ;;
            -*) die "Unknown option: $1" ;;
            *)
                [[ -z "$number" ]] || die "Unexpected extra argument: $1"
                number="$1"; shift
                ;;
        esac
    done

    require_cmd jq
    [[ -n "$number" ]] || die "github-issue view requires an issue number."
    github_assert_positive_int "$number" 'Number'
    [[ -z "$repo" ]] || github_assert_repository "$repo" 'Repository'

    local -a gh_args=(issue view "$number")
    [[ -z "$repo" ]] || gh_args+=(--repo "$repo")
    gh_args+=(--json "$_GITHUB_ISSUE_FIELDS")

    github_invoke_cli "$account" "$hostname" '0' '0' "${gh_args[@]}"
    local normalized='{}'
    if [[ -n "${GH_LAST_STDOUT//[[:space:]]/}" ]]; then
        normalized="$(printf '%s' "$GH_LAST_STDOUT" | jq --arg repo "$repo" "$(_github_issue_norm_jq) norm_issue(\$repo)")"
    fi

    if [[ "${JSON:-0}" == "1" ]]; then
        printf '%s\n' "$normalized"
    else
        printf '%s' "$normalized" | jq -r '["#\(.number)", .state, (.author // ""), .title, .url] | @tsv' \
            | github_print_table $'NUMBER\tSTATE\tAUTHOR\tTITLE\tURL'
    fi
}

_github_issue_create() {
    local title='' body='' milestone='' repo='' account='' hostname=''
    local -a labels=() assignees=()
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_issue_usage; return 0 ;;
            --dry-run|--whatif) DRY_RUN=1; shift ;;
            --json) JSON=1; shift ;;
            --title) [[ $# -ge 2 ]] || die "Option $1 requires a value."; title="$2"; shift 2 ;;
            --title=*) title="${1#*=}"; shift ;;
            --body) [[ $# -ge 2 ]] || die "Option $1 requires a value."; body="$2"; shift 2 ;;
            --body=*) body="${1#*=}"; shift ;;
            --label) [[ $# -ge 2 ]] || die "Option $1 requires a value."; labels+=("$2"); shift 2 ;;
            --label=*) labels+=("${1#*=}"); shift ;;
            --assignee) [[ $# -ge 2 ]] || die "Option $1 requires a value."; assignees+=("$2"); shift 2 ;;
            --assignee=*) assignees+=("${1#*=}"); shift ;;
            --milestone) [[ $# -ge 2 ]] || die "Option $1 requires a value."; milestone="$2"; shift 2 ;;
            --milestone=*) milestone="${1#*=}"; shift ;;
            --repo|-R) [[ $# -ge 2 ]] || die "Option $1 requires a value."; repo="$2"; shift 2 ;;
            --repo=*) repo="${1#*=}"; shift ;;
            --account) [[ $# -ge 2 ]] || die "Option $1 requires a value."; account="$2"; shift 2 ;;
            --account=*) account="${1#*=}"; shift ;;
            --hostname) [[ $# -ge 2 ]] || die "Option $1 requires a value."; hostname="$2"; shift 2 ;;
            --hostname=*) hostname="${1#*=}"; shift ;;
            -*) die "Unknown option: $1" ;;
            *)
                [[ -z "$title" ]] || die "Unexpected extra argument: $1"
                title="$1"; shift
                ;;
        esac
    done

    [[ -n "$title" ]] || die "github-issue create requires a title."
    github_assert_token_text "$title" 'Title' 0 0
    [[ -z "$body" ]] || github_assert_token_text "$body" 'Body' 0 1
    [[ -z "$repo" ]] || github_assert_repository "$repo" 'Repository'
    [[ -z "$hostname" ]] || github_assert_hostname "$hostname" 'Hostname'
    [[ -z "$account" ]] || github_assert_owner "$account" 'Account'

    local -a gh_args=(issue create)
    [[ -z "$repo" ]] || gh_args+=(--repo "$repo")
    gh_args+=(--title "$title" --body "$body")
    local item
    for item in "${labels[@]+"${labels[@]}"}"; do
        github_assert_token_text "$item" 'Label' 1 0
        gh_args+=(--label "$item")
    done
    for item in "${assignees[@]+"${assignees[@]}"}"; do
        github_assert_token_text "$item" 'Assignee' 1 0
        gh_args+=(--assignee "$item")
    done
    if [[ -n "$milestone" ]]; then
        github_assert_token_text "$milestone" 'Milestone' 1 0
        gh_args+=(--milestone "$milestone")
    fi

    local target="${repo:+$repo ($title)}"
    target="${target:-$title}"
    if ! should_process "Create GitHub issue ($target)"; then
        return 0
    fi

    github_invoke_cli "$account" "$hostname" '0' '0' "${gh_args[@]}"
    local url num=''
    url="${GH_LAST_STDOUT#"${GH_LAST_STDOUT%%[![:space:]]*}"}"
    url="${url%"${url##*[![:space:]]}"}"
    if [[ "$url" =~ /issues/([0-9]+)$ ]]; then
        num="${BASH_REMATCH[1]}"
    fi

    if [[ "${JSON:-0}" == "1" ]]; then
        require_cmd jq
        jq -n --arg num "$num" --arg title "$title" --arg url "$url" --arg repo "$repo" '
            def nz: if . == "" then null else . end;
            {
                number: (if $num == "" then null else ($num | tonumber) end),
                title: $title,
                state: "OPEN",
                url: $url,
                repository: ($repo | nz)
            }'
    else
        printf '%s\n' "$url"
    fi
}

_github_issue_edit() {
    local number='' title='' body='' milestone='' repo='' account='' hostname=''
    local has_title=0 has_body=0 has_milestone=0 has_change=0
    local -a add_labels=() remove_labels=() add_assignees=() remove_assignees=()
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_issue_usage; return 0 ;;
            --dry-run|--whatif) DRY_RUN=1; shift ;;
            --json) JSON=1; shift ;;
            --title) [[ $# -ge 2 ]] || die "Option $1 requires a value."; title="$2"; has_title=1; shift 2 ;;
            --title=*) title="${1#*=}"; has_title=1; shift ;;
            --body) [[ $# -ge 2 ]] || die "Option $1 requires a value."; body="$2"; has_body=1; shift 2 ;;
            --body=*) body="${1#*=}"; has_body=1; shift ;;
            --add-label) [[ $# -ge 2 ]] || die "Option $1 requires a value."; add_labels+=("$2"); shift 2 ;;
            --add-label=*) add_labels+=("${1#*=}"); shift ;;
            --remove-label) [[ $# -ge 2 ]] || die "Option $1 requires a value."; remove_labels+=("$2"); shift 2 ;;
            --remove-label=*) remove_labels+=("${1#*=}"); shift ;;
            --add-assignee) [[ $# -ge 2 ]] || die "Option $1 requires a value."; add_assignees+=("$2"); shift 2 ;;
            --add-assignee=*) add_assignees+=("${1#*=}"); shift ;;
            --remove-assignee) [[ $# -ge 2 ]] || die "Option $1 requires a value."; remove_assignees+=("$2"); shift 2 ;;
            --remove-assignee=*) remove_assignees+=("${1#*=}"); shift ;;
            --milestone) [[ $# -ge 2 ]] || die "Option $1 requires a value."; milestone="$2"; has_milestone=1; shift 2 ;;
            --milestone=*) milestone="${1#*=}"; has_milestone=1; shift ;;
            --repo|-R) [[ $# -ge 2 ]] || die "Option $1 requires a value."; repo="$2"; shift 2 ;;
            --repo=*) repo="${1#*=}"; shift ;;
            --account) [[ $# -ge 2 ]] || die "Option $1 requires a value."; account="$2"; shift 2 ;;
            --account=*) account="${1#*=}"; shift ;;
            --hostname) [[ $# -ge 2 ]] || die "Option $1 requires a value."; hostname="$2"; shift 2 ;;
            --hostname=*) hostname="${1#*=}"; shift ;;
            -*) die "Unknown option: $1" ;;
            *)
                [[ -z "$number" ]] || die "Unexpected extra argument: $1"
                number="$1"; shift
                ;;
        esac
    done

    [[ -n "$number" ]] || die "github-issue edit requires an issue number."
    github_assert_positive_int "$number" 'Number'
    [[ -z "$repo" ]] || github_assert_repository "$repo" 'Repository'
    [[ -z "$hostname" ]] || github_assert_hostname "$hostname" 'Hostname'
    [[ -z "$account" ]] || github_assert_owner "$account" 'Account'

    local -a gh_args=(issue edit "$number")
    [[ -z "$repo" ]] || gh_args+=(--repo "$repo")
    if [[ "$has_title" == "1" ]]; then
        github_assert_token_text "$title" 'Title' 0 0
        gh_args+=(--title "$title")
        has_change=1
    fi
    if [[ "$has_body" == "1" ]]; then
        [[ -z "$body" ]] || github_assert_token_text "$body" 'Body' 0 1
        gh_args+=(--body "$body")
        has_change=1
    fi
    local item
    for item in "${add_labels[@]+"${add_labels[@]}"}"; do
        github_assert_token_text "$item" 'AddLabel' 1 0
        gh_args+=(--add-label "$item")
        has_change=1
    done
    for item in "${remove_labels[@]+"${remove_labels[@]}"}"; do
        github_assert_token_text "$item" 'RemoveLabel' 1 0
        gh_args+=(--remove-label "$item")
        has_change=1
    done
    for item in "${add_assignees[@]+"${add_assignees[@]}"}"; do
        github_assert_token_text "$item" 'AddAssignee' 1 0
        gh_args+=(--add-assignee "$item")
        has_change=1
    done
    for item in "${remove_assignees[@]+"${remove_assignees[@]}"}"; do
        github_assert_token_text "$item" 'RemoveAssignee' 1 0
        gh_args+=(--remove-assignee "$item")
        has_change=1
    done
    if [[ "$has_milestone" == "1" ]]; then
        github_assert_token_text "$milestone" 'Milestone' 1 0
        gh_args+=(--milestone "$milestone")
        has_change=1
    fi

    [[ "$has_change" == "1" ]] || die "Specify at least one field to update on the GitHub issue."

    local target="${repo:+$repo}#${number}"
    if ! should_process "Update GitHub issue ($target)"; then
        return 0
    fi

    github_invoke_cli "$account" "$hostname" '0' '0' "${gh_args[@]}"
    local url
    url="${GH_LAST_STDOUT#"${GH_LAST_STDOUT%%[![:space:]]*}"}"
    url="${url%"${url##*[![:space:]]}"}"

    if [[ "${JSON:-0}" == "1" ]]; then
        require_cmd jq
        jq -n --argjson num "$number" --arg repo "$repo" --arg url "$url" '
            def nz: if . == "" then null else . end;
            {number: $num, repository: ($repo | nz), url: ($url | nz), updated: true}'
    else
        printf 'Updated issue %s%s\n' "$target" "${url:+ ($url)}"
    fi
}

_github_issue_close() {
    local number='' reason='' comment='' repo='' account='' hostname=''
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_issue_usage; return 0 ;;
            --dry-run|--whatif) DRY_RUN=1; shift ;;
            --json) JSON=1; shift ;;
            --reason) [[ $# -ge 2 ]] || die "Option $1 requires a value."; reason="$2"; shift 2 ;;
            --reason=*) reason="${1#*=}"; shift ;;
            --comment) [[ $# -ge 2 ]] || die "Option $1 requires a value."; comment="$2"; shift 2 ;;
            --comment=*) comment="${1#*=}"; shift ;;
            --repo|-R) [[ $# -ge 2 ]] || die "Option $1 requires a value."; repo="$2"; shift 2 ;;
            --repo=*) repo="${1#*=}"; shift ;;
            --account) [[ $# -ge 2 ]] || die "Option $1 requires a value."; account="$2"; shift 2 ;;
            --account=*) account="${1#*=}"; shift ;;
            --hostname) [[ $# -ge 2 ]] || die "Option $1 requires a value."; hostname="$2"; shift 2 ;;
            --hostname=*) hostname="${1#*=}"; shift ;;
            -*) die "Unknown option: $1" ;;
            *)
                [[ -z "$number" ]] || die "Unexpected extra argument: $1"
                number="$1"; shift
                ;;
        esac
    done

    [[ -n "$number" ]] || die "github-issue close requires an issue number."
    github_assert_positive_int "$number" 'Number'
    [[ -z "$repo" ]] || github_assert_repository "$repo" 'Repository'
    [[ -z "$hostname" ]] || github_assert_hostname "$hostname" 'Hostname'
    [[ -z "$account" ]] || github_assert_owner "$account" 'Account'
    if [[ -n "$reason" ]]; then
        case "$reason" in
            completed|'not planned') ;;
            *) die "Invalid --reason '$reason': expected 'completed' or 'not planned'." ;;
        esac
    fi
    [[ -z "$comment" ]] || github_assert_token_text "$comment" 'Comment' 0 1

    local -a gh_args=(issue close "$number")
    [[ -z "$repo" ]] || gh_args+=(--repo "$repo")
    [[ -z "$reason" ]] || gh_args+=(--reason "$reason")
    [[ -z "$comment" ]] || gh_args+=(--comment "$comment")

    local target="${repo:+$repo}#${number}"
    if ! should_process "Close GitHub issue ($target)"; then
        return 0
    fi

    github_invoke_cli "$account" "$hostname" '0' '0' "${gh_args[@]}"

    if [[ "${JSON:-0}" == "1" ]]; then
        require_cmd jq
        jq -n --argjson num "$number" --arg repo "$repo" --arg reason "$reason" '
            def nz: if . == "" then null else . end;
            {number: $num, repository: ($repo | nz), state: "CLOSED", reason: ($reason | nz)}'
    else
        printf 'Closed issue %s.\n' "$target"
    fi
}

github_issue_main() {
    local sub="${1:-}"
    case "$sub" in
        -h|--help|'') _github_issue_usage; [[ -n "$sub" ]] ;;
        list) shift; _github_issue_list "$@" ;;
        view) shift; _github_issue_view "$@" ;;
        create) shift; _github_issue_create "$@" ;;
        edit) shift; _github_issue_edit "$@" ;;
        close) shift; _github_issue_close "$@" ;;
        *) die "Unknown subcommand: $sub (expected list, view, create, edit, or close)" ;;
    esac
}

# --- github-label -----------------------------------------------------------

_github_label_usage() { cat <<'EOF'
Usage: github-label <list|set> [options]

List or upsert GitHub repository labels via gh.

Subcommands:
  list  [--repo OWNER/REPO] [--search Q] [--limit N]
        [--account LOGIN] [--hostname HOST] [--json]
  set   <name> [--description TEXT] [--color HEX]
        [--repo OWNER/REPO] [--account LOGIN] [--hostname HOST] [--dry-run] [--json]
EOF
}

_github_label_list() {
    local repo='' search='' limit=100 account='' hostname=''
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_label_usage; return 0 ;;
            --json) JSON=1; shift ;;
            --repo|-R) [[ $# -ge 2 ]] || die "Option $1 requires a value."; repo="$2"; shift 2 ;;
            --repo=*) repo="${1#*=}"; shift ;;
            --search) [[ $# -ge 2 ]] || die "Option $1 requires a value."; search="$2"; shift 2 ;;
            --search=*) search="${1#*=}"; shift ;;
            --limit) [[ $# -ge 2 ]] || die "Option $1 requires a value."; limit="$2"; shift 2 ;;
            --limit=*) limit="${1#*=}"; shift ;;
            --account) [[ $# -ge 2 ]] || die "Option $1 requires a value."; account="$2"; shift 2 ;;
            --account=*) account="${1#*=}"; shift ;;
            --hostname) [[ $# -ge 2 ]] || die "Option $1 requires a value."; hostname="$2"; shift 2 ;;
            --hostname=*) hostname="${1#*=}"; shift ;;
            *) die "Unknown option or argument: $1" ;;
        esac
    done

    require_cmd jq
    github_assert_positive_int "$limit" 'Limit' 1000
    [[ -z "$repo" ]] || github_assert_repository "$repo" 'Repository'
    [[ -z "$search" ]] || github_assert_token_text "$search" 'Search' 0 0

    local -a gh_args=(label list)
    [[ -z "$repo" ]] || gh_args+=(--repo "$repo")
    [[ -z "$search" ]] || gh_args+=(--search "$search")
    gh_args+=(--limit "$limit" --json 'name,description,color,isDefault,url')

    github_invoke_cli "$account" "$hostname" '0' '0' "${gh_args[@]}"
    local normalized='[]'
    if [[ -n "${GH_LAST_STDOUT//[[:space:]]/}" ]]; then
        normalized="$(printf '%s' "$GH_LAST_STDOUT" | jq --arg repo "$repo" '
            def nz: if . == null or . == "" then null else . end;
            [.[] | {
                name: (.name // "" | tostring),
                description: (.description // "" | tostring),
                color: (.color // "" | tostring),
                isDefault: (.isDefault // false),
                url: (.url // "" | tostring),
                repository: ($repo | nz)
            }]
        ')"
    fi

    if [[ "${JSON:-0}" == "1" ]]; then
        printf '%s\n' "$normalized"
    else
        printf '%s' "$normalized" | jq -r '.[] | [.name, .color, .description] | @tsv' \
            | github_print_table $'NAME\tCOLOR\tDESCRIPTION'
    fi
}

_github_label_set() {
    local name='' description='' has_description=0 color='' repo='' account='' hostname=''
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_label_usage; return 0 ;;
            --dry-run|--whatif) DRY_RUN=1; shift ;;
            --json) JSON=1; shift ;;
            --description) [[ $# -ge 2 ]] || die "Option $1 requires a value."; description="$2"; has_description=1; shift 2 ;;
            --description=*) description="${1#*=}"; has_description=1; shift ;;
            --color) [[ $# -ge 2 ]] || die "Option $1 requires a value."; color="$2"; shift 2 ;;
            --color=*) color="${1#*=}"; shift ;;
            --repo|-R) [[ $# -ge 2 ]] || die "Option $1 requires a value."; repo="$2"; shift 2 ;;
            --repo=*) repo="${1#*=}"; shift ;;
            --account) [[ $# -ge 2 ]] || die "Option $1 requires a value."; account="$2"; shift 2 ;;
            --account=*) account="${1#*=}"; shift ;;
            --hostname) [[ $# -ge 2 ]] || die "Option $1 requires a value."; hostname="$2"; shift 2 ;;
            --hostname=*) hostname="${1#*=}"; shift ;;
            -*) die "Unknown option: $1" ;;
            *)
                [[ -z "$name" ]] || die "Unexpected extra argument: $1"
                name="$1"; shift
                ;;
        esac
    done

    [[ -n "$name" ]] || die "github-label set requires a label name."
    github_assert_token_text "$name" 'Name' 1 0
    [[ -z "$repo" ]] || github_assert_repository "$repo" 'Repository'
    [[ -z "$hostname" ]] || github_assert_hostname "$hostname" 'Hostname'
    [[ -z "$account" ]] || github_assert_owner "$account" 'Account'

    local normalized_color=''
    if [[ -n "$color" ]]; then
        normalized_color="$(github_normalize_color "$color")"
    fi
    if [[ "$has_description" == "1" ]]; then
        github_assert_token_text "$description" 'Description' 0 0
    fi

    local -a gh_args=(label create "$name" --force)
    [[ -z "$repo" ]] || gh_args+=(--repo "$repo")
    [[ "$has_description" == "1" ]] && gh_args+=(--description "$description")
    [[ -z "$normalized_color" ]] || gh_args+=(--color "$normalized_color")

    local target="${repo:+$repo }label '$name'"
    if ! should_process "Create or update GitHub $target"; then
        return 0
    fi

    github_invoke_cli "$account" "$hostname" '0' '0' "${gh_args[@]}"

    if [[ "${JSON:-0}" == "1" ]]; then
        require_cmd jq
        jq -n --arg name "$name" --arg desc "$description" --arg color "$normalized_color" --arg repo "$repo" '
            def nz: if . == "" then null else . end;
            {name: $name, description: ($desc | nz), color: ($color | nz), repository: ($repo | nz)}'
    else
        printf "Set GitHub %s.\n" "$target"
    fi
}

github_label_main() {
    local sub="${1:-}"
    case "$sub" in
        -h|--help|'') _github_label_usage; [[ -n "$sub" ]] ;;
        list) shift; _github_label_list "$@" ;;
        set) shift; _github_label_set "$@" ;;
        *) die "Unknown subcommand: $sub (expected list or set)" ;;
    esac
}

# --- github-milestone -------------------------------------------------------

_github_milestone_usage() { cat <<'EOF'
Usage: github-milestone list [owner/repo] [options]

List GitHub repository milestones via gh api --paginate.

Options:
  --repo, -R OWNER/REPO     Target repository (or positional owner/repo).
  --state open|closed|all   Milestone state filter (default: open).
  --account LOGIN           Process-scoped gh account login.
  --hostname HOST           GitHub hostname.
  --json                    Emit JSON array.
EOF
}

_github_milestone_list() {
    local repo='' state='open' account='' hostname=''
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_milestone_usage; return 0 ;;
            --json) JSON=1; shift ;;
            --repo|-R) [[ $# -ge 2 ]] || die "Option $1 requires a value."; repo="$2"; shift 2 ;;
            --repo=*) repo="${1#*=}"; shift ;;
            --state) [[ $# -ge 2 ]] || die "Option $1 requires a value."; state="$2"; shift 2 ;;
            --state=*) state="${1#*=}"; shift ;;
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
    case "$state" in
        open|closed|all) ;;
        *) die "Invalid --state '$state': expected open, closed, or all." ;;
    esac

    local repo_segment='{owner}/{repo}'
    if [[ -n "$repo" ]]; then
        github_assert_repository "$repo" 'Repository'
        local -a parts=()
        IFS='/' read -r -a parts <<< "$repo"
        if [[ ${#parts[@]} -eq 3 ]]; then
            repo_segment="${parts[1]}/${parts[2]}"
        else
            repo_segment="$repo"
        fi
    fi

    local endpoint="repos/${repo_segment}/milestones?state=${state}&per_page=100"
    github_invoke_cli "$account" "$hostname" '0' '0' api "$endpoint" --paginate
    local normalized='[]'
    if [[ -n "${GH_LAST_STDOUT//[[:space:]]/}" ]]; then
        normalized="$(printf '%s' "$GH_LAST_STDOUT" | jq -s --arg repo "$repo" '
            def nz: if . == null or . == "" then null else . end;
            (map(if type == "array" then . else [.] end) | add // [])
            | map({
                number: (.number // 0),
                title: (.title // "" | tostring),
                description: (.description // "" | tostring),
                state: (.state // "" | tostring),
                openIssues: (.open_issues // 0),
                closedIssues: (.closed_issues // 0),
                dueOn: .due_on,
                url: (.html_url // "" | tostring),
                repository: ($repo | nz)
            })
        ')"
    fi

    if [[ "${JSON:-0}" == "1" ]]; then
        printf '%s\n' "$normalized"
    else
        printf '%s' "$normalized" | jq -r '.[] | ["#\(.number)", .state, "\(.openIssues)/\(.closedIssues)", .title] | @tsv' \
            | github_print_table $'NUMBER\tSTATE\tOPEN/CLOSED\tTITLE'
    fi
}

github_milestone_main() {
    local sub="${1:-}"
    case "$sub" in
        -h|--help|'') _github_milestone_usage; [[ -n "$sub" ]] ;;
        list) shift; _github_milestone_list "$@" ;;
        *) die "Unknown subcommand: $sub (expected list)" ;;
    esac
}

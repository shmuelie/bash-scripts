#!/usr/bin/env bash
# github-prs.sh — pull request commands ported from Shmuelie.GitHub
# (Get/New/Set/Merge/Close-GitHubPullRequest, Get-GitHubPullRequestCheck).
#
# Source lib/common.sh and lib/github/github-common.sh first.
# shellcheck disable=SC2034  # DRY_RUN and JSON are consumed by lib/common.sh helpers.

if [[ -n "${_SHM_GITHUB_PRS_SOURCED:-}" ]]; then
    return 0
fi
_SHM_GITHUB_PRS_SOURCED=1

_GITHUB_PR_FIELDS='number,title,body,state,isDraft,url,baseRefName,headRefName,author,labels,assignees,reviewDecision,mergeable,createdAt,updatedAt,mergedAt,closedAt'

_github_pr_usage() { cat <<'EOF'
Usage: github-pr <list|view|create|edit|checks|merge|close> [options]

Manage GitHub pull requests and status checks via gh.

Subcommands:
  list    [--repo OWNER/REPO] [--state open|closed|merged|all] [--base REF]
          [--head REF] [--author U] [--assignee A] [--label L]... [--draft]
          [--search Q] [--limit N] [--account LOGIN] [--hostname HOST] [--json]
  view    <number> [--repo OWNER/REPO] [--account LOGIN] [--hostname HOST] [--json]
  create  <title> [--body TEXT] [--base REF] [--head REF] [--draft]
          [--label L]... [--reviewer R]... [--assignee A]...
          [--repo OWNER/REPO] [--account LOGIN] [--hostname HOST] [--dry-run] [--json]
  edit    <number> [--title T] [--body TEXT] [--base REF]
          [--add-label L]... [--remove-label L]...
          [--add-reviewer R]... [--remove-reviewer R]...
          [--add-assignee A]... [--remove-assignee A]...
          [--repo OWNER/REPO] [--account LOGIN] [--hostname HOST] [--dry-run] [--json]
  checks  <number> [--required] [--repo OWNER/REPO]
          [--account LOGIN] [--hostname HOST] [--json]
  merge   <number> [--method merge|squash|rebase] [--delete-branch] [--auto]
          [--subject TEXT] [--body TEXT] [--repo OWNER/REPO]
          [--account LOGIN] [--hostname HOST] [--yes] [--confirm] [--dry-run] [--json]
  close   <number> [--comment TEXT] [--delete-branch] [--repo OWNER/REPO]
          [--account LOGIN] [--hostname HOST] [--dry-run] [--json]
EOF
}

_github_pr_norm_jq() {
    cat <<'EOF'
def nz: if . == null or . == "" then null else . end;
def norm_pr($repo):
    {
        number: (.number // 0),
        title: (.title // "" | tostring),
        body: (.body // "" | tostring),
        state: (.state // "" | tostring),
        isDraft: (.isDraft // false),
        url: (.url // "" | tostring),
        baseRefName: (.baseRefName // "" | tostring),
        headRefName: (.headRefName // "" | tostring),
        author: ((.author.login // "") | nz),
        labels: [(.labels // [])[] | (.name // "" | tostring)],
        assignees: [(.assignees // [])[] | (.login // "" | tostring)],
        reviewDecision: (.reviewDecision // "" | tostring),
        mergeable: (.mergeable // "" | tostring),
        repository: ($repo | nz),
        createdAt: .createdAt,
        updatedAt: .updatedAt,
        mergedAt: .mergedAt,
        closedAt: .closedAt
    };
EOF
}

_github_pr_list() {
    local repo='' state='open' base='' head='' author='' assignee='' draft=0 search='' limit=30 account='' hostname=''
    local -a labels=()
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_pr_usage; return 0 ;;
            --json) JSON=1; shift ;;
            --repo|-R) [[ $# -ge 2 ]] || die "Option $1 requires a value."; repo="$2"; shift 2 ;;
            --repo=*) repo="${1#*=}"; shift ;;
            --state) [[ $# -ge 2 ]] || die "Option $1 requires a value."; state="$2"; shift 2 ;;
            --state=*) state="${1#*=}"; shift ;;
            --base) [[ $# -ge 2 ]] || die "Option $1 requires a value."; base="$2"; shift 2 ;;
            --base=*) base="${1#*=}"; shift ;;
            --head) [[ $# -ge 2 ]] || die "Option $1 requires a value."; head="$2"; shift 2 ;;
            --head=*) head="${1#*=}"; shift ;;
            --author) [[ $# -ge 2 ]] || die "Option $1 requires a value."; author="$2"; shift 2 ;;
            --author=*) author="${1#*=}"; shift ;;
            --assignee) [[ $# -ge 2 ]] || die "Option $1 requires a value."; assignee="$2"; shift 2 ;;
            --assignee=*) assignee="${1#*=}"; shift ;;
            --label) [[ $# -ge 2 ]] || die "Option $1 requires a value."; labels+=("$2"); shift 2 ;;
            --label=*) labels+=("${1#*=}"); shift ;;
            --draft) draft=1; shift ;;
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
        open|closed|merged|all) ;;
        *) die "Invalid --state '$state': expected open, closed, merged, or all." ;;
    esac
    github_assert_positive_int "$limit" 'Limit' 1000
    [[ -z "$repo" ]] || github_assert_repository "$repo" 'Repository'
    [[ -z "$base" ]] || github_assert_ref_name "$base" 'Base'
    [[ -z "$head" ]] || github_assert_ref_name "$head" 'Head'

    local -a gh_args=(pr list)
    [[ -z "$repo" ]] || gh_args+=(--repo "$repo")
    gh_args+=(--state "$state")
    [[ -z "$base" ]] || gh_args+=(--base "$base")
    [[ -z "$head" ]] || gh_args+=(--head "$head")
    if [[ -n "$author" ]]; then
        github_assert_token_text "$author" 'Author' 1 0
        gh_args+=(--author "$author")
    fi
    if [[ -n "$assignee" ]]; then
        github_assert_token_text "$assignee" 'Assignee' 1 0
        gh_args+=(--assignee "$assignee")
    fi
    local l
    for l in "${labels[@]+"${labels[@]}"}"; do
        github_assert_token_text "$l" 'Label' 1 0
        gh_args+=(--label "$l")
    done
    [[ "$draft" == "1" ]] && gh_args+=(--draft)
    if [[ -n "$search" ]]; then
        github_assert_token_text "$search" 'Search' 0 0
        gh_args+=(--search "$search")
    fi
    gh_args+=(--limit "$limit" --json "$_GITHUB_PR_FIELDS")

    github_invoke_cli "$account" "$hostname" '0' '0' "${gh_args[@]}"
    local normalized='[]'
    if [[ -n "${GH_LAST_STDOUT//[[:space:]]/}" ]]; then
        normalized="$(printf '%s' "$GH_LAST_STDOUT" | jq --arg repo "$repo" "$(_github_pr_norm_jq) [.[] | norm_pr(\$repo)]")"
    fi

    if [[ "${JSON:-0}" == "1" ]]; then
        printf '%s\n' "$normalized"
    else
        printf '%s' "$normalized" | jq -r '.[] | ["#\(.number)", .state, .headRefName, .title] | @tsv' \
            | github_print_table $'NUMBER\tSTATE\tBRANCH\tTITLE'
    fi
}

_github_pr_view() {
    local number='' repo='' account='' hostname=''
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_pr_usage; return 0 ;;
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
    [[ -n "$number" ]] || die "github-pr view requires a PR number."
    github_assert_positive_int "$number" 'Number'
    [[ -z "$repo" ]] || github_assert_repository "$repo" 'Repository'

    local -a gh_args=(pr view "$number")
    [[ -z "$repo" ]] || gh_args+=(--repo "$repo")
    gh_args+=(--json "$_GITHUB_PR_FIELDS")

    github_invoke_cli "$account" "$hostname" '0' '0' "${gh_args[@]}"
    local normalized='{}'
    if [[ -n "${GH_LAST_STDOUT//[[:space:]]/}" ]]; then
        normalized="$(printf '%s' "$GH_LAST_STDOUT" | jq --arg repo "$repo" "$(_github_pr_norm_jq) norm_pr(\$repo)")"
    fi

    if [[ "${JSON:-0}" == "1" ]]; then
        printf '%s\n' "$normalized"
    else
        printf '%s' "$normalized" | jq -r '["#\(.number)", .state, "\(.headRefName) -> \(.baseRefName)", .title, .url] | @tsv' \
            | github_print_table $'NUMBER\tSTATE\tBRANCHES\tTITLE\tURL'
    fi
}

_github_pr_create() {
    local title='' body='' base='' head='' draft=0 repo='' account='' hostname=''
    local -a labels=() reviewers=() assignees=()
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_pr_usage; return 0 ;;
            --dry-run|--whatif) DRY_RUN=1; shift ;;
            --json) JSON=1; shift ;;
            --title) [[ $# -ge 2 ]] || die "Option $1 requires a value."; title="$2"; shift 2 ;;
            --title=*) title="${1#*=}"; shift ;;
            --body) [[ $# -ge 2 ]] || die "Option $1 requires a value."; body="$2"; shift 2 ;;
            --body=*) body="${1#*=}"; shift ;;
            --base) [[ $# -ge 2 ]] || die "Option $1 requires a value."; base="$2"; shift 2 ;;
            --base=*) base="${1#*=}"; shift ;;
            --head) [[ $# -ge 2 ]] || die "Option $1 requires a value."; head="$2"; shift 2 ;;
            --head=*) head="${1#*=}"; shift ;;
            --draft) draft=1; shift ;;
            --label) [[ $# -ge 2 ]] || die "Option $1 requires a value."; labels+=("$2"); shift 2 ;;
            --label=*) labels+=("${1#*=}"); shift ;;
            --reviewer) [[ $# -ge 2 ]] || die "Option $1 requires a value."; reviewers+=("$2"); shift 2 ;;
            --reviewer=*) reviewers+=("${1#*=}"); shift ;;
            --assignee) [[ $# -ge 2 ]] || die "Option $1 requires a value."; assignees+=("$2"); shift 2 ;;
            --assignee=*) assignees+=("${1#*=}"); shift ;;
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

    [[ -n "$title" ]] || die "github-pr create requires a title."
    github_assert_token_text "$title" 'Title' 0 0
    [[ -z "$body" ]] || github_assert_token_text "$body" 'Body' 0 1
    [[ -z "$repo" ]] || github_assert_repository "$repo" 'Repository'
    [[ -z "$base" ]] || github_assert_ref_name "$base" 'Base'
    [[ -z "$head" ]] || github_assert_ref_name "$head" 'Head'
    [[ -z "$hostname" ]] || github_assert_hostname "$hostname" 'Hostname'
    [[ -z "$account" ]] || github_assert_owner "$account" 'Account'

    local -a gh_args=(pr create)
    [[ -z "$repo" ]] || gh_args+=(--repo "$repo")
    gh_args+=(--title "$title" --body "$body")
    [[ -z "$base" ]] || gh_args+=(--base "$base")
    [[ -z "$head" ]] || gh_args+=(--head "$head")
    [[ "$draft" == "1" ]] && gh_args+=(--draft)
    local item
    for item in "${labels[@]+"${labels[@]}"}"; do
        github_assert_token_text "$item" 'Label' 1 0
        gh_args+=(--label "$item")
    done
    for item in "${reviewers[@]+"${reviewers[@]}"}"; do
        github_assert_token_text "$item" 'Reviewer' 1 0
        gh_args+=(--reviewer "$item")
    done
    for item in "${assignees[@]+"${assignees[@]}"}"; do
        github_assert_token_text "$item" 'Assignee' 1 0
        gh_args+=(--assignee "$item")
    done

    local target="${repo:+$repo ($title)}"
    target="${target:-$title}"
    if ! should_process "Create GitHub pull request ($target)"; then
        return 0
    fi

    github_invoke_cli "$account" "$hostname" '0' '0' "${gh_args[@]}"
    local url num=''
    url="${GH_LAST_STDOUT#"${GH_LAST_STDOUT%%[![:space:]]*}"}"
    url="${url%"${url##*[![:space:]]}"}"
    if [[ "$url" =~ /pull/([0-9]+)$ ]]; then
        num="${BASH_REMATCH[1]}"
    fi

    if [[ "${JSON:-0}" == "1" ]]; then
        require_cmd jq
        jq -n --arg num "$num" --arg title "$title" --arg url "$url" \
            --arg base "$base" --arg head "$head" --arg repo "$repo" \
            --argjson isDraft "$([[ "$draft" == "1" ]] && echo true || echo false)" '
            def nz: if . == "" then null else . end;
            {
                number: (if $num == "" then null else ($num | tonumber) end),
                title: $title,
                state: "OPEN",
                isDraft: $isDraft,
                url: $url,
                baseRefName: ($base | nz),
                headRefName: ($head | nz),
                repository: ($repo | nz)
            }'
    else
        printf '%s\n' "$url"
    fi
}

_github_pr_edit() {
    local number='' title='' body='' base='' repo='' account='' hostname=''
    local has_title=0 has_body=0 has_base=0 has_change=0
    local -a add_labels=() remove_labels=() add_reviewers=() remove_reviewers=() add_assignees=() remove_assignees=()
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_pr_usage; return 0 ;;
            --dry-run|--whatif) DRY_RUN=1; shift ;;
            --json) JSON=1; shift ;;
            --title) [[ $# -ge 2 ]] || die "Option $1 requires a value."; title="$2"; has_title=1; shift 2 ;;
            --title=*) title="${1#*=}"; has_title=1; shift ;;
            --body) [[ $# -ge 2 ]] || die "Option $1 requires a value."; body="$2"; has_body=1; shift 2 ;;
            --body=*) body="${1#*=}"; has_body=1; shift ;;
            --base) [[ $# -ge 2 ]] || die "Option $1 requires a value."; base="$2"; has_base=1; shift 2 ;;
            --base=*) base="${1#*=}"; has_base=1; shift ;;
            --add-label) [[ $# -ge 2 ]] || die "Option $1 requires a value."; add_labels+=("$2"); shift 2 ;;
            --add-label=*) add_labels+=("${1#*=}"); shift ;;
            --remove-label) [[ $# -ge 2 ]] || die "Option $1 requires a value."; remove_labels+=("$2"); shift 2 ;;
            --remove-label=*) remove_labels+=("${1#*=}"); shift ;;
            --add-reviewer) [[ $# -ge 2 ]] || die "Option $1 requires a value."; add_reviewers+=("$2"); shift 2 ;;
            --add-reviewer=*) add_reviewers+=("${1#*=}"); shift ;;
            --remove-reviewer) [[ $# -ge 2 ]] || die "Option $1 requires a value."; remove_reviewers+=("$2"); shift 2 ;;
            --remove-reviewer=*) remove_reviewers+=("${1#*=}"); shift ;;
            --add-assignee) [[ $# -ge 2 ]] || die "Option $1 requires a value."; add_assignees+=("$2"); shift 2 ;;
            --add-assignee=*) add_assignees+=("${1#*=}"); shift ;;
            --remove-assignee) [[ $# -ge 2 ]] || die "Option $1 requires a value."; remove_assignees+=("$2"); shift 2 ;;
            --remove-assignee=*) remove_assignees+=("${1#*=}"); shift ;;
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

    [[ -n "$number" ]] || die "github-pr edit requires a PR number."
    github_assert_positive_int "$number" 'Number'
    [[ -z "$repo" ]] || github_assert_repository "$repo" 'Repository'
    [[ -z "$hostname" ]] || github_assert_hostname "$hostname" 'Hostname'
    [[ -z "$account" ]] || github_assert_owner "$account" 'Account'

    local -a gh_args=(pr edit "$number")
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
    if [[ "$has_base" == "1" ]]; then
        github_assert_ref_name "$base" 'Base'
        gh_args+=(--base "$base")
        has_change=1
    fi
    local item
    for item in "${add_labels[@]+"${add_labels[@]}"}"; do
        github_assert_token_text "$item" 'AddLabel' 1 0
        gh_args+=(--add-label "$item"); has_change=1
    done
    for item in "${remove_labels[@]+"${remove_labels[@]}"}"; do
        github_assert_token_text "$item" 'RemoveLabel' 1 0
        gh_args+=(--remove-label "$item"); has_change=1
    done
    for item in "${add_reviewers[@]+"${add_reviewers[@]}"}"; do
        github_assert_token_text "$item" 'AddReviewer' 1 0
        gh_args+=(--add-reviewer "$item"); has_change=1
    done
    for item in "${remove_reviewers[@]+"${remove_reviewers[@]}"}"; do
        github_assert_token_text "$item" 'RemoveReviewer' 1 0
        gh_args+=(--remove-reviewer "$item"); has_change=1
    done
    for item in "${add_assignees[@]+"${add_assignees[@]}"}"; do
        github_assert_token_text "$item" 'AddAssignee' 1 0
        gh_args+=(--add-assignee "$item"); has_change=1
    done
    for item in "${remove_assignees[@]+"${remove_assignees[@]}"}"; do
        github_assert_token_text "$item" 'RemoveAssignee' 1 0
        gh_args+=(--remove-assignee "$item"); has_change=1
    done

    [[ "$has_change" == "1" ]] || die "Specify at least one field to update on the GitHub pull request."

    local target="${repo:+$repo}#${number}"
    if ! should_process "Update GitHub pull request ($target)"; then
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
        printf 'Updated pull request %s%s\n' "$target" "${url:+ ($url)}"
    fi
}

_github_pr_checks() {
    local number='' required=0 repo='' account='' hostname=''
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_pr_usage; return 0 ;;
            --json) JSON=1; shift ;;
            --required) required=1; shift ;;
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
    [[ -n "$number" ]] || die "github-pr checks requires a PR number."
    github_assert_positive_int "$number" 'Number'
    [[ -z "$repo" ]] || github_assert_repository "$repo" 'Repository'

    local -a gh_args=(pr checks "$number")
    [[ -z "$repo" ]] || gh_args+=(--repo "$repo")
    [[ "$required" == "1" ]] && gh_args+=(--required)
    gh_args+=(--json 'name,state,bucket,workflow,link,startedAt,completedAt,description')

    github_invoke_cli "$account" "$hostname" '0,1,8' '0' "${gh_args[@]}"
    if [[ -z "${GH_LAST_STDOUT//[[:space:]]/}" && "$GH_LAST_EXIT" -ne 0 ]]; then
        local msg="GitHub CLI (gh) failed while querying checks for PR #$number (exit code $GH_LAST_EXIT)."
        [[ -z "${GH_LAST_STDERR//[[:space:]]/}" ]] || msg+=$'\n'"$GH_LAST_STDERR"
        die "$msg"
    fi

    local normalized='[]'
    if [[ -n "${GH_LAST_STDOUT//[[:space:]]/}" ]]; then
        normalized="$(printf '%s' "$GH_LAST_STDOUT" | jq --argjson num "$number" --arg repo "$repo" '
            def nz: if . == null or . == "" then null else . end;
            [.[] | {
                number: $num,
                name: (.name // "" | tostring),
                state: (.state // "" | tostring),
                bucket: (.bucket // "" | tostring),
                workflow: (.workflow // "" | tostring),
                link: (.link // "" | tostring),
                description: (.description // "" | tostring),
                startedAt: .startedAt,
                completedAt: .completedAt,
                repository: ($repo | nz)
            }]
        ')"
    fi

    if [[ "${JSON:-0}" == "1" ]]; then
        printf '%s\n' "$normalized"
    else
        printf '%s' "$normalized" | jq -r '.[] | [.name, .bucket, .state, .workflow] | @tsv' \
            | github_print_table $'CHECK\tBUCKET\tSTATE\tWORKFLOW'
    fi
}

_github_pr_merge() {
    local number='' method='squash' delete_branch=0 auto=0 subject='' body='' repo='' account='' hostname=''
    local yes_flag=0 confirm_flag=0
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_pr_usage; return 0 ;;
            --dry-run|--whatif) DRY_RUN=1; shift ;;
            --json) JSON=1; shift ;;
            --yes) yes_flag=1; shift ;;
            --confirm) confirm_flag=1; shift ;;
            --method) [[ $# -ge 2 ]] || die "Option $1 requires a value."; method="$2"; shift 2 ;;
            --method=*) method="${1#*=}"; shift ;;
            --delete-branch) delete_branch=1; shift ;;
            --auto) auto=1; shift ;;
            --subject) [[ $# -ge 2 ]] || die "Option $1 requires a value."; subject="$2"; shift 2 ;;
            --subject=*) subject="${1#*=}"; shift ;;
            --body) [[ $# -ge 2 ]] || die "Option $1 requires a value."; body="$2"; shift 2 ;;
            --body=*) body="${1#*=}"; shift ;;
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

    [[ -n "$number" ]] || die "github-pr merge requires a PR number."
    github_assert_positive_int "$number" 'Number'
    [[ -z "$repo" ]] || github_assert_repository "$repo" 'Repository'
    [[ -z "$hostname" ]] || github_assert_hostname "$hostname" 'Hostname'
    [[ -z "$account" ]] || github_assert_owner "$account" 'Account'

    local method_lc="${method,,}"
    case "$method_lc" in
        merge|squash|rebase) ;;
        *) die "Invalid --method '$method': expected merge, squash, or rebase." ;;
    esac
    [[ -z "$subject" ]] || github_assert_token_text "$subject" 'Subject' 0 0
    [[ -z "$body" ]] || github_assert_token_text "$body" 'Body' 0 1

    local -a gh_args=(pr merge "$number")
    [[ -z "$repo" ]] || gh_args+=(--repo "$repo")
    gh_args+=("--$method_lc")
    [[ "$delete_branch" == "1" ]] && gh_args+=(--delete-branch)
    [[ "$auto" == "1" ]] && gh_args+=(--auto)
    [[ -z "$subject" ]] || gh_args+=(--subject "$subject")
    [[ -z "$body" ]] || gh_args+=(--body "$body")

    local target="${repo:+$repo}#${number}"
    github_confirm_action "$target" "Merge GitHub pull request ($method_lc)" 1 "$yes_flag" "$confirm_flag"
    if ! should_process "Merge GitHub pull request ($target, method=$method_lc)"; then
        return 0
    fi

    github_invoke_cli "$account" "$hostname" '0' '0' "${gh_args[@]}"

    if [[ "${JSON:-0}" == "1" ]]; then
        require_cmd jq
        jq -n --argjson num "$number" --arg repo "$repo" --arg method "$method_lc" \
            --argjson autoMerge "$([[ "$auto" == "1" ]] && echo true || echo false)" \
            --argjson branchDeleted "$([[ "$delete_branch" == "1" ]] && echo true || echo false)" \
            --argjson merged "$([[ "$auto" == "1" ]] && echo false || echo true)" '
            def nz: if . == "" then null else . end;
            {number: $num, repository: ($repo | nz), method: $method, autoMerge: $autoMerge, branchDeleted: $branchDeleted, merged: $merged}'
    else
        printf 'Merged pull request %s (%s).\n' "$target" "$method_lc"
    fi
}

_github_pr_close() {
    local number='' comment='' delete_branch=0 repo='' account='' hostname=''
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_pr_usage; return 0 ;;
            --dry-run|--whatif) DRY_RUN=1; shift ;;
            --json) JSON=1; shift ;;
            --comment) [[ $# -ge 2 ]] || die "Option $1 requires a value."; comment="$2"; shift 2 ;;
            --comment=*) comment="${1#*=}"; shift ;;
            --delete-branch) delete_branch=1; shift ;;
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

    [[ -n "$number" ]] || die "github-pr close requires a PR number."
    github_assert_positive_int "$number" 'Number'
    [[ -z "$repo" ]] || github_assert_repository "$repo" 'Repository'
    [[ -z "$hostname" ]] || github_assert_hostname "$hostname" 'Hostname'
    [[ -z "$account" ]] || github_assert_owner "$account" 'Account'
    [[ -z "$comment" ]] || github_assert_token_text "$comment" 'Comment' 0 1

    local -a gh_args=(pr close "$number")
    [[ -z "$repo" ]] || gh_args+=(--repo "$repo")
    [[ -z "$comment" ]] || gh_args+=(--comment "$comment")
    [[ "$delete_branch" == "1" ]] && gh_args+=(--delete-branch)

    local target="${repo:+$repo}#${number}"
    if ! should_process "Close GitHub pull request ($target)"; then
        return 0
    fi

    github_invoke_cli "$account" "$hostname" '0' '0' "${gh_args[@]}"

    if [[ "${JSON:-0}" == "1" ]]; then
        require_cmd jq
        jq -n --argjson num "$number" --arg repo "$repo" \
            --argjson branchDeleted "$([[ "$delete_branch" == "1" ]] && echo true || echo false)" '
            def nz: if . == "" then null else . end;
            {number: $num, repository: ($repo | nz), state: "CLOSED", branchDeleted: $branchDeleted}'
    else
        printf 'Closed pull request %s.\n' "$target"
    fi
}

github_pr_main() {
    local sub="${1:-}"
    case "$sub" in
        -h|--help|'') _github_pr_usage; [[ -n "$sub" ]] ;;
        list) shift; _github_pr_list "$@" ;;
        view) shift; _github_pr_view "$@" ;;
        create) shift; _github_pr_create "$@" ;;
        edit) shift; _github_pr_edit "$@" ;;
        checks) shift; _github_pr_checks "$@" ;;
        merge) shift; _github_pr_merge "$@" ;;
        close) shift; _github_pr_close "$@" ;;
        *) die "Unknown subcommand: $sub (expected list, view, create, edit, checks, merge, or close)" ;;
    esac
}

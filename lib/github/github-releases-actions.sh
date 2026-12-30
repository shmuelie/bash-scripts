#!/usr/bin/env bash
# github-releases-actions.sh — release, workflow, and workflow-run commands
# ported from Shmuelie.GitHub (Get/New/Remove-GitHubRelease,
# Get/Start-GitHubWorkflow, Get/Restart-GitHubWorkflowRun).
#
# Source lib/common.sh and lib/github/github-common.sh first.
# shellcheck disable=SC2034  # DRY_RUN and JSON are consumed by lib/common.sh helpers.

if [[ -n "${_SHM_GITHUB_RELEASES_ACTIONS_SOURCED:-}" ]]; then
    return 0
fi
_SHM_GITHUB_RELEASES_ACTIONS_SOURCED=1

# --- github-release ---------------------------------------------------------

_github_release_usage() { cat <<'EOF'
Usage: github-release <list|view|create|delete> [options]

Manage GitHub releases via gh.

Subcommands:
  list    [--repo OWNER/REPO] [--exclude-drafts] [--exclude-prereleases]
          [--limit N] [--account LOGIN] [--hostname HOST] [--json]
  view    <tag> [--repo OWNER/REPO] [--account LOGIN] [--hostname HOST] [--json]
  create  <tag> [--target REF] [--title T] [--notes TEXT] [--generate-notes]
          [--draft] [--prerelease] [--verify-tag] [--asset PATH]...
          [--repo OWNER/REPO] [--account LOGIN] [--hostname HOST] [--dry-run] [--json]
  delete  <tag> [--cleanup-tag] [--repo OWNER/REPO]
          [--account LOGIN] [--hostname HOST] [--yes] [--confirm] [--dry-run] [--json]
EOF
}

_github_release_norm_jq() {
    cat <<'EOF'
def nz: if . == null or . == "" then null else . end;
def norm_rel($repo):
    {
        tagName: (.tagName // "" | tostring),
        name: (.name // "" | tostring),
        body: (if has("body") then (.body // "" | tostring) else null end),
        isDraft: (.isDraft // false),
        isPrerelease: (.isPrerelease // false),
        isLatest: (.isLatest // false),
        isImmutable: (.isImmutable // false),
        targetCommitish: (if has("targetCommitish") then ((.targetCommitish // "") | nz) else null end),
        url: (if has("url") then ((.url // "") | nz) else null end),
        assets: (.assets // []),
        repository: ($repo | nz),
        createdAt: .createdAt,
        publishedAt: .publishedAt
    };
EOF
}

_github_release_list() {
    local repo='' exclude_drafts=0 exclude_pre=0 limit=30 account='' hostname=''
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_release_usage; return 0 ;;
            --json) JSON=1; shift ;;
            --repo|-R) [[ $# -ge 2 ]] || die "Option $1 requires a value."; repo="$2"; shift 2 ;;
            --repo=*) repo="${1#*=}"; shift ;;
            --exclude-drafts) exclude_drafts=1; shift ;;
            --exclude-prereleases|--exclude-pre-releases) exclude_pre=1; shift ;;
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

    local -a gh_args=(release list)
    [[ -z "$repo" ]] || gh_args+=(--repo "$repo")
    [[ "$exclude_drafts" == "1" ]] && gh_args+=(--exclude-drafts)
    [[ "$exclude_pre" == "1" ]] && gh_args+=(--exclude-pre-releases)
    gh_args+=(--limit "$limit" --json 'tagName,name,isDraft,isPrerelease,isLatest,createdAt,publishedAt')

    github_invoke_cli "$account" "$hostname" '0' '0' "${gh_args[@]}"
    local normalized='[]'
    if [[ -n "${GH_LAST_STDOUT//[[:space:]]/}" ]]; then
        normalized="$(printf '%s' "$GH_LAST_STDOUT" | jq --arg repo "$repo" "$(_github_release_norm_jq) [.[] | norm_rel(\$repo)]")"
    fi

    if [[ "${JSON:-0}" == "1" ]]; then
        printf '%s\n' "$normalized"
    else
        printf '%s' "$normalized" | jq -r '.[] | [.tagName, (if .isDraft then "draft" elif .isPrerelease then "prerelease" elif .isLatest then "latest" else "release" end), .name] | @tsv' \
            | github_print_table $'TAG\tTYPE\tNAME'
    fi
}

_github_release_view() {
    local tag='' repo='' account='' hostname=''
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_release_usage; return 0 ;;
            --json) JSON=1; shift ;;
            --repo|-R) [[ $# -ge 2 ]] || die "Option $1 requires a value."; repo="$2"; shift 2 ;;
            --repo=*) repo="${1#*=}"; shift ;;
            --account) [[ $# -ge 2 ]] || die "Option $1 requires a value."; account="$2"; shift 2 ;;
            --account=*) account="${1#*=}"; shift ;;
            --hostname) [[ $# -ge 2 ]] || die "Option $1 requires a value."; hostname="$2"; shift 2 ;;
            --hostname=*) hostname="${1#*=}"; shift ;;
            -*) die "Unknown option: $1" ;;
            *)
                [[ -z "$tag" ]] || die "Unexpected extra argument: $1"
                tag="$1"; shift
                ;;
        esac
    done

    require_cmd jq
    [[ -n "$tag" ]] || die "github-release view requires a tag."
    github_assert_ref_name "$tag" 'Tag'
    [[ -z "$repo" ]] || github_assert_repository "$repo" 'Repository'

    local -a gh_args=(release view "$tag")
    [[ -z "$repo" ]] || gh_args+=(--repo "$repo")
    gh_args+=(--json 'tagName,name,body,isDraft,isPrerelease,isImmutable,url,createdAt,publishedAt,targetCommitish,assets')

    github_invoke_cli "$account" "$hostname" '0' '0' "${gh_args[@]}"
    local normalized='{}'
    if [[ -n "${GH_LAST_STDOUT//[[:space:]]/}" ]]; then
        normalized="$(printf '%s' "$GH_LAST_STDOUT" | jq --arg repo "$repo" "$(_github_release_norm_jq) norm_rel(\$repo)")"
    fi

    if [[ "${JSON:-0}" == "1" ]]; then
        printf '%s\n' "$normalized"
    else
        printf '%s' "$normalized" | jq -r '[.tagName, .name, (.url // "")] | @tsv' \
            | github_print_table $'TAG\tNAME\tURL'
    fi
}

_github_release_create() {
    local tag='' target='' title='' has_title=0 notes='' has_notes=0
    local generate_notes=0 draft=0 prerelease=0 verify_tag=0 repo='' account='' hostname=''
    local -a assets=()
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_release_usage; return 0 ;;
            --dry-run|--whatif) DRY_RUN=1; shift ;;
            --json) JSON=1; shift ;;
            --target) [[ $# -ge 2 ]] || die "Option $1 requires a value."; target="$2"; shift 2 ;;
            --target=*) target="${1#*=}"; shift ;;
            --title) [[ $# -ge 2 ]] || die "Option $1 requires a value."; title="$2"; has_title=1; shift 2 ;;
            --title=*) title="${1#*=}"; has_title=1; shift ;;
            --notes) [[ $# -ge 2 ]] || die "Option $1 requires a value."; notes="$2"; has_notes=1; shift 2 ;;
            --notes=*) notes="${1#*=}"; has_notes=1; shift ;;
            --generate-notes) generate_notes=1; shift ;;
            --draft) draft=1; shift ;;
            --prerelease) prerelease=1; shift ;;
            --verify-tag) verify_tag=1; shift ;;
            --asset) [[ $# -ge 2 ]] || die "Option $1 requires a value."; assets+=("$2"); shift 2 ;;
            --asset=*) assets+=("${1#*=}"); shift ;;
            --repo|-R) [[ $# -ge 2 ]] || die "Option $1 requires a value."; repo="$2"; shift 2 ;;
            --repo=*) repo="${1#*=}"; shift ;;
            --account) [[ $# -ge 2 ]] || die "Option $1 requires a value."; account="$2"; shift 2 ;;
            --account=*) account="${1#*=}"; shift ;;
            --hostname) [[ $# -ge 2 ]] || die "Option $1 requires a value."; hostname="$2"; shift 2 ;;
            --hostname=*) hostname="${1#*=}"; shift ;;
            -*) die "Unknown option: $1" ;;
            *)
                [[ -z "$tag" ]] || die "Unexpected extra argument: $1"
                tag="$1"; shift
                ;;
        esac
    done

    [[ -n "$tag" ]] || die "github-release create requires a tag."
    github_assert_ref_name "$tag" 'Tag'
    [[ -z "$target" ]] || github_assert_ref_name "$target" 'Target'
    [[ -z "$repo" ]] || github_assert_repository "$repo" 'Repository'
    [[ -z "$hostname" ]] || github_assert_hostname "$hostname" 'Hostname'
    [[ -z "$account" ]] || github_assert_owner "$account" 'Account'

    local -a gh_args=(release create "$tag")
    [[ -z "$repo" ]] || gh_args+=(--repo "$repo")
    [[ -z "$target" ]] || gh_args+=(--target "$target")
    if [[ "$has_title" == "1" ]]; then
        github_assert_token_text "$title" 'Title' 0 0
        gh_args+=(--title "$title")
    fi
    if [[ "$has_notes" == "1" ]]; then
        [[ -z "$notes" ]] || github_assert_token_text "$notes" 'Notes' 0 1
        gh_args+=(--notes "$notes")
    fi
    [[ "$generate_notes" == "1" ]] && gh_args+=(--generate-notes)
    [[ "$draft" == "1" ]] && gh_args+=(--draft)
    [[ "$prerelease" == "1" ]] && gh_args+=(--prerelease)
    [[ "$verify_tag" == "1" ]] && gh_args+=(--verify-tag)

    local -a resolved_assets=()
    local asset_path full_path
    for asset_path in "${assets[@]+"${assets[@]}"}"; do
        if [[ -z "${asset_path//[[:space:]]/}" || ! -f "$asset_path" ]]; then
            die "Release asset file not found: '$asset_path'."
        fi
        full_path="$(readlink -f -- "$asset_path")" || die "Cannot resolve asset path: '$asset_path'."
        resolved_assets+=("$full_path")
        gh_args+=("$full_path")
    done

    local desc="${repo:+$repo@}$tag"
    if ! should_process "Create GitHub release ($desc)"; then
        return 0
    fi

    github_invoke_cli "$account" "$hostname" '0' '0' "${gh_args[@]}"
    local url
    url="${GH_LAST_STDOUT#"${GH_LAST_STDOUT%%[![:space:]]*}"}"
    url="${url%"${url##*[![:space:]]}"}"

    if [[ "${JSON:-0}" == "1" ]]; then
        require_cmd jq
        local assets_json='[]'
        if [[ ${#resolved_assets[@]} -gt 0 ]]; then
            assets_json="$(printf '%s\0' "${resolved_assets[@]}" | jq -Rs 'split("\u0000")[:-1]')"
        fi
        jq -n --arg tag "$tag" --arg name "${title:-$tag}" --arg url "$url" --arg repo "$repo" \
            --argjson isDraft "$([[ "$draft" == "1" ]] && echo true || echo false)" \
            --argjson isPre "$([[ "$prerelease" == "1" ]] && echo true || echo false)" \
            --argjson assets "$assets_json" '
            def nz: if . == "" then null else . end;
            {tagName: $tag, name: $name, isDraft: $isDraft, isPrerelease: $isPre, url: $url, assets: $assets, repository: ($repo | nz)}'
    else
        printf '%s\n' "$url"
    fi
}

_github_release_delete() {
    local tag='' cleanup_tag=0 repo='' account='' hostname='' yes_flag=0 confirm_flag=0
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_release_usage; return 0 ;;
            --dry-run|--whatif) DRY_RUN=1; shift ;;
            --json) JSON=1; shift ;;
            --yes) yes_flag=1; shift ;;
            --confirm) confirm_flag=1; shift ;;
            --cleanup-tag) cleanup_tag=1; shift ;;
            --repo|-R) [[ $# -ge 2 ]] || die "Option $1 requires a value."; repo="$2"; shift 2 ;;
            --repo=*) repo="${1#*=}"; shift ;;
            --account) [[ $# -ge 2 ]] || die "Option $1 requires a value."; account="$2"; shift 2 ;;
            --account=*) account="${1#*=}"; shift ;;
            --hostname) [[ $# -ge 2 ]] || die "Option $1 requires a value."; hostname="$2"; shift 2 ;;
            --hostname=*) hostname="${1#*=}"; shift ;;
            -*) die "Unknown option: $1" ;;
            *)
                [[ -z "$tag" ]] || die "Unexpected extra argument: $1"
                tag="$1"; shift
                ;;
        esac
    done

    [[ -n "$tag" ]] || die "github-release delete requires a tag."
    github_assert_ref_name "$tag" 'Tag'
    [[ -z "$repo" ]] || github_assert_repository "$repo" 'Repository'
    [[ -z "$hostname" ]] || github_assert_hostname "$hostname" 'Hostname'
    [[ -z "$account" ]] || github_assert_owner "$account" 'Account'

    local -a gh_args=(release delete "$tag" --yes)
    [[ "$cleanup_tag" == "1" ]] && gh_args+=(--cleanup-tag)
    [[ -z "$repo" ]] || gh_args+=(--repo "$repo")

    local desc="${repo:+$repo@}$tag"
    github_confirm_action "$desc" "Delete GitHub release" 1 "$yes_flag" "$confirm_flag"
    if ! should_process "Delete GitHub release ($desc)"; then
        return 0
    fi

    github_invoke_cli "$account" "$hostname" '0' '0' "${gh_args[@]}"

    if [[ "${JSON:-0}" == "1" ]]; then
        require_cmd jq
        jq -n --arg tag "$tag" --arg repo "$repo" \
            --argjson tagDeleted "$([[ "$cleanup_tag" == "1" ]] && echo true || echo false)" '
            def nz: if . == "" then null else . end;
            {tagName: $tag, repository: ($repo | nz), tagDeleted: $tagDeleted, deleted: true}'
    else
        printf 'Deleted release %s.\n' "$desc"
    fi
}

github_release_main() {
    local sub="${1:-}"
    case "$sub" in
        -h|--help|'') _github_release_usage; [[ -n "$sub" ]] ;;
        list) shift; _github_release_list "$@" ;;
        view) shift; _github_release_view "$@" ;;
        create) shift; _github_release_create "$@" ;;
        delete) shift; _github_release_delete "$@" ;;
        *) die "Unknown subcommand: $sub (expected list, view, create, or delete)" ;;
    esac
}

# --- github-workflow --------------------------------------------------------

_github_workflow_usage() { cat <<'EOF'
Usage: github-workflow <list|run> [options]

List and dispatch GitHub Actions workflows via gh.

Subcommands:
  list  [--all] [--repo OWNER/REPO] [--account LOGIN] [--hostname HOST] [--json]
  run   <workflow> [--ref REF] [--field KEY=VALUE]...
        [--repo OWNER/REPO] [--account LOGIN] [--hostname HOST] [--dry-run] [--json]
EOF
}

_github_workflow_list() {
    local all=0 repo='' account='' hostname=''
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_workflow_usage; return 0 ;;
            --json) JSON=1; shift ;;
            --all) all=1; shift ;;
            --repo|-R) [[ $# -ge 2 ]] || die "Option $1 requires a value."; repo="$2"; shift 2 ;;
            --repo=*) repo="${1#*=}"; shift ;;
            --account) [[ $# -ge 2 ]] || die "Option $1 requires a value."; account="$2"; shift 2 ;;
            --account=*) account="${1#*=}"; shift ;;
            --hostname) [[ $# -ge 2 ]] || die "Option $1 requires a value."; hostname="$2"; shift 2 ;;
            --hostname=*) hostname="${1#*=}"; shift ;;
            *) die "Unknown option or argument: $1" ;;
        esac
    done

    require_cmd jq
    [[ -z "$repo" ]] || github_assert_repository "$repo" 'Repository'

    local -a gh_args=(workflow list)
    [[ -z "$repo" ]] || gh_args+=(--repo "$repo")
    [[ "$all" == "1" ]] && gh_args+=(--all)
    gh_args+=(--json 'id,name,path,state')

    github_invoke_cli "$account" "$hostname" '0' '0' "${gh_args[@]}"
    local normalized='[]'
    if [[ -n "${GH_LAST_STDOUT//[[:space:]]/}" ]]; then
        normalized="$(printf '%s' "$GH_LAST_STDOUT" | jq --arg repo "$repo" '
            def nz: if . == null or . == "" then null else . end;
            [.[] | {
                id: (.id // 0),
                name: (.name // "" | tostring),
                path: (.path // "" | tostring),
                state: (.state // "" | tostring),
                repository: ($repo | nz)
            }]
        ')"
    fi

    if [[ "${JSON:-0}" == "1" ]]; then
        printf '%s\n' "$normalized"
    else
        printf '%s' "$normalized" | jq -r '.[] | [(.id | tostring), .state, .name, .path] | @tsv' \
            | github_print_table $'ID\tSTATE\tNAME\tPATH'
    fi
}

_github_workflow_run() {
    local workflow='' ref='' repo='' account='' hostname=''
    local -A fields=()
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_workflow_usage; return 0 ;;
            --dry-run|--whatif) DRY_RUN=1; shift ;;
            --json) JSON=1; shift ;;
            --ref) [[ $# -ge 2 ]] || die "Option $1 requires a value."; ref="$2"; shift 2 ;;
            --ref=*) ref="${1#*=}"; shift ;;
            --field|-f)
                [[ $# -ge 2 ]] || die "Option $1 requires a value."
                local pair="$2" k v
                [[ "$pair" == *=* ]] || die "Invalid --field '$pair': expected KEY=VALUE."
                k="${pair%%=*}"; v="${pair#*=}"
                github_assert_token_text "$k" 'Field' 1 0
                fields["$k"]="$v"
                shift 2
                ;;
            --field=*)
                local pair="${1#*=}" k v
                [[ "$pair" == *=* ]] || die "Invalid --field '$pair': expected KEY=VALUE."
                k="${pair%%=*}"; v="${pair#*=}"
                github_assert_token_text "$k" 'Field' 1 0
                fields["$k"]="$v"
                shift
                ;;
            --repo|-R) [[ $# -ge 2 ]] || die "Option $1 requires a value."; repo="$2"; shift 2 ;;
            --repo=*) repo="${1#*=}"; shift ;;
            --account) [[ $# -ge 2 ]] || die "Option $1 requires a value."; account="$2"; shift 2 ;;
            --account=*) account="${1#*=}"; shift ;;
            --hostname) [[ $# -ge 2 ]] || die "Option $1 requires a value."; hostname="$2"; shift 2 ;;
            --hostname=*) hostname="${1#*=}"; shift ;;
            -*) die "Unknown option: $1" ;;
            *)
                [[ -z "$workflow" ]] || die "Unexpected extra argument: $1"
                workflow="$1"; shift
                ;;
        esac
    done

    [[ -n "$workflow" ]] || die "github-workflow run requires a workflow name, path, or ID."
    github_assert_token_text "$workflow" 'Workflow' 1 0
    [[ -z "$ref" ]] || github_assert_ref_name "$ref" 'Ref'
    [[ -z "$repo" ]] || github_assert_repository "$repo" 'Repository'
    [[ -z "$hostname" ]] || github_assert_hostname "$hostname" 'Hostname'
    [[ -z "$account" ]] || github_assert_owner "$account" 'Account'

    local -a gh_args=(workflow run "$workflow")
    [[ -z "$repo" ]] || gh_args+=(--repo "$repo")
    [[ -z "$ref" ]] || gh_args+=(--ref "$ref")

    if [[ ${#fields[@]} -gt 0 ]]; then
        local -a sorted_keys=()
        mapfile -t sorted_keys < <(printf '%s\n' "${!fields[@]}" | LC_ALL=C sort)
        local key
        for key in "${sorted_keys[@]}"; do
            gh_args+=(-f "${key}=${fields[$key]}")
        done
    fi

    local desc="${repo:+$repo ($workflow)}"
    desc="${desc:-$workflow}"
    if ! should_process "Trigger GitHub Actions workflow ($desc)"; then
        return 0
    fi

    github_invoke_cli "$account" "$hostname" '0' '0' "${gh_args[@]}"

    if [[ "${JSON:-0}" == "1" ]]; then
        require_cmd jq
        jq -n --arg workflow "$workflow" --arg ref "$ref" --arg repo "$repo" '
            def nz: if . == "" then null else . end;
            {workflow: $workflow, ref: ($ref | nz), repository: ($repo | nz), dispatched: true}'
    else
        printf 'Triggered workflow %s.\n' "$desc"
    fi
}

github_workflow_main() {
    local sub="${1:-}"
    case "$sub" in
        -h|--help|'') _github_workflow_usage; [[ -n "$sub" ]] ;;
        list) shift; _github_workflow_list "$@" ;;
        run) shift; _github_workflow_run "$@" ;;
        *) die "Unknown subcommand: $sub (expected list or run)" ;;
    esac
}

# --- github-run -------------------------------------------------------------

_github_run_usage() { cat <<'EOF'
Usage: github-run <list|view|rerun> [options]

Inspect and rerun GitHub Actions workflow runs via gh.

Subcommands:
  list   [--workflow W] [--branch REF] [--status STATUS] [--event EVENT]
         [--limit N] [--repo OWNER/REPO] [--account LOGIN] [--hostname HOST] [--json]
  view   <run-id> [--repo OWNER/REPO] [--account LOGIN] [--hostname HOST] [--json]
  rerun  <run-id> [--failed-only] [--debug] [--repo OWNER/REPO]
         [--account LOGIN] [--hostname HOST] [--dry-run] [--json]
EOF
}

_github_run_norm_jq() {
    cat <<'EOF'
def nz: if . == null or . == "" then null else . end;
def norm_run($repo):
    {
        databaseId: (.databaseId // 0),
        displayTitle: (.displayTitle // "" | tostring),
        workflowName: (.workflowName // "" | tostring),
        status: (.status // "" | tostring),
        conclusion: (.conclusion // "" | tostring),
        event: (.event // "" | tostring),
        headBranch: (.headBranch // "" | tostring),
        headSha: (.headSha // "" | tostring),
        url: (.url // "" | tostring),
        jobs: (.jobs // []),
        repository: ($repo | nz),
        createdAt: .createdAt,
        updatedAt: .updatedAt
    };
EOF
}

_github_run_list() {
    local workflow='' branch='' status_filter='' event='' limit=20 repo='' account='' hostname=''
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_run_usage; return 0 ;;
            --json) JSON=1; shift ;;
            --workflow) [[ $# -ge 2 ]] || die "Option $1 requires a value."; workflow="$2"; shift 2 ;;
            --workflow=*) workflow="${1#*=}"; shift ;;
            --branch) [[ $# -ge 2 ]] || die "Option $1 requires a value."; branch="$2"; shift 2 ;;
            --branch=*) branch="${1#*=}"; shift ;;
            --status) [[ $# -ge 2 ]] || die "Option $1 requires a value."; status_filter="$2"; shift 2 ;;
            --status=*) status_filter="${1#*=}"; shift ;;
            --event) [[ $# -ge 2 ]] || die "Option $1 requires a value."; event="$2"; shift 2 ;;
            --event=*) event="${1#*=}"; shift ;;
            --limit) [[ $# -ge 2 ]] || die "Option $1 requires a value."; limit="$2"; shift 2 ;;
            --limit=*) limit="${1#*=}"; shift ;;
            --repo|-R) [[ $# -ge 2 ]] || die "Option $1 requires a value."; repo="$2"; shift 2 ;;
            --repo=*) repo="${1#*=}"; shift ;;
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
    [[ -z "$workflow" ]] || github_assert_token_text "$workflow" 'Workflow' 1 0
    [[ -z "$branch" ]] || github_assert_ref_name "$branch" 'Branch'
    [[ -z "$event" ]] || github_assert_token_text "$event" 'Event' 1 0
    if [[ -n "$status_filter" ]]; then
        case "$status_filter" in
            queued|completed|in_progress|requested|waiting|pending|action_required|cancelled|failure|neutral|skipped|stale|startup_failure|success|timed_out) ;;
            *) die "Invalid --status '$status_filter'." ;;
        esac
    fi

    local -a gh_args=(run list)
    [[ -z "$repo" ]] || gh_args+=(--repo "$repo")
    [[ -z "$workflow" ]] || gh_args+=(--workflow "$workflow")
    [[ -z "$branch" ]] || gh_args+=(--branch "$branch")
    [[ -z "$status_filter" ]] || gh_args+=(--status "$status_filter")
    [[ -z "$event" ]] || gh_args+=(--event "$event")
    gh_args+=(--limit "$limit" --json 'databaseId,displayTitle,workflowName,status,conclusion,event,headBranch,headSha,url,createdAt,updatedAt')

    github_invoke_cli "$account" "$hostname" '0' '0' "${gh_args[@]}"
    local normalized='[]'
    if [[ -n "${GH_LAST_STDOUT//[[:space:]]/}" ]]; then
        normalized="$(printf '%s' "$GH_LAST_STDOUT" | jq --arg repo "$repo" "$(_github_run_norm_jq) [.[] | norm_run(\$repo)]")"
    fi

    if [[ "${JSON:-0}" == "1" ]]; then
        printf '%s\n' "$normalized"
    else
        printf '%s' "$normalized" | jq -r '.[] | [(.databaseId | tostring), .status, .conclusion, .workflowName, .headBranch, .displayTitle] | @tsv' \
            | github_print_table $'ID\tSTATUS\tCONCLUSION\tWORKFLOW\tBRANCH\tTITLE'
    fi
}

_github_run_view() {
    local run_id='' repo='' account='' hostname=''
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_run_usage; return 0 ;;
            --json) JSON=1; shift ;;
            --repo|-R) [[ $# -ge 2 ]] || die "Option $1 requires a value."; repo="$2"; shift 2 ;;
            --repo=*) repo="${1#*=}"; shift ;;
            --account) [[ $# -ge 2 ]] || die "Option $1 requires a value."; account="$2"; shift 2 ;;
            --account=*) account="${1#*=}"; shift ;;
            --hostname) [[ $# -ge 2 ]] || die "Option $1 requires a value."; hostname="$2"; shift 2 ;;
            --hostname=*) hostname="${1#*=}"; shift ;;
            -*) die "Unknown option: $1" ;;
            *)
                [[ -z "$run_id" ]] || die "Unexpected extra argument: $1"
                run_id="$1"; shift
                ;;
        esac
    done

    require_cmd jq
    [[ -n "$run_id" ]] || die "github-run view requires a workflow run ID."
    github_assert_positive_int "$run_id" 'RunId'
    [[ -z "$repo" ]] || github_assert_repository "$repo" 'Repository'

    local -a gh_args=(run view "$run_id")
    [[ -z "$repo" ]] || gh_args+=(--repo "$repo")
    gh_args+=(--json 'databaseId,displayTitle,workflowName,status,conclusion,event,headBranch,headSha,url,createdAt,updatedAt,jobs')

    github_invoke_cli "$account" "$hostname" '0' '0' "${gh_args[@]}"
    local normalized='{}'
    if [[ -n "${GH_LAST_STDOUT//[[:space:]]/}" ]]; then
        normalized="$(printf '%s' "$GH_LAST_STDOUT" | jq --arg repo "$repo" "$(_github_run_norm_jq) norm_run(\$repo)")"
    fi

    if [[ "${JSON:-0}" == "1" ]]; then
        printf '%s\n' "$normalized"
    else
        printf '%s' "$normalized" | jq -r '[(.databaseId | tostring), .status, .conclusion, .workflowName, .url] | @tsv' \
            | github_print_table $'ID\tSTATUS\tCONCLUSION\tWORKFLOW\tURL'
    fi
}

_github_run_rerun() {
    local run_id='' failed_only=0 debug_log=0 repo='' account='' hostname=''
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) _github_run_usage; return 0 ;;
            --dry-run|--whatif) DRY_RUN=1; shift ;;
            --json) JSON=1; shift ;;
            --failed-only|--failed) failed_only=1; shift ;;
            --debug) debug_log=1; shift ;;
            --repo|-R) [[ $# -ge 2 ]] || die "Option $1 requires a value."; repo="$2"; shift 2 ;;
            --repo=*) repo="${1#*=}"; shift ;;
            --account) [[ $# -ge 2 ]] || die "Option $1 requires a value."; account="$2"; shift 2 ;;
            --account=*) account="${1#*=}"; shift ;;
            --hostname) [[ $# -ge 2 ]] || die "Option $1 requires a value."; hostname="$2"; shift 2 ;;
            --hostname=*) hostname="${1#*=}"; shift ;;
            -*) die "Unknown option: $1" ;;
            *)
                [[ -z "$run_id" ]] || die "Unexpected extra argument: $1"
                run_id="$1"; shift
                ;;
        esac
    done

    [[ -n "$run_id" ]] || die "github-run rerun requires a workflow run ID."
    github_assert_positive_int "$run_id" 'RunId'
    [[ -z "$repo" ]] || github_assert_repository "$repo" 'Repository'
    [[ -z "$hostname" ]] || github_assert_hostname "$hostname" 'Hostname'
    [[ -z "$account" ]] || github_assert_owner "$account" 'Account'

    local -a gh_args=(run rerun "$run_id")
    [[ -z "$repo" ]] || gh_args+=(--repo "$repo")
    [[ "$failed_only" == "1" ]] && gh_args+=(--failed)
    [[ "$debug_log" == "1" ]] && gh_args+=(--debug)

    local desc="${repo:+$repo }run #$run_id"
    if ! should_process "Rerun GitHub Actions workflow ($desc)"; then
        return 0
    fi

    github_invoke_cli "$account" "$hostname" '0' '0' "${gh_args[@]}"

    if [[ "${JSON:-0}" == "1" ]]; then
        require_cmd jq
        jq -n --argjson runId "$run_id" --arg repo "$repo" \
            --argjson failedOnly "$([[ "$failed_only" == "1" ]] && echo true || echo false)" \
            --argjson debugLogging "$([[ "$debug_log" == "1" ]] && echo true || echo false)" '
            def nz: if . == "" then null else . end;
            {runId: $runId, repository: ($repo | nz), failedOnly: $failedOnly, debugLogging: $debugLogging, requested: true}'
    else
        printf 'Requested rerun of %s.\n' "$desc"
    fi
}

github_run_main() {
    local sub="${1:-}"
    case "$sub" in
        -h|--help|'') _github_run_usage; [[ -n "$sub" ]] ;;
        list) shift; _github_run_list "$@" ;;
        view) shift; _github_run_view "$@" ;;
        rerun) shift; _github_run_rerun "$@" ;;
        *) die "Unknown subcommand: $sub (expected list, view, or rerun)" ;;
    esac
}

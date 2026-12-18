#!/usr/bin/env bash
# local-repository.sh — local repository discovery and navigation helpers.
# Ported from Shmuelie.Git Set-Repository / LocalRepositoryHelpers.
# Source common.sh, git-common.sh, and git-ports.sh first.
# shellcheck disable=SC2034 # Shared flags are consumed by sourced command helpers.

if [[ -n "${_SHM_GIT_LOCAL_REPO_SOURCED:-}" ]]; then
    return 0
fi
_SHM_GIT_LOCAL_REPO_SOURCED=1

_git_local_repo_git() {
    local dir="$1"
    shift
    env -u GIT_DIR -u GIT_WORK_TREE -u GIT_COMMON_DIR -u GIT_INDEX_FILE \
        -u GIT_OBJECT_DIRECTORY -u GIT_ALTERNATE_OBJECT_DIRECTORIES \
        -u GIT_NAMESPACE -u GIT_CEILING_DIRECTORIES \
        -u GIT_DISCOVERY_ACROSS_FILESYSTEM \
        GIT_OPTIONAL_LOCKS=0 GIT_NO_LAZY_FETCH=1 \
        git -C "$dir" "$@"
}

git_local_repo_validate_segment() {
    local seg="$1"
    [[ -n "$seg" && "$seg" != '.' && "$seg" != '..' &&
        "$seg" != */* && "$seg" != *\\* ]]
}

# git_local_repo_directories ROOT [ORG] — emit ORG<FS>NAME<FS>PATH for direct
# non-symlink subdirectories under ROOT/<org>/<repo>, skipping .git.
git_local_repo_directories() {
    local root="$1" org_filter="${2:-}" owner_path owner_name repo_path repo_name
    local -a owners=() repos=()
    shopt -s dotglob nullglob
    owners=("$root"/*)
    shopt -u dotglob nullglob
    for owner_path in "${owners[@]}"; do
        [[ -d "$owner_path" && ! -L "$owner_path" ]] || continue
        owner_name="${owner_path##*/}"
        [[ "$owner_name" != '.git' ]] || continue
        [[ -z "$org_filter" || "$owner_name" == "$org_filter" ]] || continue
        shopt -s dotglob nullglob
        repos=("$owner_path"/*)
        shopt -u dotglob nullglob
        for repo_path in "${repos[@]}"; do
            [[ -d "$repo_path" && ! -L "$repo_path" ]] || continue
            repo_name="${repo_path##*/}"
            [[ "$repo_name" != '.git' ]] || continue
            printf '%s%s%s%s%s\n' "$owner_name" "$SHM_FS" "$repo_name" "$SHM_FS" "$repo_path"
        done
    done
}

# git_local_repo_working_trees CONTAINER — emit PATH<FS>BRANCH for every valid
# Git working-tree root at or below CONTAINER. Detached trees emit an empty branch.
git_local_repo_working_trees() {
    local container="$1"
    local -a stack=("$container") children=()
    local dir dotgit inside head_ref head_rc branch child
    while ((${#stack[@]} > 0)); do
        dir="${stack[-1]}"
        unset 'stack[-1]'
        dotgit="$dir/.git"
        if [[ -d "$dotgit" || -f "$dotgit" || -L "$dotgit" ]]; then
            # Require actual working-tree root (empty --show-prefix), not a
            # subdirectory matched through an enclosing repository or broken marker.
            inside="$(_git_local_repo_git "$dir" rev-parse --is-inside-work-tree --show-prefix 2>/dev/null && printf 'x')" || inside=''
            if [[ "$inside" == $'true\n\nx' ]]; then
                head_rc=0
                head_ref="$(_git_local_repo_git "$dir" symbolic-ref --quiet HEAD 2>/dev/null)" || head_rc=$?
                if [[ "$head_rc" == 0 || "$head_rc" == 1 ]]; then
                    branch=''
                    if [[ "$head_rc" == 0 && "$head_ref" == refs/heads/* ]]; then
                        branch="${head_ref#refs/heads/}"
                    fi
                    printf '%s%s%s\n' "$dir" "$SHM_FS" "$branch"
                fi
            fi
            # A working tree (even an invalid one) is a discovery boundary.
            continue
        fi
        # A bare repository is not a working tree or a branch-folder container.
        if [[ -f "$dir/HEAD" && -d "$dir/objects" ]]; then
            continue
        fi
        shopt -s dotglob nullglob
        children=("$dir"/*)
        shopt -u dotglob nullglob
        for child in "${children[@]}"; do
            [[ -d "$child" && ! -L "$child" ]] || continue
            stack+=("$child")
        done
    done
}

# git_local_repo_default_working_tree — read PATH<FS>BRANCH rows from stdin and
# emit the preferred default working tree when all trees belong to one Git
# repository: prefer origin/HEAD branch worktree(s), then the primary worktree,
# otherwise emit all input rows so callers fail closed as ambiguous.
git_local_repo_default_working_tree() {
    local -a paths=() branches=() registered=() matches=()
    local p b first_path wt_out token wt_path primary_path='' norm_p found r
    local head_ref head_rc default_branch i

    while IFS="$SHM_FS" read -r p b; do
        [[ -n "$p" ]] || continue
        paths+=("$p")
        branches+=("$b")
    done
    ((${#paths[@]} > 0)) || return 0

    _emit_all() {
        for ((i = 0; i < ${#paths[@]}; i++)); do
            printf '%s%s%s\n' "${paths[i]}" "$SHM_FS" "${branches[i]}"
        done
    }

    first_path="${paths[0]}"
    if ! wt_out="$(_git_local_repo_git "$first_path" worktree list --porcelain -z 2>/dev/null | tr '\0' '\n')"; then
        _emit_all
        unset -f _emit_all
        return 0
    fi

    while IFS= read -r token; do
        if [[ "$token" == 'worktree '* ]]; then
            wt_path="${token#worktree }"
            norm_p="$(_shm_fullpath "$wt_path")"
            [[ -n "$primary_path" ]] || primary_path="$norm_p"
            registered+=("$norm_p")
        fi
    done <<< "$wt_out"

    if [[ -z "$primary_path" ]]; then
        _emit_all
        unset -f _emit_all
        return 0
    fi

    # Every discovered tree under the container must belong to the same Git repo.
    for p in "${paths[@]}"; do
        norm_p="$(_shm_fullpath "$p")"
        found=0
        for r in "${registered[@]}"; do
            if [[ "$norm_p" == "$r" ]]; then
                found=1
                break
            fi
        done
        if [[ "$found" == 0 ]]; then
            _emit_all
            unset -f _emit_all
            return 0
        fi
    done

    head_rc=0
    head_ref="$(_git_local_repo_git "$first_path" symbolic-ref --quiet refs/remotes/origin/HEAD 2>/dev/null)" || head_rc=$?
    if [[ "$head_rc" != 0 && "$head_rc" != 1 ]]; then
        _emit_all
        unset -f _emit_all
        return 0
    fi

    if [[ "$head_rc" == 0 && "$head_ref" == refs/remotes/origin/* ]]; then
        default_branch="${head_ref#refs/remotes/origin/}"
        matches=()
        for ((i = 0; i < ${#paths[@]}; i++)); do
            if [[ -n "${branches[i]}" && "${branches[i]}" == "$default_branch" ]]; then
                matches+=("$i")
            fi
        done
        if ((${#matches[@]} > 0)); then
            for i in "${matches[@]}"; do
                printf '%s%s%s\n' "${paths[i]}" "$SHM_FS" "${branches[i]}"
            done
            unset -f _emit_all
            return 0
        fi
    fi

    matches=()
    for ((i = 0; i < ${#paths[@]}; i++)); do
        if [[ "$(_shm_fullpath "${paths[i]}")" == "$primary_path" ]]; then
            matches+=("$i")
        fi
    done
    if ((${#matches[@]} == 1)); then
        i="${matches[0]}"
        printf '%s%s%s\n' "${paths[i]}" "$SHM_FS" "${branches[i]}"
        unset -f _emit_all
        return 0
    fi

    _emit_all
    unset -f _emit_all
}

git_repo_switch_usage() {
    cat <<'EOF'
Usage: git-repo-switch [options] <name>
       git-repo-switch [options] <org>/<name>

Resolve an existing local repository's working tree under <root>/<org>/<repo>
and print its path (use with: cd "$(git-repo-switch ...)").

A sole valid working tree is selected automatically. With multiple trees from
one Git repository, prefers the locally known default branch worktree
(origin/HEAD), then the primary worktree. Ambiguous repository names or targets
fail without emitting a path; specify --org, --branch, or --worktree. All
discovery is local and read-only.

Options:
  --org <name>        Literal organization directory name (cannot combine with org/name).
  --root <dir>        Existing repository root (overrides $SOURCE_REPOS).
  --branch <name>     Exact checked-out local branch name (cannot combine with --worktree).
  --worktree <path>   Exact working-tree root, absolute or relative to <root>/<org>/<repo>.
  --confirm           Ask before emitting the resolved target path.
  --dry-run, --whatif Preview navigation without printing a target path.
  -v, --verbose       Verbose output.
  -h, --help          Show this help.
EOF
}

git_repo_switch() {
    local name='' org='' root='' root_set=0 branch='' branch_set=0 worktree='' worktree_set=0
    local GIT_CONFIRM=0 ended=0
    while [[ $# -gt 0 ]]; do
        if [[ "$ended" == 0 ]]; then
            case "$1" in
                -h|--help) git_repo_switch_usage; return 0 ;;
                --org) git_option_value "$@"; org="$2"; shift 2; continue ;;
                --root)
                    [[ $# -ge 2 ]] || die "Option '$1' requires a value."
                    root="$2"; root_set=1; shift 2; continue ;;
                --branch) git_option_value "$@"; branch="$2"; branch_set=1; shift 2; continue ;;
                --worktree) git_option_value "$@"; worktree="$2"; worktree_set=1; shift 2; continue ;;
                --confirm) GIT_CONFIRM=1; shift; continue ;;
                --dry-run|--whatif) DRY_RUN=1; shift; continue ;;
                -v|--verbose) VERBOSE=1; shift; continue ;;
                --) ended=1; shift; continue ;;
                -*) die "Unknown option: $1" ;;
            esac
        fi
        [[ -z "$name" ]] || die "Unexpected argument: $1"
        name="$1"
        shift
    done

    [[ -n "$name" ]] || { git_repo_switch_usage >&2; die 'Repository name is required.'; }
    [[ "$branch_set$worktree_set" != 11 ]] || die 'Specify either --branch or --worktree, not both.'

    if [[ "$name" == */* ]]; then
        local left="${name%%/*}" right="${name#*/}"
        if [[ -n "$org" || "$right" == */* ]]; then
            die 'Use either org/name or <name> with --org, not both.'
        fi
        org="$left"
        name="$right"
    fi

    if ! git_local_repo_validate_segment "$name"; then
        die 'Repository and organization names must be literal directory names, not paths.'
    fi
    if [[ -n "$org" ]] && ! git_local_repo_validate_segment "$org"; then
        die 'Repository and organization names must be literal directory names, not paths.'
    fi

    local repos_root
    if [[ "$root_set" == 1 ]]; then
        repos_root="$root"
    else
        repos_root="${SOURCE_REPOS:-}"
    fi
    [[ -n "$repos_root" ]] || die 'No repository root specified. Pass --root or set SOURCE_REPOS.'
    [[ -d "$repos_root" ]] || die "Repository root must be an existing directory: '$repos_root'."

    local resolved_root
    resolved_root="$(cd -- "$repos_root" && pwd -P)" || die "Repository root must be an existing directory: '$repos_root'."

    require_cmd git

    local -a matched_orgs=() matched_paths=()
    local row_org row_name row_path
    while IFS="$SHM_FS" read -r row_org row_name row_path; do
        [[ "$row_name" == "$name" ]] || continue
        matched_orgs+=("$row_org")
        matched_paths+=("$row_path")
    done < <(git_local_repo_directories "$resolved_root" "$org")

    if ((${#matched_paths[@]} == 0)); then
        die "Repository '$name' was not found under '$repos_root' (organization '$org')."
    fi
    if ((${#matched_paths[@]} > 1)); then
        local -a qualified=()
        local i list
        for ((i = 0; i < ${#matched_orgs[@]}; i++)); do
            qualified+=("${matched_orgs[i]}/$name")
        done
        list="$(printf '%s\n' "${qualified[@]}" | LC_ALL=C sort | paste -sd ',' - | sed 's/,/, /g')"
        die "Repository name '$name' is ambiguous: $list. Specify --org."
    fi

    local repo_org="${matched_orgs[0]}" container="${matched_paths[0]}"
    log_verbose "Resolved repository container '$repo_org/$name' at '$container'"

    local -a tree_paths=() tree_branches=()
    local t_path t_branch
    while IFS="$SHM_FS" read -r t_path t_branch; do
        [[ -n "$t_path" ]] || continue
        tree_paths+=("$t_path")
        tree_branches+=("$t_branch")
    done < <(git_local_repo_working_trees "$container")

    local -a selected_paths=()
    local i target_path norm_target
    if [[ "$branch_set" == 1 ]]; then
        for ((i = 0; i < ${#tree_paths[@]}; i++)); do
            if [[ -n "${tree_branches[i]}" && "${tree_branches[i]}" == "$branch" ]]; then
                selected_paths+=("${tree_paths[i]}")
            fi
        done
    elif [[ "$worktree_set" == 1 ]]; then
        if [[ "$worktree" == /* ]]; then
            target_path="$worktree"
        else
            target_path="$container/$worktree"
        fi
        norm_target="$(_shm_fullpath "$target_path")"
        for ((i = 0; i < ${#tree_paths[@]}; i++)); do
            if [[ "$(_shm_fullpath "${tree_paths[i]}")" == "$norm_target" ]]; then
                selected_paths+=("${tree_paths[i]}")
            fi
        done
    elif ((${#tree_paths[@]} > 1)); then
        local rows_in=''
        for ((i = 0; i < ${#tree_paths[@]}; i++)); do
            rows_in+="${tree_paths[i]}${SHM_FS}${tree_branches[i]}"$'\n'
        done
        while IFS="$SHM_FS" read -r t_path t_branch; do
            [[ -n "$t_path" ]] || continue
            selected_paths+=("$t_path")
        done < <(printf '%s' "$rows_in" | git_local_repo_default_working_tree)
    else
        selected_paths=("${tree_paths[@]}")
    fi

    if ((${#selected_paths[@]} == 0)); then
        die "No valid Git working tree matches repository '$repo_org/$name' and the supplied selection."
    fi
    if ((${#selected_paths[@]} > 1)); then
        local list
        list="$(printf '%s\n' "${selected_paths[@]}" | LC_ALL=C sort | paste -sd ',' - | sed 's/,/, /g')"
        die "Working tree selection is ambiguous: $list. Specify an exact --branch or --worktree."
    fi

    local final_path="${selected_paths[0]}"
    git_should_process "Set current location to '$final_path'" || return 0
    printf '%s\n' "$final_path"
}

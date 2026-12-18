#!/usr/bin/env bats

setup() {
    REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    PATH="$REPO_ROOT/bin:$PATH"
    WORK="$BATS_TEST_TMPDIR/repo-switch"
    mkdir -p "$WORK/root" "$WORK/caller"
    export REPO_ROOT WORK
    export SOURCE_REPOS="$WORK/root"
}

init_repo() {
    local dir="$1" branch="${2:-main}"
    mkdir -p "$dir"
    git -C "$dir" init -q --initial-branch="$branch"
    git -C "$dir" -c user.name=Test -c user.email=test@example.com commit --allow-empty -qm seed
}

complete_for() {
    local shell="$1"; shift
    if [[ "$shell" == bash ]]; then
        run bash -c '
            source "$REPO_ROOT/completions/bash/shm-git-completion.bash"
            COMP_WORDS=("$@"); COMP_CWORD="${COMPLETION_CWORD:-$((${#COMP_WORDS[@]} - 1))}"
            _shm_git_complete
            ((${#COMPREPLY[@]} == 0)) || printf "%s\n" "${COMPREPLY[@]}"
        ' -- "$@"
    else
        command -v zsh >/dev/null || skip 'zsh is not installed'
        run zsh -f -c '
            source "$REPO_ROOT/test/completion-zsh-env.zsh"
            compdef() { :; }
            source "$REPO_ROOT/completions/zsh/shm-git-completion.zsh"
            words=("$@"); CURRENT=$((${COMPLETION_CWORD:-$((${#words} - 1))} + 1))
            compadd() {
                while [[ "$1" != -- ]]; do shift; done
                shift
                local candidate
                for candidate in "$@"; do
                    [[ "$candidate" != "$_shm_cur"* ]] || print -r -- "$candidate"
                done
            }
            _shm_zsh_context
        ' -- "$@"
    fi
    [ "$status" -eq 0 ]
}

@test "git-repo-switch resolves sole working tree via SOURCE_REPOS and org/name" {
    init_repo "$WORK/root/acme/alpha/main" main
    cd "$WORK/caller"

    run git-repo-switch alpha
    [ "$status" -eq 0 ]
    [ "$output" = "$WORK/root/acme/alpha/main" ]

    run git-repo-switch acme/alpha
    [ "$status" -eq 0 ]
    [ "$output" = "$WORK/root/acme/alpha/main" ]

    run git-repo-switch --org acme alpha
    [ "$status" -eq 0 ]
    [ "$output" = "$WORK/root/acme/alpha/main" ]
}

@test "git-repo-switch prefers explicit --root over SOURCE_REPOS and fails closed on invalid --root" {
    init_repo "$WORK/root/acme/alpha/main" main
    mkdir -p "$WORK/other"
    init_repo "$WORK/other/acme/alpha/trunk" trunk

    run git-repo-switch --root "$WORK/other" alpha
    [ "$status" -eq 0 ]
    [ "$output" = "$WORK/other/acme/alpha/trunk" ]

    run git-repo-switch --root "$WORK/does-not-exist" alpha
    [ "$status" -ne 0 ]

    run git-repo-switch --root '' alpha
    [ "$status" -ne 0 ]

    run env -u SOURCE_REPOS git-repo-switch alpha
    [ "$status" -ne 0 ]
}

@test "git-repo-switch rejects ambiguous repository names, combined org forms, and path segments" {
    init_repo "$WORK/root/org-a/shared/main" main
    init_repo "$WORK/root/org-b/shared/main" main

    run git-repo-switch shared
    [ "$status" -ne 0 ]
    [[ "$output" == *"ambiguous"* ]]

    run git-repo-switch --org org-b shared
    [ "$status" -eq 0 ]
    [ "$output" = "$WORK/root/org-b/shared/main" ]

    run git-repo-switch --org org-a org-a/shared
    [ "$status" -ne 0 ]

    for bad in '..' '.' 'a/b/c' 'a\b' '../shared' 'org-a/..'; do
        run git-repo-switch "$bad"
        [ "$status" -ne 0 ]
    done
}

@test "git-repo-switch defaults to origin/HEAD default branch even when not named main" {
    init_repo "$WORK/root/acme/app/trunk" trunk
    git -C "$WORK/root/acme/app/trunk" branch main
    git -C "$WORK/root/acme/app/trunk" branch feature/one
    git -C "$WORK/root/acme/app/trunk" worktree add -q "$WORK/root/acme/app/main" main
    git -C "$WORK/root/acme/app/trunk" worktree add -q "$WORK/root/acme/app/nested/feat" feature/one
    git -C "$WORK/root/acme/app/trunk" update-ref refs/remotes/origin/trunk HEAD
    git -C "$WORK/root/acme/app/trunk" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk

    run git-repo-switch acme/app
    [ "$status" -eq 0 ]
    [ "$output" = "$WORK/root/acme/app/trunk" ]

    # Explicit --branch selects exact checked-out branch, not folder name
    run git-repo-switch acme/app --branch feature/one
    [ "$status" -eq 0 ]
    [ "$output" = "$WORK/root/acme/app/nested/feat" ]

    run git-repo-switch acme/app --branch nested/feat
    [ "$status" -ne 0 ]
}

@test "git-repo-switch falls back to primary worktree when origin/HEAD is absent and fails closed on unrelated repos" {
    init_repo "$WORK/root/acme/primary/dev" dev
    git -C "$WORK/root/acme/primary/dev" branch topic
    git -C "$WORK/root/acme/primary/dev" worktree add -q "$WORK/root/acme/primary/topic" topic

    run git-repo-switch acme/primary
    [ "$status" -eq 0 ]
    [ "$output" = "$WORK/root/acme/primary/dev" ]

    # Two independent Git repositories under one container must fail closed (never assume main)
    init_repo "$WORK/root/acme/split/main" main
    init_repo "$WORK/root/acme/split/other" other

    run git-repo-switch acme/split
    [ "$status" -ne 0 ]
    [[ "$output" == *"ambiguous"* ]]

    run git-repo-switch acme/split --worktree main
    [ "$status" -eq 0 ]
    [ "$output" = "$WORK/root/acme/split/main" ]
}

@test "git-repo-switch supports detached worktrees, absolute/relative --worktree, direct clones, and ignores links/bare/ambient GIT_DIR" {
    init_repo "$WORK/root/acme/direct" main
    run git-repo-switch acme/direct
    [ "$status" -eq 0 ]
    [ "$output" = "$WORK/root/acme/direct" ]

    init_repo "$WORK/root/acme/det/main" main
    git -C "$WORK/root/acme/det/main" worktree add --detach -q "$WORK/root/acme/det/detached-tree" HEAD
    mkdir -p "$WORK/root/acme/det/bare.git"
    git -C "$WORK/root/acme/det/bare.git" init --bare -q
    ln -s "$WORK/root/acme/direct" "$WORK/root/acme/det/linked-dir"

    # Detached tree cannot be chosen via --branch, must use --worktree
    run git-repo-switch acme/det --worktree detached-tree
    [ "$status" -eq 0 ]
    [ "$output" = "$WORK/root/acme/det/detached-tree" ]

    run git-repo-switch acme/det --worktree "$WORK/root/acme/det/detached-tree"
    [ "$status" -eq 0 ]
    [ "$output" = "$WORK/root/acme/det/detached-tree" ]

    # Subdirectory and outside paths must be rejected
    mkdir -p "$WORK/root/acme/det/main/sub"
    run git-repo-switch acme/det --worktree main/sub
    [ "$status" -ne 0 ]

    run git-repo-switch acme/det --worktree "$WORK/root/acme/direct"
    [ "$status" -ne 0 ]

    # Ambient GIT_DIR pointing elsewhere must not poison validation
    run env GIT_DIR="$WORK/root/acme/direct/.git" GIT_WORK_TREE="$WORK/root/acme/direct" \
        git-repo-switch acme/det --worktree detached-tree
    [ "$status" -eq 0 ]
    [ "$output" = "$WORK/root/acme/det/detached-tree" ]
}

@test "git-repo-switch honors --dry-run, --confirm, and rejects --branch with --worktree" {
    init_repo "$WORK/root/acme/safe/main" main

    run git-repo-switch acme/safe --branch main --worktree main
    [ "$status" -ne 0 ]

    run git-repo-switch acme/safe --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"What if:"* ]]

    # Verify stdout is empty on dry-run
    stdout="$(git-repo-switch acme/safe --dry-run 2>/dev/null)"
    [ -z "$stdout" ]

    # Confirm declines on EOF or 'n', accepts on 'y'
    stdout="$(git-repo-switch acme/safe --confirm </dev/null 2>/dev/null)"
    [ -z "$stdout" ]
    stdout="$(printf 'n\n' | git-repo-switch acme/safe --confirm 2>/dev/null)"
    [ -z "$stdout" ]
    stdout="$(printf 'y\n' | git-repo-switch acme/safe --confirm 2>/dev/null)"
    [ "$stdout" = "$WORK/root/acme/safe/main" ]
}

@test "git-repo-switch Bash and zsh completion scopes org, name, branch, and worktree safely" {
    init_repo "$WORK/root/acme/app/main" main
    git -C "$WORK/root/acme/app/main" branch release/1.0
    git -C "$WORK/root/acme/app/main" worktree add -q "$WORK/root/acme/app/nested/rel" release/1.0
    git -C "$WORK/root/acme/app/main" worktree add --detach -q "$WORK/root/acme/app/det" HEAD
    init_repo "$WORK/root/beta/app/main" main
    init_repo "$WORK/caller" caller-branch
    cd "$WORK/caller"

    for shell in bash zsh; do
        # Org completion
        complete_for "$shell" git-repo-switch --org ''
        [ "$output" = $'acme\nbeta' ]

        # Unqualified and qualified repository name completion
        complete_for "$shell" git-repo-switch 'a'
        [ "$output" = 'app' ]

        complete_for "$shell" git-repo-switch 'acme/'
        [ "$output" = 'acme/app' ]

        # Branch completion scoped to selected repo (no caller-branch, no detached)
        complete_for "$shell" git-repo-switch acme/app --branch ''
        [ "$output" = $'main\nrelease/1.0' ]

        # Worktree completion includes nested and detached roots, relative and absolute
        complete_for "$shell" git-repo-switch acme/app --worktree ''
        [ "$output" = $'det\nmain\nnested/rel' ]

        complete_for "$shell" git-repo-switch acme/app --worktree "$WORK/root/acme/app/"
        [ "$output" = "$WORK/root/acme/app/det"$'\n'"$WORK/root/acme/app/main"$'\n'"$WORK/root/acme/app/nested/rel" ]

        # Ambiguous repository fails closed (no candidates)
        complete_for "$shell" git-repo-switch app --branch ''
        [ -z "$output" ]

        # Invalid --root fails closed without falling back to SOURCE_REPOS
        complete_for "$shell" git-repo-switch --root "$WORK/nope" acme/app --branch ''
        [ -z "$output" ]

        # Conflicting --branch and --worktree fails closed
        complete_for "$shell" git-repo-switch acme/app --branch main --worktree ''
        [ -z "$output" ]
    done
}

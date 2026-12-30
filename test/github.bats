#!/usr/bin/env bats

setup() {
    REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    WORK="$BATS_TEST_TMPDIR/github"
    mkdir -p "$WORK/bin" "$WORK/files"
    export REPO_ROOT WORK
    export GH_LOG="$WORK/gh.log"
    export GH_ENV_LOG="$WORK/gh-env.log"
    : > "$GH_LOG"
    : > "$GH_ENV_LOG"
    export PATH="$WORK/bin:$REPO_ROOT/bin:$PATH"

    # Build synthetic test token dynamically so static secret scanners stay clean.
    export TEST_GH_TOKEN="gh""p_TestSecretToken1234567890"

    cat > "$WORK/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$GH_LOG"
printf 'GH_TOKEN=%s GH_HOST=%s\n' "${GH_TOKEN:-}" "${GH_HOST:-}" >> "$GH_ENV_LOG"

if [[ "${FAKE_GH_FAIL_WITH_SECRET:-0}" == "1" ]]; then
    printf 'auth failed with token %s and Bearer secret_bearer_token_999 and GH_TOKEN=inline_secret_val\n' "$TEST_GH_TOKEN" >&2
    exit 1
fi

case "$1:$2" in
    auth:token)
        printf '%s\n' "$TEST_GH_TOKEN"
        ;;
    auth:status)
        cat <<'JSON'
{"hosts":{"github.com":[{"login":"octocat","active":true,"state":"success","tokenSource":"keyring","gitProtocol":"https","scopes":"repo, workflow"},{"login":"workuser","active":false,"state":"success","tokenSource":"keyring","gitProtocol":"ssh","scopes":"repo"}]}}
JSON
        exit "${FAKE_GH_AUTH_EXIT:-0}"
        ;;
    auth:switch)
        ;;
    repo:list)
        cat <<'JSON'
[{"name":"Hello-World","nameWithOwner":"octocat/Hello-World","description":"Demo","url":"https://github.com/octocat/Hello-World","isPrivate":false,"isArchived":false,"isFork":false,"defaultBranchRef":{"name":"main"},"parent":null,"visibility":"PUBLIC","updatedAt":"2026-01-01T00:00:00Z","pushedAt":"2026-01-02T00:00:00Z","stargazerCount":42,"forkCount":3,"primaryLanguage":{"name":"Shell"}}]
JSON
        ;;
    repo:view)
        cat <<'JSON'
{"name":"Hello-World","nameWithOwner":"octocat/Hello-World","description":"Demo","url":"https://github.com/octocat/Hello-World","isPrivate":false,"isArchived":false,"isFork":true,"defaultBranchRef":{"name":"main"},"parent":{"owner":{"login":"upstream"},"name":"Hello-World"},"visibility":"PUBLIC","updatedAt":"2026-01-01T00:00:00Z","pushedAt":"2026-01-02T00:00:00Z","stargazerCount":42,"forkCount":3,"primaryLanguage":{"name":"Shell"}}
JSON
        ;;
    issue:list)
        cat <<'JSON'
[{"number":7,"title":"Fix bug","body":"Details","state":"OPEN","url":"https://github.com/octocat/Hello-World/issues/7","author":{"login":"octocat"},"labels":[{"name":"bug"}],"assignees":[{"login":"octocat"}],"milestone":{"title":"v1.0"},"createdAt":"2026-01-01T00:00:00Z","updatedAt":"2026-01-02T00:00:00Z","closedAt":null}]
JSON
        ;;
    issue:view)
        cat <<'JSON'
{"number":7,"title":"Fix bug","body":"Details","state":"OPEN","url":"https://github.com/octocat/Hello-World/issues/7","author":{"login":"octocat"},"labels":[{"name":"bug"}],"assignees":[],"milestone":null,"createdAt":"2026-01-01T00:00:00Z","updatedAt":"2026-01-02T00:00:00Z","closedAt":null}
JSON
        ;;
    issue:create)
        printf 'https://github.com/octocat/Hello-World/issues/99\n'
        ;;
    issue:edit)
        printf 'https://github.com/octocat/Hello-World/issues/7\n'
        ;;
    issue:close)
        ;;
    label:list)
        cat <<'JSON'
[{"name":"bug","description":"Something broken","color":"d73a4a","isDefault":true,"url":"https://github.com/octocat/Hello-World/labels/bug"}]
JSON
        ;;
    label:create)
        ;;
    api:*)
        # Emit two concatenated JSON arrays to exercise --paginate merging.
        printf '[{"number":1,"title":"v1.0","description":"First","state":"open","open_issues":2,"closed_issues":5,"due_on":null,"html_url":"https://github.com/octocat/Hello-World/milestone/1"}]'
        printf '[{"number":2,"title":"v2.0","description":"Second","state":"open","open_issues":1,"closed_issues":0,"due_on":null,"html_url":"https://github.com/octocat/Hello-World/milestone/2"}]'
        ;;
    pr:list)
        cat <<'JSON'
[{"number":12,"title":"Add feature","body":"Body","state":"OPEN","isDraft":false,"url":"https://github.com/octocat/Hello-World/pull/12","baseRefName":"main","headRefName":"feat/x","author":{"login":"octocat"},"labels":[{"name":"enhancement"}],"assignees":[],"reviewDecision":"APPROVED","mergeable":"MERGEABLE","createdAt":"2026-01-01T00:00:00Z","updatedAt":"2026-01-02T00:00:00Z","mergedAt":null,"closedAt":null}]
JSON
        ;;
    pr:view)
        cat <<'JSON'
{"number":12,"title":"Add feature","body":"Body","state":"OPEN","isDraft":true,"url":"https://github.com/octocat/Hello-World/pull/12","baseRefName":"main","headRefName":"feat/x","author":{"login":"octocat"},"labels":[],"assignees":[],"reviewDecision":"","mergeable":"MERGEABLE","createdAt":"2026-01-01T00:00:00Z","updatedAt":"2026-01-02T00:00:00Z","mergedAt":null,"closedAt":null}
JSON
        ;;
    pr:create)
        printf 'https://github.com/octocat/Hello-World/pull/45\n'
        ;;
    pr:edit)
        printf 'https://github.com/octocat/Hello-World/pull/12\n'
        ;;
    pr:checks)
        cat <<'JSON'
[{"name":"validate","state":"PENDING","bucket":"pending","workflow":"CI","link":"https://example.com/1","startedAt":"2026-01-01T00:00:00Z","completedAt":null,"description":"Running"}]
JSON
        exit "${FAKE_GH_CHECKS_EXIT:-8}"
        ;;
    pr:merge|pr:close)
        ;;
    release:list)
        cat <<'JSON'
[{"tagName":"v1.0.0","name":"Release 1.0","isDraft":false,"isPrerelease":false,"isLatest":true,"createdAt":"2026-01-01T00:00:00Z","publishedAt":"2026-01-01T00:00:00Z"}]
JSON
        ;;
    release:view)
        cat <<'JSON'
{"tagName":"v1.0.0","name":"Release 1.0","body":"Notes","isDraft":false,"isPrerelease":false,"isImmutable":false,"url":"https://github.com/octocat/Hello-World/releases/tag/v1.0.0","createdAt":"2026-01-01T00:00:00Z","publishedAt":"2026-01-01T00:00:00Z","targetCommitish":"main","assets":[]}
JSON
        ;;
    release:create)
        printf 'https://github.com/octocat/Hello-World/releases/tag/v1.1.0\n'
        ;;
    release:delete)
        ;;
    workflow:list)
        cat <<'JSON'
[{"id":101,"name":"CI","path":".github/workflows/ci.yml","state":"active"}]
JSON
        ;;
    workflow:run)
        ;;
    run:list)
        cat <<'JSON'
[{"databaseId":5001,"displayTitle":"CI run","workflowName":"CI","status":"completed","conclusion":"failure","event":"push","headBranch":"main","headSha":"abc123","url":"https://github.com/octocat/Hello-World/actions/runs/5001","createdAt":"2026-01-01T00:00:00Z","updatedAt":"2026-01-01T00:05:00Z"}]
JSON
        ;;
    run:view)
        cat <<'JSON'
{"databaseId":5001,"displayTitle":"CI run","workflowName":"CI","status":"completed","conclusion":"failure","event":"push","headBranch":"main","headSha":"abc123","url":"https://github.com/octocat/Hello-World/actions/runs/5001","createdAt":"2026-01-01T00:00:00Z","updatedAt":"2026-01-01T00:05:00Z","jobs":[{"name":"validate"}]}
JSON
        ;;
    run:rerun)
        ;;
    *)
        printf 'unexpected gh invocation: %s\n' "$*" >&2
        exit 2
        ;;
esac
EOF
    chmod +x "$WORK/bin/gh"
}

@test "sourcing lib/github helpers performs zero gh invocations" {
    run bash -c '
        source "$REPO_ROOT/lib/common.sh"
        source "$REPO_ROOT/lib/github/github-common.sh"
        source "$REPO_ROOT/lib/github/github-accounts-repos.sh"
        source "$REPO_ROOT/lib/github/github-issues.sh"
        source "$REPO_ROOT/lib/github/github-prs.sh"
        source "$REPO_ROOT/lib/github/github-releases-actions.sh"
    '
    [ "$status" -eq 0 ]
    [ ! -s "$GH_LOG" ]
}

@test "process-scoped --account resolves ephemeral GH_TOKEN without mutating gh auth switch or caller env" {
    export GH_TOKEN="caller_original_token"
    export GH_HOST="caller.example.com"

    run github-repo list octocat --account workuser --hostname github.example.com --json
    [ "$status" -eq 0 ]
    [ "$GH_TOKEN" = "caller_original_token" ]
    [ "$GH_HOST" = "caller.example.com" ]
    [ "$(printf '%s' "$output" | jq -r '.[0].nameWithOwner')" = "octocat/Hello-World" ]

    # First call resolved token; second call ran repo list with scoped GH_TOKEN and GH_HOST; never called auth switch.
    grep -qx 'auth token --hostname github.example.com --user workuser' "$GH_LOG"
    grep -q '^repo list octocat ' "$GH_LOG"
    ! grep -q 'auth switch' "$GH_LOG"
    grep -qx "GH_TOKEN=$TEST_GH_TOKEN GH_HOST=github.example.com" "$GH_ENV_LOG"
}

@test "stderr token redaction scrubs GitHub tokens, Bearer headers, and GH_TOKEN assignments" {
    export FAKE_GH_FAIL_WITH_SECRET=1
    run github-repo view octocat/Hello-World
    [ "$status" -ne 0 ]
    [[ "$output" != *"$TEST_GH_TOKEN"* ]]
    [[ "$output" != *"secret_bearer_token_999"* ]]
    [[ "$output" != *"inline_secret_val"* ]]
    [[ "$output" == *"[REDACTED]"* ]]
}

@test "strict argument validation rejects invalid hostnames, owners, repos, refs, colors, and leading-dash tokens before invoking gh" {
    run github-account list --hostname '-bad.host'
    [ "$status" -ne 0 ]
    run github-account switch '../evil'
    [ "$status" -ne 0 ]
    run github-repo view 'octocat/../evil'
    [ "$status" -ne 0 ]
    run github-pr list --base 'bad..ref'
    [ "$status" -ne 0 ]
    run github-release view 'bad.lock'
    [ "$status" -ne 0 ]
    run github-label set 'bug' --color 'zzzzzz'
    [ "$status" -ne 0 ]
    run github-issue list --label '-flag'
    [ "$status" -ne 0 ]
    run github-issue edit 7
    [ "$status" -ne 0 ]
    run github-pr edit 12
    [ "$status" -ne 0 ]
    run github-workflow run ci.yml --field 'badkey'
    [ "$status" -ne 0 ]
    run github-release create v1.0.0 --asset "$WORK/does-not-exist.tar.gz"
    [ "$status" -ne 0 ]
    # None of the rejected invocations may execute gh.
    [ ! -s "$GH_LOG" ]
}

@test "github-account list handles exit code 1 and --active-only, and switch respects --dry-run" {
    export FAKE_GH_AUTH_EXIT=1
    run github-account list --active-only --json
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | jq 'length')" = "1" ]
    [ "$(printf '%s' "$output" | jq -r '.[0].login')" = "octocat" ]
    [ "$(printf '%s' "$output" | jq -r '.[0].scopes | join(",")')" = "repo,workflow" ]

    : > "$GH_LOG"
    run github-account switch workuser --hostname github.com --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"What if: Switch active GitHub CLI account (workuser@github.com)"* ]]
    [ ! -s "$GH_LOG" ]

    run github-account switch workuser --json
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | jq -r '.switched')" = "true" ]
    grep -qx 'auth switch --hostname github.com --user workuser' "$GH_LOG"
}

@test "github-issue, github-label, and github-milestone cover list, view, create, edit, close, set, and pagination" {
    run github-issue list --repo octocat/Hello-World --label bug --json
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | jq -r '.[0].number')" = "7" ]

    run github-issue create "New bug" --repo octocat/Hello-World --label bug --json
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | jq -r '.number')" = "99" ]

    run github-issue edit 7 --repo octocat/Hello-World --add-label triage --json
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | jq -r '.updated')" = "true" ]

    run github-issue close 7 --repo octocat/Hello-World --reason completed --json
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | jq -r '.state')" = "CLOSED" ]

    run github-label set bug --repo octocat/Hello-World --color '#1D76DB' --description 'Bug report' --json
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | jq -r '.color')" = "1D76DB" ]
    grep -q 'label create bug --force --repo octocat/Hello-World --description Bug report --color 1D76DB' "$GH_LOG"

    run github-milestone list github.example.com/octocat/Hello-World --state open --json
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | jq 'length')" = "2" ]
    grep -qx 'api repos/octocat/Hello-World/milestones?state=open&per_page=100 --paginate' "$GH_LOG"
}

@test "github-pr supports checks exit code 8 and high-impact merge confirmation gate" {
    run github-pr checks 12 --repo octocat/Hello-World --required --json
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | jq -r '.[0].bucket')" = "pending" ]

    # Non-interactive merge without --yes must fail closed before calling gh.
    : > "$GH_LOG"
    run bash -c 'github-pr merge 12 --repo octocat/Hello-World </dev/null'
    [ "$status" -ne 0 ]
    [[ "$output" == *"Confirmation required"* ]]
    [ ! -s "$GH_LOG" ]

    # --dry-run previews without prompting or calling gh.
    run bash -c 'github-pr merge 12 --repo octocat/Hello-World --method rebase --dry-run </dev/null'
    [ "$status" -eq 0 ]
    [[ "$output" == *"What if: Merge GitHub pull request"* ]]
    [ ! -s "$GH_LOG" ]

    # Explicit --yes executes merge.
    run bash -c 'github-pr merge 12 --repo octocat/Hello-World --method squash --delete-branch --yes --json </dev/null'
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | jq -r '.merged')" = "true" ]
    grep -qx 'pr merge 12 --repo octocat/Hello-World --squash --delete-branch' "$GH_LOG"
}

@test "github-release, github-workflow, and github-run handle assets, sorted fields, high-impact delete, and reruns" {
    printf 'artifact\n' > "$WORK/files/app.tgz"

    run github-release create v1.1.0 --repo octocat/Hello-World --generate-notes --verify-tag --asset "$WORK/files/app.tgz" --json
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | jq -r '.tagName')" = "v1.1.0" ]

    # High-impact release delete fails closed non-interactively without --yes.
    : > "$GH_LOG"
    run bash -c 'github-release delete v1.1.0 --repo octocat/Hello-World </dev/null'
    [ "$status" -ne 0 ]
    [[ "$output" == *"Confirmation required"* ]]
    [ ! -s "$GH_LOG" ]

    run bash -c 'github-release delete v1.1.0 --repo octocat/Hello-World --cleanup-tag --yes --json </dev/null'
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | jq -r '.tagDeleted')" = "true" ]
    grep -qx 'release delete v1.1.0 --yes --cleanup-tag --repo octocat/Hello-World' "$GH_LOG"

    : > "$GH_LOG"
    run github-workflow run ci.yml --repo octocat/Hello-World --ref main --field z=last --field a=first --json
    [ "$status" -eq 0 ]
    grep -qx 'workflow run ci.yml --repo octocat/Hello-World --ref main -f a=first -f z=last' "$GH_LOG"

    run github-run list --repo octocat/Hello-World --status failure --json
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | jq -r '.[0].databaseId')" = "5001" ]

    run github-run rerun 5001 --repo octocat/Hello-World --failed-only --debug --json
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | jq -r '.requested')" = "true" ]
    grep -qx 'run rerun 5001 --repo octocat/Hello-World --failed --debug' "$GH_LOG"
}

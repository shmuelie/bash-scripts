#!/usr/bin/env bats

setup() {
    REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    WORK="$REPO_ROOT/.test-identity-$$-$BATS_TEST_NUMBER"
    mkdir -p "$WORK/home/session-state" "$WORK/project" "$WORK/old-tree" "$WORK/bin"
    export COPILOT_HOME="$WORK/home" CANDIDATES="$WORK/candidates"
    export GIT_CEILING_DIRECTORIES="$WORK"
    printf '#!/usr/bin/env bash\nexit 99\n' > "$WORK/bin/copilot"
    printf '#!/usr/bin/env bash\ncat > "$CANDIDATES"\njq "{id:.[0].id}" "$CANDIDATES"\n' > "$WORK/bin/selector"
    chmod +x "$WORK/bin/"*
    export PATH="$WORK/bin:$REPO_ROOT/bin:$PATH"
    cd "$WORK/project"
    git init -q -b feature/work
    git remote add origin https://dev.azure.com/acme/Project/_git/Repo
}

teardown() { cd "$REPO_ROOT"; rm -rf -- "$WORK"; }

mk_session() {
    local id="$1" repo="$2" branch="$3" cwd="$4" updated="${5:-2026-01-02T00:00:00Z}"
    mkdir -p "$COPILOT_HOME/session-state/$id"
    {
        printf 'name: %s\n' "$id"
        [[ -z "$repo" ]] || printf 'repository: %s\n' "$repo"
        [[ -z "$branch" ]] || printf 'branch: %s\n' "$branch"
        [[ -z "$cwd" ]] || printf 'cwd: %s\n' "$cwd"
        printf 'updated_at: %s\n' "$updated"
    } > "$COPILOT_HOME/session-state/$id/workspace.yaml"
}

ids() { jq -r 'map(.id) | join(",")'; }

@test "recovers missing repository and branch from lifecycle without modifying workspace.yaml" {
    mk_session rec '' '' '' '2026-01-02T00:00:00Z'
    local ws="$COPILOT_HOME/session-state/rec/workspace.yaml"
    local sha_before sha_after
    sha_before="$(sha256sum "$ws" | awk '{print $1}')"
    printf '{"type":"session.start","data":{"sessionId":"rec","context":{"repository":"acme/Project/Repo","branch":"feature/work","cwd":"/moved/tree"}}}\n' \
        > "$COPILOT_HOME/session-state/rec/events.jsonl"

    run copilot-session list --json
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | ids)" = rec ]
    # Recorded metadata stays null/unmodified
    [ "$(printf '%s' "$output" | jq -r '.[0].repository')" = null ]
    [ "$(printf '%s' "$output" | jq -r '.[0].branch')" = null ]
    sha_after="$(sha256sum "$ws" | awk '{print $1}')"
    [ "$sha_before" = "$sha_after" ]

    # Wildcard filter still evaluates against recorded metadata
    run copilot-session list --repository '*' --json
    [ "$status" -eq 0 ]
    [ "$output" = '[]' ]
}

@test "normalizes legacy ADO shapes only with independent organization evidence and rejects other orgs" {
    mk_session legacy-short 'Project/Repo' 'feature/work' '/moved/a' '2026-01-02T00:00:00Z'
    printf '{"type":"session.start","data":{"sessionId":"legacy-short","context":{"repositoryHost":"acme.visualstudio.com","hostType":"ado","branch":"feature/work"}}}\n' \
        > "$COPILOT_HOME/session-state/legacy-short/events.jsonl"

    mk_session legacy-coll 'DefaultCollection/Project/Repo' 'feature/work' '/moved/b' '2026-01-03T00:00:00Z'
    printf '{"type":"session.start","data":{"sessionId":"legacy-coll","context":{"repositoryHost":"ACME.visualstudio.com","repository":"DefaultCollection/Project/Repo","branch":"feature/work"}}}\n' \
        > "$COPILOT_HOME/session-state/legacy-coll/events.jsonl"

    mk_session other-org 'Project/Repo' 'feature/work' "$PWD" '2026-01-04T00:00:00Z'
    printf '{"type":"session.start","data":{"sessionId":"other-org","context":{"repositoryHost":"contoso.visualstudio.com","branch":"feature/work"}}}\n' \
        > "$COPILOT_HOME/session-state/other-org/events.jsonl"

    # No journal & no surviving origin -> cannot infer org from current checkout alone
    mk_session unverified 'Project/Repo' 'feature/work' '/nonexistent/path' '2026-01-05T00:00:00Z'

    run copilot-session list --json
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | ids)" = 'legacy-coll,legacy-short' ]
}

@test "uses latest lifecycle snapshot, invalidates on missing context, and never overwrites conflicts" {
    # Earlier matching context superseded by later non-matching context
    mk_session superseded '' '' '' '2026-01-02T00:00:00Z'
    printf '%s\n%s\n' \
        '{"type":"session.start","data":{"sessionId":"superseded","context":{"repository":"acme/Project/Repo","branch":"feature/work","cwd":"/old"}}}' \
        '{"type":"session.context_changed","data":{"sessionId":"superseded","context":{"repository":"acme/Project/Repo","branch":"other","cwd":"/old"}}}' \
        > "$COPILOT_HOME/session-state/superseded/events.jsonl"

    # Earlier matching context invalidated by later lifecycle event without context
    mk_session cleared '' '' '' '2026-01-02T00:00:00Z'
    printf '%s\n%s\n' \
        '{"type":"session.start","data":{"sessionId":"cleared","context":{"repository":"acme/Project/Repo","branch":"feature/work","cwd":"/old"}}}' \
        '{"type":"session.resume","data":{"sessionId":"cleared"}}' \
        > "$COPILOT_HOME/session-state/cleared/events.jsonl"

    # Conflicting recorded cwd cannot borrow unrelated context gitRoot
    mk_session wrong-cwd '' 'feature/work' '/some/other/dir' '2026-01-02T00:00:00Z'
    printf '{"type":"session.start","data":{"sessionId":"wrong-cwd","context":{"repository":"acme/Project/Repo","branch":"feature/work","gitRoot":"/unrelated"}}}\n' \
        > "$COPILOT_HOME/session-state/wrong-cwd/events.jsonl"

    run copilot-session list --json
    [ "$status" -eq 0 ]
    [ "$output" = '[]' ]
}

@test "recovers from one surviving recorded Git origin without reading its present branch" {
    # Surviving worktree is currently on a DIFFERENT branch (present branch must never substitute!)
    git -C "$WORK/old-tree" init -q -b today-branch
    git -C "$WORK/old-tree" remote add origin https://acme.visualstudio.com/DefaultCollection/Project/_git/Repo.git

    mk_session git-recovered 'Project/Repo' 'feature/work' "$WORK/old-tree" '2026-01-02T00:00:00Z'
    # Missing historical branch must NOT be filled from today-branch
    mk_session no-branch 'Project/Repo' '' "$WORK/old-tree" '2026-01-03T00:00:00Z'

    run copilot-session list --json
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | ids)" = git-recovered ]

    # Two conflicting recorded origins must fail closed
    mkdir -p "$WORK/second-tree"
    git -C "$WORK/second-tree" init -q -b feature/work
    git -C "$WORK/second-tree" remote add origin https://dev.azure.com/other/Project/_git/Repo
    mk_session conflicting-git '' 'feature/work' "$WORK/old-tree" '2026-01-04T00:00:00Z'
    printf '{"type":"session.start","data":{"sessionId":"conflicting-git","context":{"cwd":"%s","gitRoot":"%s","branch":"feature/work"}}}\n' \
        "$WORK/old-tree" "$WORK/second-tree" \
        > "$COPILOT_HOME/session-state/conflicting-git/events.jsonl"

    run copilot-session list --json
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | ids)" = git-recovered ]
}

@test "recovered session enters canonical launch preference across plan, selector, completion, and -C" {
    mk_session recovered '' '' '' '2026-01-02T00:00:00Z'
    printf '{"type":"session.start","data":{"sessionId":"recovered","context":{"repository":"acme/Project/Repo","branch":"feature/work","cwd":"/moved/tree"}}}\n' \
        > "$COPILOT_HOME/session-state/recovered/events.jsonl"

    # Newer unresolved local fallback at current directory
    mk_session newer-local '' '' "$PWD" '2026-01-05T00:00:00Z'

    # Listing returns both (newest first)
    run copilot-session list --json
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | ids)" = 'newer-local,recovered' ]

    # Launch plan automatically prefers the lone recovered canonical identity!
    run copilot-launch-plan --json
    [ "$status" -eq 0 ]
    [[ "$(printf '%s' "$output" | jq -r '.args | join(" ")')" == *"--resume recovered"* ]]

    # Selector receives only canonical candidates when canonical exists
    run copilot-launch-plan --selector selector --no-auto-resume --json
    [ "$status" -eq 0 ]
    [ "$(ids < "$CANDIDATES")" = recovered ]

    # Directory override (-C) from outside directory resolves identically
    cd "$WORK"
    run copilot-launch-plan -C "$WORK/project" --json
    [ "$status" -eq 0 ]
    [[ "$(printf '%s' "$output" | jq -r '.args | join(" ")')" == *"--resume recovered"* ]]
}

@test "streams complete large journals (>8 MiB, >8192 lines, huge conversation line) and UTF-16 encodings" {
    mk_session huge '' '' '' '2026-01-02T00:00:00Z'
    node -e '
        var fs = require("fs");
        var fd = fs.openSync(process.argv[1], "w");
        var bigPayload = "x".repeat(2 * 1024 * 1024);
        fs.writeSync(fd, "{\"type\":\"assistant.message\",\"data\":{\"content\":\"" + bigPayload + "\"}}\n");
        var filler = "{\"type\":\"user.message\",\"data\":{\"content\":\"" + "a".repeat(1000) + "\"}}\n";
        for (var i = 0; i < 8300; i++) fs.writeSync(fd, filler);
        fs.writeSync(fd, "{\"type\":\"session.context_changed\",\"data\":{\"sessionId\":\"huge\",\"context\":{\"repository\":\"acme/Project/Repo\",\"branch\":\"feature/work\",\"cwd\":\"/moved/huge\"}}}\n");
        fs.closeSync(fd);
    ' "$COPILOT_HOME/session-state/huge/events.jsonl"

    # UTF-16LE with BOM
    mk_session utf16le '' '' '' '2026-01-03T00:00:00Z'
    node -e '
        var fs = require("fs");
        var line = "{\"type\":\"session.start\",\"data\":{\"sessionId\":\"utf16le\",\"context\":{\"repository\":\"acme/Project/Repo\",\"branch\":\"feature/work\",\"cwd\":\"/moved/u16\"}}}\n";
        var bom = Buffer.from([0xFF, 0xFE]);
        fs.writeFileSync(process.argv[1], Buffer.concat([bom, Buffer.from(line, "utf16le")]));
    ' "$COPILOT_HOME/session-state/utf16le/events.jsonl"

    run copilot-session list --json
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | ids)" = 'utf16le,huge' ]
}

@test "incomplete trailing writes discard partial evidence with verbose-only diagnostics, while malformed evidence emits errors" {
    # Incomplete trailing write: earlier valid lifecycle context MUST be discarded, no error emitted
    mk_session trailing '' '' '' '2026-01-02T00:00:00Z'
    printf '%s\n%s' \
        '{"type":"session.start","data":{"sessionId":"trailing","context":{"repository":"acme/Project/Repo","branch":"feature/work","cwd":"/moved"}}}' \
        '{"type":"assistant.message","data":{"content":"truncated' \
        > "$COPILOT_HOME/session-state/trailing/events.jsonl"

    run copilot-session list --json
    [ "$status" -eq 0 ]
    [ "$output" = '[]' ]

    # Verbose mode surfaces the unavailable reason on stderr
    local stderr_out
    stderr_out="$(VERBOSE=1 copilot-session list --json 2>&1 >/dev/null)"
    [[ "$stderr_out" == *"incomplete trailing record"* ]]

    # Malformed lifecycle evidence emits an Error diagnostic while preserving healthy sessions
    mk_session bad-ctx '' '' '' '2026-01-03T00:00:00Z'
    printf '{"type":"session.start","data":{"sessionId":"bad-ctx","context":"not-an-object"}}\n' \
        > "$COPILOT_HOME/session-state/bad-ctx/events.jsonl"
    mk_session healthy 'acme/Project/Repo' 'feature/work' '/moved/ok' '2026-01-04T00:00:00Z'

    local err_file="$WORK/stderr.txt"
    local json_out
    json_out="$(copilot-session list --json 2>"$err_file")"
    [ "$(printf '%s' "$json_out" | ids)" = healthy ]
    grep -q 'Invalid identity recovery evidence' "$err_file"
}

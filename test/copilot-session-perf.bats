#!/usr/bin/env bats

setup() {
    REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    WORK="$REPO_ROOT/.test-perf-$$-$BATS_TEST_NUMBER"
    mkdir -p "$WORK/home/session-state" "$WORK/project" "$WORK/recorded-git" "$WORK/bin"
    export COPILOT_HOME="$WORK/home"
    export GIT_CEILING_DIRECTORIES="$WORK"
    printf '#!/usr/bin/env bash\nexit 0\n' > "$WORK/bin/copilot"
    chmod +x "$WORK/bin/copilot"
    export PATH="$WORK/bin:$REPO_ROOT/bin:$PATH"
    cd "$WORK/project"
    git init -q -b main
    git remote add origin https://dev.azure.com/acme/Project/_git/Repo
}

teardown() { cd "$REPO_ROOT"; rm -rf -- "$WORK"; }

@test "copilot-session list --skip-event-count reports eventSize without counting events.jsonl lines" {
    local d="$COPILOT_HOME/session-state/skip-test"
    mkdir -p "$d"
    printf 'name: Skip Test\nrepository: acme/Project/Repo\nbranch: main\ncwd: %s\nupdated_at: 2026-05-01T00:00:00Z\n' "$PWD" > "$d/workspace.yaml"
    printf '{"type":"session.start"}\n{"type":"user.message"}\n{"type":"assistant.message"}\n' > "$d/events.jsonl"
    local expected_size
    expected_size="$(stat -c '%s' "$d/events.jsonl")"

    run copilot-session list --json
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | jq -r '.[0].eventCount')" = "3" ]
    [ "$(printf '%s' "$output" | jq -r '.[0].eventSize')" = "$expected_size" ]

    run copilot-session list --skip-event-count --json
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | jq -r '.[0].eventCount')" = "0" ]
    [ "$(printf '%s' "$output" | jq -r '.[0].eventSize')" = "$expected_size" ]
}

@test "metadata and age filters run before identity recovery so filtered-out malformed journals emit no errors" {
    # Filtered-out session has malformed lifecycle evidence that WOULD error if identity recovery ran
    local bad="$COPILOT_HOME/session-state/filtered-out"
    mkdir -p "$bad"
    printf 'name: Other Summary\nbranch: main\ncwd: /moved\nupdated_at: 2026-01-01T00:00:00Z\n' > "$bad/workspace.yaml"
    printf '{"type":"session.start","data":{"sessionId":"filtered-out","context":"INVALID"}}\n' > "$bad/events.jsonl"

    local good="$COPILOT_HOME/session-state/matched"
    mkdir -p "$good"
    printf 'name: Target Summary\nrepository: acme/Project/Repo\nbranch: main\ncwd: /moved\nupdated_at: 2026-05-01T00:00:00Z\n' > "$good/workspace.yaml"

    local err_file="$WORK/stderr.txt"
    local out
    out="$(copilot-session list --summary 'Target*' --json 2>"$err_file")"
    [ "$(printf '%s' "$out" | jq -r 'map(.id)|join(",")')" = "matched" ]
    [ ! -s "$err_file" ]

    # Age filter also runs before identity recovery
    out="$(copilot-session list --updated-before 2025-12-31 --json 2>"$err_file")"
    [ "$out" = '[]' ]
    [ ! -s "$err_file" ]
}

@test "invocation-scoped Git origin cache probes each surviving recorded directory at most once" {
    git -C "$WORK/recorded-git" init -q -b other-branch
    git -C "$WORK/recorded-git" remote add origin https://acme.visualstudio.com/Project/_git/Repo.git

    # Create 10 legacy sessions pointing at the same surviving recorded Git directory
    local i d
    for i in $(seq 1 10); do
        d="$COPILOT_HOME/session-state/legacy-$i"
        mkdir -p "$d"
        printf 'name: Legacy %d\nrepository: Project/Repo\nbranch: main\ncwd: %s\nupdated_at: 2026-05-01T00:00:%02dZ\n' \
            "$i" "$WORK/recorded-git" "$i" > "$d/workspace.yaml"
    done

    # Wrap git to count invocations targeting $WORK/recorded-git
    local real_git git_log="$WORK/git.log"
    real_git="$(command -v git)"
    cat > "$WORK/bin/git" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$git_log"
exec "$real_git" "\$@"
EOF
    chmod +x "$WORK/bin/git"

    run copilot-session list --json
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | jq 'length')" = "10" ]

    # Only 2 git calls (rev-parse + config) for recorded-git across all 10 sessions!
    local recorded_calls
    recorded_calls="$(grep -cF -- "$WORK/recorded-git" "$git_log")"
    [ "$recorded_calls" -eq 2 ]
}

@test "single-pass scanner handles large synthetic inventory accurately without cutting off sessions" {
    local i d
    for i in $(seq 1 250); do
        d="$COPILOT_HOME/session-state/s-$(printf '%04d' "$i")"
        mkdir -p "$d"
        if [ "$i" -eq 1 ] || [ "$i" -eq 250 ]; then
            printf 'name: Match %d\nrepository: acme/Project/Repo\nbranch: main\ncwd: /moved/%d\nupdated_at: 2026-06-01T00:%02d:00Z\n' \
                "$i" "$i" "$((i == 250 ? 59 : 1))" > "$d/workspace.yaml"
        else
            printf 'name: Noise %d\nrepository: other/Org/Repo\nbranch: dev\ncwd: /noise/%d\nupdated_at: 2026-05-01T00:00:00Z\n' \
                "$i" "$i" > "$d/workspace.yaml"
        fi
    done

    run copilot-session list --json
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | jq -r 'map(.id)|join(",")')" = 's-0250,s-0001' ]

    run copilot-launch-plan --resume-latest --json
    [ "$status" -eq 0 ]
    [[ "$(printf '%s' "$output" | jq -r '.args | join(" ")')" == *"--resume s-0250"* ]]
}

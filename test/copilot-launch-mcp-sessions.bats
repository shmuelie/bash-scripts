#!/usr/bin/env bats

setup() {
    bats_require_minimum_version 1.5.0
    REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    WORK="$(mktemp -d)"
    mkdir -p "$WORK/bin" "$WORK/home" "$WORK/workdir"
    export COPILOT_HOME="$WORK/home" CALLS="$WORK/calls" RESPONSE="$WORK/response"
    export NATIVE_STATUS=0
    : > "$RESPONSE"
    cat > "$WORK/bin/copilot" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$CALLS"
cat "$RESPONSE"
exit "$NATIVE_STATUS"
EOF
    chmod +x "$WORK/bin/copilot"
    export PATH="$WORK/bin:$REPO_ROOT/bin:$PATH"
}

teardown() { rm -rf -- "$WORK"; }

@test "launch plan forwards new flags and accepts arbitrary catalog --auto-tier IDs" {
    run copilot-launch-plan --no-resume \
        --sandbox \
        --sync-session=off \
        --trust-folder \
        --decision choice \
        --choice alpha --choice beta \
        --blind --model auto \
        --auto-tier custom-catalog-tier \
        --disable-client-telemetry \
        --extension-preload /tmp/a.mjs --extension-preload /tmp/b.cjs \
        --prompt 'decide now' --json
    [ "$status" -eq 0 ]
    jq -e '.args as $a |
        ($a | index("--sandbox")) != null and
        ($a | index("--sync-session=off")) != null and
        ($a | index("--trust-folder")) != null and
        $a[($a | index("--decision"))+1] == "choice" and
        ([$a[] | select(.=="--choice")] | length) == 2 and
        ($a | index("--blind")) != null and
        $a[($a | index("--auto-tier"))+1] == "custom-catalog-tier" and
        ($a | index("--disable-client-telemetry")) != null and
        ([$a[] | select(.=="--extension-preload")] | length) == 2' <<< "$output"
    [ ! -s "$CALLS" ]
}

@test "launch plan enforces preconditions on --trust-folder, --decision, --choice, and --blind" {
    local bad
    for bad in \
        '--trust-folder' \
        '--decision boolean' \
        '--choice one --choice two' \
        '--prompt hi --decision choice --choice only-one' \
        '--prompt hi --decision boolean --choice extra' \
        '--blind' \
        '--sync-session maybe' \
        '--decision invalid'; do
        run bash -c "copilot-launch-plan --no-resume $bad --json"
        [ "$status" -ne 0 ]
    done
    [ ! -s "$CALLS" ]
}

@test "copilot-mcp enable, disable, get, list --detailed, and add --show-secrets/--pass-thru work safely" {
    # enable & disable with --dry-run and symlink protection
    ln -s "$WORK/target.json" "$COPILOT_HOME/mcp-config.json"
    run copilot-mcp enable github --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"What if:"* ]]
    [ ! -s "$CALLS" ]

    run copilot-mcp enable github
    [ "$status" -ne 0 ]
    [[ "$output" == *"symbolic link"* ]]
    [ ! -s "$CALLS" ]

    rm -f "$COPILOT_HOME/mcp-config.json"
    run copilot-mcp enable github
    [ "$status" -eq 0 ]
    [ "$(cat "$CALLS")" = 'mcp enable github' ]

    : > "$CALLS"
    run copilot-mcp disable github
    [ "$status" -eq 0 ]
    [ "$(cat "$CALLS")" = 'mcp disable github' ]

    # get and list --detailed with --show-secrets
    : > "$CALLS"
    cat > "$RESPONSE" <<'EOF'
{"github":{"type":"http","url":"https://api.githubcopilot.com/mcp/","source":"user","enabled":true,"tools":["read","write"],"headers":{"Authorization":"Bearer secret"},"timeout":30000}}
EOF
    run copilot-mcp get github --show-secrets --json
    [ "$status" -eq 0 ]
    jq -e '.name=="github" and .type=="http" and .enabled==true and .tools=="read,write" and .headers.Authorization=="Bearer secret" and .timeout==30000' <<< "$output"
    [ "$(cat "$CALLS")" = 'mcp get github --json --show-secrets' ]

    : > "$CALLS"
    run copilot-mcp list github --detailed --json
    [ "$status" -eq 0 ]
    jq -e '.name=="github" and .type=="http"' <<< "$output"
    [ "$(cat "$CALLS")" = 'mcp get github --json' ]

    # add --show-secrets --pass-thru
    : > "$CALLS"
    run copilot-mcp add github --transport http --url https://api.githubcopilot.com/mcp/ --show-secrets --pass-thru
    [ "$status" -eq 0 ]
    jq -e '.name=="github" and .type=="http"' <<< "$output"
    [ "$(cat "$CALLS")" = 'mcp add --transport http --show-secrets --json github https://api.githubcopilot.com/mcp/' ]
}

@test "copilot-session list --remote parses remote JSON and validates filters" {
    cat > "$RESPONSE" <<'EOF'
{"sessions":[
  {"resumeId":"r-old","taskId":"t1","source":"remote","summary":"Old remote","repository":"acme/repo","branch":"main","modifiedAt":"2026-01-01T00:00:00Z"},
  {"resumeId":"r-new","taskId":"t2","source":"remote","name":"New remote","repository":"acme/repo","branch":"feat","modifiedAt":"2026-02-01T00:00:00Z"}
]}
EOF
    run copilot-session list --remote --repository acme/repo --limit 10 --json
    [ "$status" -eq 0 ]
    jq -e 'length==2 and .[0].id=="r-new" and .[0].name=="New remote" and .[1].id=="r-old" and .[1].name=="Old remote"' <<< "$output"
    [ "$(cat "$CALLS")" = 'sessions list --remote --json --repo acme/repo --limit 10' ]

    # Invalid remote options fail before CLI call
    : > "$CALLS"
    run copilot-session list --remote --limit 101 --json
    [ "$status" -ne 0 ]
    run copilot-session list --remote --repository 'bad repo' --json
    [ "$status" -ne 0 ]
    run copilot-session list --remote --all --json
    [ "$status" -ne 0 ]
    [ ! -s "$CALLS" ]
}

@test "copilot-session import validates paths and invokes native sessions import" {
    local transcript="$WORK/transcript.jsonl"
    printf '{"type":"session.start"}\n' > "$transcript"
    printf '{"id":"imported-1","imported":true}\n' > "$RESPONSE"

    # Missing file or missing working directory fails before CLI call
    run copilot-session import "$WORK/missing.jsonl"
    [ "$status" -ne 0 ]
    run copilot-session import "$transcript" --working-directory "$WORK/missing-dir"
    [ "$status" -ne 0 ]
    [ ! -s "$CALLS" ]

    # --dry-run previews without invoking CLI
    run copilot-session import "$transcript" --name 'Imported review' --working-directory "$WORK/workdir" --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"What if:"* ]]
    [ ! -s "$CALLS" ]

    # Real import with --validate-only and --json
    run copilot-session import "$transcript" --name 'Imported review' --working-directory "$WORK/workdir" --validate-only --json
    [ "$status" -eq 0 ]
    jq -e '.id=="imported-1" and .imported==true' <<< "$output"
    local expected_path expected_wd
    expected_path="$(readlink -f -- "$transcript")"
    expected_wd="$(cd -- "$WORK/workdir" && pwd -P)"
    [ "$(cat "$CALLS")" = "sessions import --output json --dry-run --name Imported review --working-directory $expected_wd $expected_path" ]
}

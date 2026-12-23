#!/usr/bin/env bats

setup() {
    bats_require_minimum_version 1.5.0
    REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    WORK="$(mktemp -d)"
    mkdir -p "$WORK/bin" "$WORK/home"
    export COPILOT_HOME="$WORK/home" CALLS="$WORK/calls" RESPONSE="$WORK/response"
    export NATIVE_STATUS=0 JSON_UNSUPPORTED=0
    : > "$RESPONSE"
    cat > "$WORK/bin/copilot" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$CALLS"
if [[ "$JSON_UNSUPPORTED" == 1 && "$*" == *--json ]]; then
    printf "error: unknown option '--json'\n" >&2
    exit 2
fi
cat "$RESPONSE"
exit "$NATIVE_STATUS"
EOF
    chmod +x "$WORK/bin/copilot"
    export PATH="$WORK/bin:$REPO_ROOT/bin:$PATH"
}

teardown() { rm -rf -- "$WORK"; }

@test "copilot-marketplace list and browse prefer native --json and fall back only when --json is unsupported" {
    printf '[{"name":"official","source":"GitHub: acme/official","isDefault":true},{"name":"extra","source":"URL: https://example.com/m.json","isDefault":false}]\n' > "$RESPONSE"
    run copilot-marketplace list --json
    [ "$status" -eq 0 ]
    jq -e 'length==2 and .[0].name=="official" and .[0].repository=="acme/official" and .[0].isDefault==true and .[1].repository=="https://example.com/m.json" and .[1].isDefault==false' <<< "$output"
    [ "$(cat "$CALLS")" = 'plugin marketplace list --json' ]

    # Invalid JSON schema fails closed without legacy fallback
    : > "$CALLS"
    printf '[{"name":"official","source":"GitHub: acme/official","isDefault":"yes"}]\n' > "$RESPONSE"
    run --separate-stderr copilot-marketplace list --json
    [ "$status" -ne 0 ]
    [ -z "$output" ]
    [ "$(wc -l < "$CALLS")" -eq 1 ]

    # Unsupported --json falls back to legacy text parsing
    : > "$CALLS"
    export JSON_UNSUPPORTED=1
    printf '  ◆ official (GitHub: acme/official)\n' > "$RESPONSE"
    run copilot-marketplace list --json
    [ "$status" -eq 0 ]
    jq -e 'length==1 and .[0].name=="official" and .[0].repository=="acme/official" and .[0].isDefault==false' <<< "$output"
    [ "$(wc -l < "$CALLS")" -eq 2 ]

    # Browse JSON + fallback
    : > "$CALLS"
    export JSON_UNSUPPORTED=0
    printf '[{"name":"alpha","description":" Alpha desc "}]\n' > "$RESPONSE"
    run copilot-marketplace browse official --json
    [ "$status" -eq 0 ]
    jq -e 'length==1 and .[0].name=="alpha" and .[0].description=="Alpha desc" and .[0].marketplace=="official"' <<< "$output"
    [ "$(cat "$CALLS")" = 'plugin marketplace browse official --json' ]

    : > "$CALLS"
    export JSON_UNSUPPORTED=1
    printf '  • alpha - Legacy desc\n' > "$RESPONSE"
    run copilot-marketplace browse official --json
    [ "$status" -eq 0 ]
    jq -e 'length==1 and .[0].name=="alpha" and .[0].description=="Legacy desc" and .[0].marketplace=="official"' <<< "$output"
}

@test "copilot-plugin enable and disable wrap native CLI with --dry-run support" {
    run copilot-plugin enable arch@awesome-copilot --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"What if:"* ]]
    [ ! -s "$CALLS" ]

    run copilot-plugin enable arch@awesome-copilot
    [ "$status" -eq 0 ]
    [ "$(cat "$CALLS")" = 'plugin enable arch@awesome-copilot' ]

    : > "$CALLS"
    run copilot-plugin disable arch@awesome-copilot
    [ "$status" -eq 0 ]
    [ "$(cat "$CALLS")" = 'plugin disable arch@awesome-copilot' ]
}

@test "copilot-marketplace update updates one or all marketplaces with --dry-run" {
    run copilot-marketplace update --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"What if:"* ]]
    [ ! -s "$CALLS" ]

    run copilot-marketplace update
    [ "$status" -eq 0 ]
    [ "$(cat "$CALLS")" = 'plugin marketplace update' ]

    : > "$CALLS"
    run copilot-marketplace update awesome-copilot
    [ "$status" -eq 0 ]
    [ "$(cat "$CALLS")" = 'plugin marketplace update awesome-copilot' ]
}

@test "copilot-marketplace remove honors --dry-run in either position and rejects unknown options" {
    run copilot-marketplace remove example --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"What if:"* ]]
    [ ! -s "$CALLS" ]

    run copilot-marketplace remove --whatif example
    [ "$status" -eq 0 ]
    [[ "$output" == *"What if:"* ]]
    [ ! -s "$CALLS" ]

    run copilot-marketplace remove example --bogus
    [ "$status" -ne 0 ]
    [ ! -s "$CALLS" ]

    run copilot-marketplace remove example extra
    [ "$status" -ne 0 ]
    [ ! -s "$CALLS" ]
}

@test "copilot-plugin update --all wraps native update --all and rejects combining with a name" {
    run copilot-plugin update my-plugin --all
    [ "$status" -ne 0 ]
    [ ! -s "$CALLS" ]

    run copilot-plugin update --all --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"What if:"* ]]
    [ ! -s "$CALLS" ]

    run copilot-plugin update --all
    [ "$status" -eq 0 ]
    [ "$(cat "$CALLS")" = 'plugin update --all' ]
}

@test "copilot-plugin install --from-github validates resource@revision and SHA-256 digests strictly" {
    local d1="sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
    local d2="sha256:fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210"

    # Rejects missing digests, malformed digests, malformed resource, or combined positional source
    run copilot-plugin install --from-github 45862@3
    [ "$status" -ne 0 ]
    run copilot-plugin install --from-github badresource --descriptor-digest "$d1" --bundle-digest "$d2"
    [ "$status" -ne 0 ]
    run copilot-plugin install --from-github 45862@3 --descriptor-digest 'sha256:short' --bundle-digest "$d2"
    [ "$status" -ne 0 ]
    run copilot-plugin install --from-github 45862@3 --descriptor-digest "$d1" --bundle-digest "$d2" --schema-version 'bad'
    [ "$status" -ne 0 ]
    run copilot-plugin install owner/repo --from-github 45862@3 --descriptor-digest "$d1" --bundle-digest "$d2"
    [ "$status" -ne 0 ]
    [ ! -s "$CALLS" ]

    # Dry-run previews without invoking native CLI
    run copilot-plugin install --from-github 45862@3 --descriptor-digest "$d1" --bundle-digest "$d2" --schema-version 1.0 --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"What if:"* ]]
    [ ! -s "$CALLS" ]

    # Valid invocation passes exact native arguments
    run copilot-plugin install --from-github 45862@3 --descriptor-digest "$d1" --bundle-digest "$d2" --schema-version 1.0
    [ "$status" -eq 0 ]
    [ "$(cat "$CALLS")" = "plugin install --from-github 45862@3 --descriptor-digest $d1 --bundle-digest $d2 --schema-version 1.0" ]
}

#!/usr/bin/env bats

setup() {
    bats_require_minimum_version 1.5.0
    REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    WORK="$(mktemp -d)"
    mkdir -p "$WORK/bin" "$WORK/home"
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

@test "copilot-config list, get, set, and rm handle scopes, dash values, and --dry-run" {
    printf '{"theme":"dark","footer.showQuota":false,"autoUpdate":true}\n' > "$RESPONSE"
    run copilot-config list 'footer*' --scope repo --json
    [ "$status" -eq 0 ]
    jq -e 'length==1 and .[0].key=="footer.showQuota" and .[0].value==false and .[0].scope=="Repo"' <<< "$output"
    [ "$(cat "$CALLS")" = 'config --repo --list --json' ]

    # Invalid JSON fails closed
    : > "$CALLS"
    printf '[1,2,3]\n' > "$RESPONSE"
    run --separate-stderr copilot-config list --json
    [ "$status" -ne 0 ]
    [ -z "$output" ]

    # get single key across local scope
    : > "$CALLS"
    printf 'off\n' > "$RESPONSE"
    run copilot-config get footer.showQuota --local
    [ "$status" -eq 0 ]
    [ "$output" = 'off' ]
    [ "$(cat "$CALLS")" = 'config --local footer.showQuota' ]

    # set inserts -- before dash-prefixed values and supports --dry-run
    : > "$CALLS"
    run copilot-config set powershellFlags -NoProfile --scope local --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"What if:"* ]]
    [ ! -s "$CALLS" ]

    : > "$RESPONSE"
    run copilot-config set powershellFlags -NoProfile --scope local
    [ "$status" -eq 0 ]
    [ "$(cat "$CALLS")" = 'config --local powershellFlags -- -NoProfile' ]

    # rm key and rm list item with dash-prefixed value
    : > "$CALLS"
    run copilot-config rm theme --repo
    [ "$status" -eq 0 ]
    [ "$(cat "$CALLS")" = 'config --repo --rm theme' ]

    : > "$CALLS"
    run copilot-config rm powershellFlags -NoProfile
    [ "$status" -eq 0 ]
    [ "$(cat "$CALLS")" = 'config --rm powershellFlags -- -NoProfile' ]
}

@test "copilot-skill list, add, remove, enable, and disable work with JSON validation and --dry-run" {
    cat > "$RESPONSE" <<'EOF'
[
  {"name":"my-skill","description":"Custom skill","source":"personal","path":"/tmp/s","enabled":true},
  {"name":"built","description":"Core skill","source":"builtin","path":"/app/b","enabled":true},
  {"name":"plug","description":"From plugin","source":"plugin","path":"/app/p","enabled":false}
]
EOF
    run copilot-skill list --json
    [ "$status" -eq 0 ]
    jq -e 'length==3 and .[0].removable==true and .[1].removable==false and .[2].removable==false and .[2].enabled==false' <<< "$output"
    [ "$(cat "$CALLS")" = 'skill list --json' ]

    run copilot-skill list 'my-*' --source personal --json
    [ "$status" -eq 0 ]
    jq -e 'length==1 and .[0].name=="my-skill"' <<< "$output"

    # Invalid enabled type fails closed
    printf '[{"name":"bad","enabled":"yes"}]\n' > "$RESPONSE"
    run --separate-stderr copilot-skill list --json
    [ "$status" -ne 0 ]
    [ -z "$output" ]

    # add --project, enable, disable, remove with --dry-run
    : > "$CALLS"
    : > "$RESPONSE"
    run copilot-skill add ./my-skill/SKILL.md --project --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"What if:"* ]]
    [ ! -s "$CALLS" ]

    run copilot-skill add ./my-skill/SKILL.md --project
    [ "$status" -eq 0 ]
    [ "$(cat "$CALLS")" = 'skill add --project ./my-skill/SKILL.md' ]

    : > "$CALLS"
    run copilot-skill enable my-skill
    [ "$status" -eq 0 ]
    [ "$(cat "$CALLS")" = 'skill enable my-skill' ]

    : > "$CALLS"
    run copilot-skill disable my-skill
    [ "$status" -eq 0 ]
    [ "$(cat "$CALLS")" = 'skill disable my-skill' ]

    : > "$CALLS"
    run copilot-skill remove my-skill
    [ "$status" -eq 0 ]
    [ "$(cat "$CALLS")" = 'skill remove my-skill' ]
}

@test "copilot-instruction list and copilot-lsp list validate JSON and filter results" {
    cat > "$RESPONSE" <<'EOF'
[
  {"id":"repo-inst","label":"Repo Instructions","location":"repository","type":"copilot-instructions","sourcePath":".github/copilot-instructions.md","defaultDisabled":false},
  {"id":"user-inst","label":"User Instructions","location":"user","type":"global","sourcePath":"~/.copilot/instructions.md","defaultDisabled":true}
]
EOF
    run copilot-instruction list --location repository --json
    [ "$status" -eq 0 ]
    jq -e 'length==1 and .[0].id=="repo-inst" and .[0].defaultDisabled==false' <<< "$output"
    [ "$(cat "$CALLS")" = 'instruction list --json' ]

    # Invalid JSON fails closed
    printf '{"not":"array"}\n' > "$RESPONSE"
    run --separate-stderr copilot-instruction list --json
    [ "$status" -ne 0 ]
    [ -z "$output" ]

    # LSP list with extensions/fileExtensions and sourcePlugin fallback
    : > "$CALLS"
    cat > "$RESPONSE" <<'EOF'
[
  {"name":"csharp-ls","command":"csharp-ls","fileExtensions":[".cs",".csx"],"source":"plugin","sourcePlugin":"dotnet","enabled":true},
  {"name":"pyright","command":"pyright-langserver","extensions":[".py"],"source":"user","enabled":false}
]
EOF
    run copilot-lsp list 'csharp*' --json
    [ "$status" -eq 0 ]
    jq -e 'length==1 and .[0].name=="csharp-ls" and .[0].plugin=="dotnet" and .[0].extensions==[".cs",".csx"] and .[0].enabled==true' <<< "$output"
    [ "$(cat "$CALLS")" = 'lsp list --json' ]

    run copilot-lsp list --json
    [ "$status" -eq 0 ]
    jq -e 'length==2 and .[1].enabled==false' <<< "$output"
}

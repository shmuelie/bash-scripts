#!/usr/bin/env bats

setup() {
    REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    WORK="$(mktemp -d)"
    export REPO_ROOT WORK CALL_LOG="$WORK/calls"
    mkdir "$WORK/bin"
    : > "$CALL_LOG"
    export PATH="$WORK/bin:$REPO_ROOT/bin:$PATH"
    # Every optional integration is shadowed, so no real inventory/update runs.
    for tool in npm pip uv dotnet code pwsh copilot rustup cargo apt-get sudo; do stub "$tool" 'echo "Unexpected native invocation" >&2; exit 99'; done
}

teardown() { rm -rf "$WORK"; }

stub() {
    printf '#!/usr/bin/env bash\nprintf "%%s:%%s\\n" "%s" "$*" >> "$CALL_LOG"\n%s\n' "$1" "$2" > "$WORK/bin/$1"
    chmod +x "$WORK/bin/$1"
}

aggregate() {
    local result=0
    package-update "$@" --json > "$WORK/results.json" 2> "$WORK/errors" || result=$?
    if [[ "$result" != 0 ]]; then cat "$WORK/errors" "$WORK/results.json"; fi
    return "$result"
}

@test "core fake providers continue independent targets and honor fail-fast" {
    for stop in 0 1; do
        run bash -c '
            source "$REPO_ROOT/lib/common.sh"
            source "$REPO_ROOT/lib/packages/core.sh"
            available() { return 0; }
            missing() { echo "optional integration absent"; return 1; }
            discover() { echo "[{\"target\":\"bad\",\"version\":\"1\"},{\"target\":\"good\",\"version\":\"1\"}]"; }
            update() {
                if [[ $(jq -r .target <<< "$1") == bad ]]; then echo native-failure >&2; return 42; fi
                echo "{\"resultingVersion\":\"2\"}"
            }
            packages_register fake available discover update
            packages_register absent missing discover update
            PACKAGES_STOP_ON_FAILURE="$1"
            packages_run "{}" fake absent > "$WORK/results.json"
        ' _ "$stop"
        [ "$status" -eq 1 ]
        if [ "$stop" = 0 ]; then
            [ "$(jq -rs 'map(.status) | join(",")' "$WORK/results.json")" = 'Failed,Updated,Skipped' ]
        else
            [ "$(jq -s length "$WORK/results.json")" -eq 1 ]
        fi
    done
}

@test "core rejects invalid discovery and unknown outcomes instead of claiming unchanged" {
    run bash -c '
        source "$REPO_ROOT/lib/common.sh"; source "$REPO_ROOT/lib/packages/core.sh"
        available() { return 0; }
        invalid() { echo "not JSON"; }
        discover() { echo "[{\"target\":\"demo\",\"version\":\"1\"}]"; }
        update() { echo "{}"; }
        packages_register invalid available invalid update
        packages_register unknown available discover update
        packages_run "{}" invalid unknown > "$WORK/results.json"
    '
    [ "$status" -eq 1 ]
    [ "$(jq -rs 'map(.status) | join(",")' "$WORK/results.json")" = 'Failed,Failed' ]
}

@test "core confirmation decline is skipped and previews never call updates" {
    run bash -c '
        source "$REPO_ROOT/lib/common.sh"; source "$REPO_ROOT/lib/packages/core.sh"
        available() { return 0; }
        discover() { echo "[{\"target\":\"demo\",\"version\":\"1\"}]"; }
        update() { echo mutation >> "$CALL_LOG"; return 99; }
        packages_register fake available discover update
        packages_approve() { return 1; }
        packages_run "{}" fake > "$WORK/results.json"
        DRY_RUN=1
        packages_run "{}" fake >> "$WORK/results.json"
    '
    [ "$status" -eq 0 ]
    [ "$(jq -rs 'map(.status) | join(",")' "$WORK/results.json")" = 'Skipped,Preview' ]
    [ ! -s "$CALL_LOG" ]
}

@test "explicit inclusion and exclusion never discover unrelated providers" {
    run aggregate --provider dotnet --exclude-provider dotnet
    [ "$status" -eq 0 ]
    [ "$(cat "$WORK/results.json")" = '[]' ]
    [ ! -s "$CALL_LOG" ]
    run aggregate --provider npm --options '{"vscode":{"profiles":["--unsafe"]}}'
    [ "$status" -ne 0 ]
    [ ! -s "$CALL_LOG" ]
    run aggregate --provider npm --options '{"pip":{"user":"yes"}}'
    [ "$status" -ne 0 ]
    [ ! -s "$CALL_LOG" ]
    run aggregate --provider dotnet --options '{"dotnet":{"name":"--local"}}'
    [ "$status" -ne 0 ]
    [ ! -s "$CALL_LOG" ]
}

@test "all registered providers are selected by default and absent integrations stay skipped" {
    stub npm 'echo "{}"'
    stub pip 'echo "[]"'
    stub dotnet 'exit 0'
    stub uv '[[ "$1" != pip ]] || echo "[]"'
    stub code 'exit 0'
    stub copilot 'case "$1" in --version) echo "GitHub Copilot CLI 1.0.0.";; plugin) echo "[]";; update) exit 0;; esac'
    stub rustup 'echo "no installed toolchains"'
    stub cargo 'exit 0'
    run aggregate
    [ "$status" -eq 0 ]
    [ "$(jq -r 'map(.provider)|join(",")' "$WORK/results.json")" = npm,pip,dotnet,uv,vscode,psresource,copilot,rustup,cargo ]
    [ "$(jq -r '[.[]|select(.provider=="dotnet" or .provider=="psresource")|.status]|join(",")' "$WORK/results.json")" = Skipped,Skipped ]
    ! grep -q '^pwsh:' "$CALL_LOG"
    run bash -c '
        source "$REPO_ROOT/lib/common.sh"; source "$REPO_ROOT/lib/utils/package-validation.sh"
        source "$REPO_ROOT/lib/packages/core.sh"; source "$REPO_ROOT/lib/packages/providers.sh"
        source "$REPO_ROOT/lib/packages/copilot.sh"; source "$REPO_ROOT/lib/packages/rust.sh"
        have_cmd() { return 1; }
        packages_run "{}" npm pip dotnet uv vscode copilot rustup cargo > "$WORK/missing.json"
    '
    [ "$status" -eq 0 ]
    [ "$(jq -rs 'all(.[]; .status=="Skipped" and (.reason|length>0))' "$WORK/missing.json")" = true ]
}

@test "npm aggregate preserves scoped names and observes actual global versions" {
    stub npm 'case "$1" in
        outdated) echo "{\"@scope/tool\":{\"current\":\"1\",\"latest\":\"9\"}}"; exit 1;;
        install) touch "$WORK/updated";;
        list) echo "{\"dependencies\":{\"@scope/tool\":{\"version\":\"2\"}}}";;
        *) exit 99;;
    esac'
    run aggregate --provider npm --dry-run
    [ "$status" -eq 0 ]
    [ "$(jq -r '.[0].status' "$WORK/results.json")" = Preview ]
    [ ! -e "$WORK/updated" ]
    run aggregate --provider npm
    [ "$status" -eq 0 ]
    [ "$(jq -r '.[0] | [.status,.previousVersion,.proposedVersion,.resultingVersion] | join(",")' "$WORK/results.json")" = Updated,1,9,2 ]
    grep -qx 'npm:install -g @scope/tool@latest' "$CALL_LOG"
    ! grep -q -- '--local' "$CALL_LOG"
}

@test "npm fatal discovery and failed updates cannot turn into empty or unchanged success" {
    stub npm 'exit 42'
    run aggregate --provider npm
    [ "$status" -ne 0 ]
    [ "$(jq -r '.[0].status' "$WORK/results.json")" = Failed ]
    stub npm 'case "$1" in outdated) echo "{\"demo\":{\"current\":\"1\",\"latest\":\"2\"}}"; exit 1;; install) exit 42;; list) echo "{\"dependencies\":{\"demo\":{\"version\":\"1\"}}}";; esac'
    run aggregate --provider npm
    [ "$status" -ne 0 ]
    [ "$(jq -r '.[0].status' "$WORK/results.json")" = Failed ]
    ! grep -q 'npm:list' "$CALL_LOG"
}

@test "pip defaults outdated top-level and treats user as discovery scope only" {
    stub pip 'case "$1" in
        list) if [[ -f "$WORK/updated" ]]; then v=2; else v=1; fi
              printf "[{\"name\":\"My_Package\",\"version\":\"%s\",\"latest_version\":\"9\"}]\n" "$v";;
        install) touch "$WORK/updated";;
    esac'
    run aggregate --provider pip --options '{"pip":{"user":true}}'
    [ "$status" -eq 0 ]
    [ "$(jq -r '.[0].resultingVersion' "$WORK/results.json")" = 2 ]
    grep -q 'pip:list .*--user --not-required --outdated' "$CALL_LOG"
    grep -qx 'pip:install --upgrade My_Package' "$CALL_LOG"
    : > "$CALL_LOG"
    run aggregate --provider pip --dry-run --options '{"pip":{"topLevel":false}}'
    [ "$status" -eq 0 ]
    ! grep -q -- '--not-required' "$CALL_LOG"
}

@test "pip failed update remains failed and missing observed version is unknown" {
    stub pip 'case "$1" in list) echo "[{\"name\":\"demo\",\"version\":\"1\"}]";; install) exit 42;; esac'
    run aggregate --provider pip
    [ "$status" -ne 0 ]
    [ "$(jq -r '.[0].status' "$WORK/results.json")" = Failed ]
    stub pip 'case "$1" in list) if [[ -f "$WORK/updated" ]]; then echo "[]"; else echo "[{\"name\":\"demo\",\"version\":\"1\"}]"; fi;; install) touch "$WORK/updated";; esac'
    run aggregate --provider pip
    [ "$status" -ne 0 ]
    [ "$(jq -r '.[0].status' "$WORK/results.json")" = Failed ]
}

@test "dotnet previews installed global candidates with unknown proposed versions" {
    stub dotnet 'case "$1 $2" in
        "--list-sdks ") echo "8.0.100 [/sdk]";;
        "tool list") printf "Package Id      Version      Commands\n--------------------------------------\ndemo-tool      1.0.0        demo\nother      1.0.0        other\n";;
        *) exit 99;;
    esac'
    run aggregate --provider dotnet --dry-run --options '{"dotnet":{"name":"demo-*"}}'
    [ "$status" -eq 0 ]
    [ "$(jq -r '.[0].target' "$WORK/results.json")" = global-tool:demo-tool ]
    [ "$(jq -r '.[0].proposedVersion' "$WORK/results.json")" = null ]
    grep -qx 'dotnet:tool list -g' "$CALL_LOG"
    stub dotnet 'exit 0'
    run aggregate --provider dotnet
    [ "$status" -eq 0 ]
    [ "$(jq -r '.[0].status' "$WORK/results.json")" = Skipped ]
}

@test "dotnet updates only global tools and reports observed rather than proposed versions" {
    stub dotnet 'case "$1 $2" in
        "--list-sdks ") echo "8.0.100 [/sdk]";;
        "tool list") v=1.0; [[ ! -f "$WORK/updated" ]] || v=2.0
            printf "Package Id      Version      Commands\n--------------------------------------\ndemo      %s        demo\n" "$v";;
        "tool update") [[ "${FAIL_UPDATE:-0}" == 0 ]] || exit 42; touch "$WORK/updated";;
        *) exit 99;;
    esac'
    run aggregate --provider dotnet
    [ "$status" -eq 0 ]
    [ "$(jq -r '.[0] | [.status,.previousVersion,.resultingVersion] | join(",")' "$WORK/results.json")" = Updated,1.0,2.0 ]
    grep -qx 'dotnet:tool update demo -g' "$CALL_LOG"
    export FAIL_UPDATE=1
    run aggregate --provider dotnet --stop-on-failure
    [ "$status" -ne 0 ]
    [ "$(jq -r '.[0].status' "$WORK/results.json")" = Failed ]
    ! grep -q -- '--local' "$CALL_LOG"
}

@test "uv tools-only stays lazy and preserves upgrade constraints" {
    stub uv 'case "$1 $2" in
        "tool list") if [[ -f "$WORK/updated" ]]; then echo "demo v2.0"; else echo "demo v1.0"; fi; echo "- demo";;
        "tool upgrade") touch "$WORK/updated";;
        *) exit 99;;
    esac'
    run aggregate --provider uv --options '{"uv":{"scope":"Tools"}}'
    [ "$status" -eq 0 ]
    [ "$(jq -r '.[0] | [.target,.status,.resultingVersion] | join(",")' "$WORK/results.json")" = tool:demo,Updated,2.0 ]
    grep -qx 'uv:tool upgrade demo' "$CALL_LOG"
    ! grep -q 'uv:pip\|install' "$CALL_LOG"
}

@test "uv all scope separates identical package and tool names and observes unchanged" {
    stub uv 'case "$1 $2" in
        "pip list") echo "[{\"name\":\"demo\",\"version\":\"1.0\",\"latest_version\":\"2.0\"}]";;
        "pip show") echo "Required-by:";;
        "tool list") echo "demo v1.0"; echo "- demo";;
        "pip install"|"tool upgrade") exit 0;;
        *) exit 99;;
    esac'
    run aggregate --provider uv
    [ "$status" -eq 0 ]
    [ "$(jq -r 'map(.target) | join(",")' "$WORK/results.json")" = package:demo,tool:demo ]
    [ "$(jq -r 'map(.status) | join(",")' "$WORK/results.json")" = Unchanged,Unchanged ]
}

@test "VS Code returns one bulk result per default and named profile" {
    stub vscode-ext 'echo "Older unrelated helper cannot accept profiles" >&2; exit 99'
    stub code 'case "$1" in --list-extensions) echo pub.demo@1.0;; --update-extensions) exit 0;; *) exit 99;; esac'
    run aggregate --provider vscode --options '{"vscode":{"profiles":["Work","Work"]}}' --dry-run
    [ "$status" -eq 0 ]
    ! grep -q -- '--update-extensions' "$CALL_LOG"
    run aggregate --provider vscode --options '{"vscode":{"profiles":["Work"]}}'
    [ "$status" -eq 0 ]
    [ "$(jq length "$WORK/results.json")" -eq 2 ]
    [ "$(jq -r 'map(.status)|join(",")' "$WORK/results.json")" = Updated,Updated ]
    [ "$(jq -r '.[1].resultingVersion' "$WORK/results.json")" = null ]
    [ "$(jq -r '.[1].resultingInventory[0].fullId' "$WORK/results.json")" = pub.demo ]
    grep -qx 'code:--update-extensions --profile Work' "$CALL_LOG"
    ! grep -q '^vscode-ext:' "$CALL_LOG"
}

@test "VS Code failed native completion stops profiles only with fail-fast" {
    stub code 'case "$1" in --list-extensions) echo pub.demo@1.0;; --update-extensions) exit 42;; esac'
    run aggregate --provider vscode --options '{"vscode":{"profiles":["Work"]}}' --stop-on-failure
    [ "$status" -ne 0 ]
    [ "$(jq length "$WORK/results.json")" -eq 1 ]
    [ "$(jq -r '.[0].status' "$WORK/results.json")" = Failed ]
    [ "$(grep -c -- 'code:--update-extensions' "$CALL_LOG")" -eq 1 ]
}

@test "copilot defaults to stable channel, previews read-only, and updates CLI and plugins" {
    stub copilot-plugin 'echo "Unrelated helper on PATH should not be called" >&2; exit 99'
    stub copilot 'case "$1 $2" in
        "--version ") if [[ -f "$WORK/cli_updated" ]]; then echo "GitHub Copilot CLI 1.1.0."; else echo "GitHub Copilot CLI 1.0.0."; fi
            echo "Run '\''copilot update'\'' to check for updates.";;
        "plugin list") v=0.1.0; [[ ! -f "$WORK/plugins_updated" ]] || v=0.2.0
            printf "[{\"name\":\"demo\",\"marketplace\":\"mkt\",\"version\":\"%s\",\"enabled\":true,\"source\":\"marketplace\"}]\n" "$v";;
        "update stable") touch "$WORK/cli_updated";;
        "plugin update") touch "$WORK/plugins_updated";;
        *) exit 99;;
    esac'
    run aggregate --provider copilot --dry-run
    [ "$status" -eq 0 ]
    [ "$(jq -r 'map(.target)|join(",")' "$WORK/results.json")" = cli:copilot,plugins:all ]
    [ "$(jq -r 'map(.status)|join(",")' "$WORK/results.json")" = Preview,Preview ]
    [ "$(jq -r '.[0].previousVersion' "$WORK/results.json")" = 1.0.0 ]
    [ "$(jq -r '.[1].previousInventory[0].version' "$WORK/results.json")" = 0.1.0 ]
    ! grep -q '^copilot:update\|^copilot:plugin update' "$CALL_LOG"
    run aggregate --provider copilot
    [ "$status" -eq 0 ]
    [ "$(jq -r '.[0] | [.target,.status,.previousVersion,.resultingVersion] | join(",")' "$WORK/results.json")" = cli:copilot,Updated,1.0.0,1.1.0 ]
    [ "$(jq -r '.[1] | [.target,.status,.resultingInventory[0].version] | join(",")' "$WORK/results.json")" = plugins:all,Updated,0.2.0 ]
    [ "$(jq -r '.[1].resultingVersion' "$WORK/results.json")" = null ]
    grep -qx 'copilot:update stable' "$CALL_LOG"
    grep -qx 'copilot:plugin update --all' "$CALL_LOG"
    ! grep -q '^copilot-plugin:' "$CALL_LOG"
}

@test "copilot honors explicit channel, omits plugins when none installed, and rejects invalid channel" {
    run aggregate --provider copilot --options '{"copilot":{"channel":"nightly"}}'
    [ "$status" -ne 0 ]
    [ ! -s "$CALL_LOG" ]
    stub copilot 'case "$1 $2" in
        "--version ") echo "GitHub Copilot CLI 1.0.130-12.";;
        "plugin list") echo "[{\"name\":\"core\",\"version\":\"1.0.0\",\"enabled\":true,\"source\":\"builtin\"}]";;
        "update prerelease") exit 0;;
        *) exit 99;;
    esac'
    run aggregate --provider copilot --options '{"copilot":{"channel":"prerelease"}}'
    [ "$status" -eq 0 ]
    [ "$(jq length "$WORK/results.json")" -eq 1 ]
    [ "$(jq -r '.[0] | [.target,.status,.previousVersion,.resultingVersion] | join(",")' "$WORK/results.json")" = cli:copilot,Unchanged,1.0.130-12,1.0.130-12 ]
    grep -qx 'copilot:update prerelease' "$CALL_LOG"
    ! grep -q '^copilot:plugin update' "$CALL_LOG"
}

@test "copilot failures remain failed and honor fail-fast" {
    stub copilot 'case "$1 $2" in
        "--version ") echo "GitHub Copilot CLI 1.0.0.";;
        "plugin list") echo "[{\"name\":\"demo\",\"marketplace\":\"mkt\",\"version\":\"0.1.0\",\"enabled\":true,\"source\":\"marketplace\"}]";;
        "update stable") echo "network error" >&2; exit 42;;
        "plugin update") exit 0;;
        *) exit 99;;
    esac'
    run aggregate --provider copilot --stop-on-failure
    [ "$status" -ne 0 ]
    [ "$(jq length "$WORK/results.json")" -eq 1 ]
    [ "$(jq -r '.[0].status' "$WORK/results.json")" = Failed ]
    ! grep -q '^copilot:plugin update' "$CALL_LOG"
}

@test "rustup previews installed toolchains and observes post-update rustc versions" {
    stub rustup 'case "$1" in
        toolchain) printf "stable-x86_64-unknown-linux-gnu (default)\nnightly-x86_64-unknown-linux-gnu\n";;
        run)
            case "$2" in
                stable-x86_64-unknown-linux-gnu)
                    if [[ -f "$WORK/updated_stable" ]]; then echo "rustc 1.85.0 (222222222 2025-02-20)"; else echo "rustc 1.84.1 (111111111 2025-01-27)"; fi;;
                nightly-x86_64-unknown-linux-gnu)
                    echo "rustc 1.86.0-nightly (333333333 2025-02-20)";;
                *) exit 99;;
            esac;;
        update) [[ "$2" != stable-x86_64-unknown-linux-gnu ]] || touch "$WORK/updated_stable";;
        *) exit 99;;
    esac'
    run aggregate --provider rustup --dry-run
    [ "$status" -eq 0 ]
    [ "$(jq -r 'map(.target)|join(",")' "$WORK/results.json")" = toolchain:stable-x86_64-unknown-linux-gnu,toolchain:nightly-x86_64-unknown-linux-gnu ]
    [ "$(jq -r 'map(.status)|join(",")' "$WORK/results.json")" = Preview,Preview ]
    ! grep -q '^rustup:update' "$CALL_LOG"
    run aggregate --provider rustup
    [ "$status" -eq 0 ]
    [ "$(jq -r '.[0] | [.status,.previousVersion,.resultingVersion] | join("|")' "$WORK/results.json")" = 'Updated|1.84.1 (111111111 2025-01-27)|1.85.0 (222222222 2025-02-20)' ]
    [ "$(jq -r '.[1].status' "$WORK/results.json")" = Unchanged ]
    grep -qx 'rustup:update stable-x86_64-unknown-linux-gnu' "$CALL_LOG"
    grep -qx 'rustup:update nightly-x86_64-unknown-linux-gnu' "$CALL_LOG"
}

@test "cargo prefers per-crate cargo-install-update when available including git installs" {
    stub cargo-install-update 'exit 0'
    stub cargo 'case "$1" in
        install)
            if [[ "$2" == --list ]]; then
                rg_v=14.1.0; [[ ! -f "$WORK/updated_rg" ]] || rg_v=14.1.1
                rev=aaaa1111; [[ ! -f "$WORK/updated_fork" ]] || rev=bbbb2222
                printf "ripgrep v%s:\n    rg\nmy-fork v0.3.0 (https://github.com/example/fork#%s):\n    my-fork\n" "$rg_v" "$rev"
            else exit 99; fi;;
        install-update)
            case "$2" in
                ripgrep) touch "$WORK/updated_rg";;
                my-fork) touch "$WORK/updated_fork";;
                *) exit 99;;
            esac;;
        *) exit 99;;
    esac'
    run aggregate --provider cargo --dry-run
    [ "$status" -eq 0 ]
    [ "$(jq -r 'map(.target)|join(",")' "$WORK/results.json")" = crate:ripgrep,crate:my-fork ]
    [ "$(jq -r 'map(.status)|join(",")' "$WORK/results.json")" = Preview,Preview ]
    ! grep -q '^cargo:install-update' "$CALL_LOG"
    run aggregate --provider cargo
    [ "$status" -eq 0 ]
    [ "$(jq -r '.[0] | [.status,.previousVersion,.resultingVersion] | join(",")' "$WORK/results.json")" = Updated,14.1.0,14.1.1 ]
    [ "$(jq -r '.[1] | [.status,.previousVersion,.resultingVersion] | join(",")' "$WORK/results.json")" = Updated,0.3.0+aaaa1111,0.3.0+bbbb2222 ]
    grep -qx 'cargo:install-update ripgrep' "$CALL_LOG"
    grep -qx 'cargo:install-update my-fork' "$CALL_LOG"
    ! grep -q '^cargo:install -q' "$CALL_LOG"
}

@test "cargo fallback updates crates.io installs and skips git and local-path installs" {
    # Ensure cargo-install-update is absent from PATH even if installed on the host.
    local clean_path="$WORK/bin:$REPO_ROOT/bin" dir
    IFS=: read -ra dirs <<< "$PATH"
    for dir in "${dirs[@]}"; do
        [[ -z "$dir" || "$dir" == "$WORK/bin" || "$dir" == "$REPO_ROOT/bin" ]] && continue
        [[ -x "$dir/cargo-install-update" ]] && continue
        clean_path+=":$dir"
    done
    PATH="$clean_path"
    stub cargo 'case "$1" in
        install)
            if [[ "$2" == --list ]]; then
                rg_v=14.1.0; [[ ! -f "$WORK/updated_rg" ]] || rg_v=14.1.1
                printf "ripgrep v%s:\n    rg\nlocal-tool v0.1.0 (/tmp/local-tool):\n    local-tool\ngit-tool v0.2.0 (https://github.com/example/git-tool#abcdef12):\n    git-tool\n" "$rg_v"
            elif [[ "$2" == -q && "$3" == ripgrep ]]; then
                touch "$WORK/updated_rg"
            else exit 99; fi;;
        *) exit 99;;
    esac'
    run aggregate --provider cargo
    [ "$status" -eq 0 ]
    [ "$(jq -r 'map(.target)|join(",")' "$WORK/results.json")" = crate:ripgrep,crate:local-tool,crate:git-tool ]
    [ "$(jq -r 'map(.status)|join(",")' "$WORK/results.json")" = Updated,Skipped,Skipped ]
    [ "$(jq -r '.[0] | [.previousVersion,.resultingVersion] | join(",")' "$WORK/results.json")" = 14.1.0,14.1.1 ]
    grep -qx 'cargo:install -q ripgrep' "$CALL_LOG"
    ! grep -q 'local-tool\|git-tool' "$CALL_LOG"
}

@test "cargo failed update and unrecognized inventory remain failed" {
    stub cargo 'case "$1" in install) if [[ "$2" == --list ]]; then echo "malformed line"; else exit 99; fi;; esac'
    run aggregate --provider cargo
    [ "$status" -ne 0 ]
    [ "$(jq -r '.[0].status' "$WORK/results.json")" = Failed ]
    stub cargo-install-update 'exit 0'
    stub cargo 'case "$1" in install) printf "ripgrep v14.1.0:\n    rg\n";; install-update) echo "build failed" >&2; exit 42;; esac'
    run aggregate --provider cargo
    [ "$status" -ne 0 ]
    [ "$(jq -r '.[0].status' "$WORK/results.json")" = Failed ]
}

@test "apt is omitted from default run and previews read-only without sudo when opted in" {
    stub npm 'echo "{}"'
    stub pip 'echo "[]"'
    stub dotnet 'exit 0'
    stub uv '[[ "$1" != pip ]] || echo "[]"'
    stub code 'exit 0'
    stub copilot 'case "$1" in --version) echo "GitHub Copilot CLI 1.0.0.";; plugin) echo "[]";; update) exit 0;; esac'
    stub rustup 'echo "no installed toolchains"'
    stub cargo 'exit 0'
    run aggregate
    [ "$status" -eq 0 ]
    [ "$(jq -r 'map(.provider)|join(",")' "$WORK/results.json")" = npm,pip,dotnet,uv,vscode,psresource,copilot,rustup,cargo ]
    ! grep -q '^apt-get:\|^sudo:' "$CALL_LOG"

    stub apt-get 'case "$1 $2" in
        "--simulate full-upgrade")
            printf "NOTE: This is only a simulation!\nInst curl [7.88.1-1] (7.88.1-2 Debian-Security:12/stable [amd64])\nInst libnew1 (1.0-1 Debian:12/stable [amd64])\n";;
        *) exit 99;;
    esac'
    SHM_EUID=1000 run aggregate --provider apt --dry-run
    [ "$status" -eq 0 ]
    [ "$(jq -r '.[0] | [.provider,.target,.status] | join(",")' "$WORK/results.json")" = apt,system:apt,Preview ]
    [ "$(jq -r '.[0].previousInventory | map(.name + ":" + (.version // "new") + "->" + .proposedVersion) | join(",")' "$WORK/results.json")" = 'curl:7.88.1-1->7.88.1-2,libnew1:new->1.0-1' ]
    ! grep -q '^sudo:' "$CALL_LOG"
    ! grep -q '^apt-get:update' "$CALL_LOG"
}

@test "apt escalates with sudo when non-root and runs directly when root" {
    stub apt-get 'case "$1 $2" in
        "--simulate full-upgrade")
            if [[ ! -f "$WORK/upgraded" ]]; then
                echo "Inst curl [7.88.1-1] (7.88.1-2 Debian-Security:12/stable [amd64])"
            fi;;
        "update -qq") touch "$WORK/cache_refreshed";;
        "full-upgrade -yqq") touch "$WORK/upgraded";;
        *) exit 99;;
    esac'
    stub sudo 'while [[ "$1" != -- ]]; do shift; done; shift; "$@"'
    SHM_EUID=1000 run aggregate --provider apt
    [ "$status" -eq 0 ]
    [ "$(jq -r '.[0] | [.target,.status] | join(",")' "$WORK/results.json")" = system:apt,Updated ]
    [ "$(jq -r '.[0].previousInventory | length' "$WORK/results.json")" -eq 1 ]
    [ "$(jq -r '.[0].resultingInventory | length' "$WORK/results.json")" -eq 0 ]
    grep -qx 'sudo:-- env DEBIAN_FRONTEND=noninteractive apt-get update -qq' "$CALL_LOG"
    grep -qx 'sudo:-- env DEBIAN_FRONTEND=noninteractive apt-get full-upgrade -yqq --autoremove' "$CALL_LOG"

    : > "$CALL_LOG"
    rm -f "$WORK/upgraded"
    stub apt-get 'case "$1 $2" in
        "--simulate upgrade") [[ -f "$WORK/upgraded" ]] || echo "Inst curl [1] (2 Debian [amd64])";;
        "update -qq") exit 0;;
        "upgrade -yqq") touch "$WORK/upgraded";;
        *) exit 99;;
    esac'
    SHM_EUID=0 run aggregate --provider apt --options '{"apt":{"fullUpgrade":false,"autoremove":false}}'
    [ "$status" -eq 0 ]
    ! grep -q '^sudo:' "$CALL_LOG"
    grep -qx 'apt-get:update -qq' "$CALL_LOG"
    grep -qx 'apt-get:upgrade -yqq' "$CALL_LOG"
}

@test "apt nonInteractive uses sudo -n and surfaces elevation failures cleanly" {
    stub apt-get '[[ "$1" == --simulate ]] || exit 99'
    stub sudo 'echo "sudo: a password is required" >&2; exit 1'
    SHM_EUID=1000 run aggregate --provider apt --options '{"apt":{"nonInteractive":true}}'
    [ "$status" -ne 0 ]
    [ "$(jq -r '.[0].status' "$WORK/results.json")" = Failed ]
    grep -qx 'sudo:-n -- env DEBIAN_FRONTEND=noninteractive apt-get update -qq' "$CALL_LOG"

    run bash -c '
        source "$REPO_ROOT/lib/common.sh"; source "$REPO_ROOT/lib/utils/package-validation.sh"
        source "$REPO_ROOT/lib/packages/core.sh"; source "$REPO_ROOT/lib/packages/providers.sh"
        source "$REPO_ROOT/lib/packages/apt.sh"
        SHM_EUID=1000
        have_cmd() { [[ "$1" == apt-get ]]; }
        packages_run "{}" apt > "$WORK/nosudo.json"
    '
    [ "$status" -eq 0 ]
    [ "$(jq -r '.status' "$WORK/nosudo.json")" = Skipped ]
}

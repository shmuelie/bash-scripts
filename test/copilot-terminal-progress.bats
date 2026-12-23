#!/usr/bin/env bats
# copilot-terminal-progress.bats — unit tests for OSC 9;4 terminal progress
# launch environment overrides in copilot-launch-plan and start-copilot.

setup() {
    REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    WORK="$(mktemp -d)"
    export COPILOT_HOME="$WORK/.copilot"
    mkdir -p "$COPILOT_HOME/session-state" "$WORK/bin"

    cat > "$WORK/bin/copilot" <<'EOF'
#!/usr/bin/env bash
printf 'WT_SESSION=%s\nCOPILOT_MULTIPLEXER=%s\n' "${WT_SESSION:-}" "${COPILOT_MULTIPLEXER:-}" > "$COPILOT_ENV_LOG"
exit 0
EOF
    chmod +x "$WORK/bin/copilot"

    cat > "$WORK/bin/tmux" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
    show-environment)
        [[ -n "${FAKE_TMUX_SHOW_ENV:-}" ]] && { printf '%s\n' "$FAKE_TMUX_SHOW_ENV"; exit 0; }
        exit 1 ;;
    display-message)
        [[ -n "${FAKE_TMUX_CLIENT_INFO:-}" ]] && { printf '%s\n' "$FAKE_TMUX_CLIENT_INFO"; exit 0; }
        exit 1 ;;
    *) exit 1 ;;
esac
EOF
    chmod +x "$WORK/bin/tmux"

    export COPILOT_ENV_LOG="$WORK/env.log"
    export PATH="$WORK/bin:$REPO_ROOT/bin:$PATH"

    unset TMUX WT_SESSION COPILOT_MULTIPLEXER SHM_COPILOT_TERMINAL_PROGRESS
    unset TERM_PROGRAM KITTY_WINDOW_ID GHOSTTY_RESOURCES_DIR WEZTERM_PANE WEZTERM_EXECUTABLE ALACRITTY_WINDOW_ID ALACRITTY_SOCKET
    unset FAKE_TMUX_SHOW_ENV FAKE_TMUX_CLIENT_INFO
}

teardown() {
    [[ -z "${WORK:-}" ]] || rm -rf -- "$WORK"
}

@test "auto mode outside tmux emits no env overrides even when WT_SESSION is present" {
    run copilot-launch-plan --no-resume --json
    [ "$status" -eq 0 ]
    [ "$(jq -c '.env' <<< "$output")" = '{}' ]

    WT_SESSION="existing-guid" run copilot-launch-plan --no-resume --json
    [ "$status" -eq 0 ]
    [ "$(jq -c '.env' <<< "$output")" = '{}' ]
}

@test "auto mode inside tmux activates when WT_SESSION is in shell env and preserves its value" {
    TMUX="/tmp/tmux-1000/default,123,0" WT_SESSION="wt-guid-123" \
        run copilot-launch-plan --no-resume --json
    [ "$status" -eq 0 ]
    [ "$(jq -c '.env' <<< "$output")" = '{"WT_SESSION":"wt-guid-123","COPILOT_MULTIPLEXER":"none"}' ]
}

@test "auto mode inside tmux pulls WT_SESSION from tmux show-environment" {
    TMUX="/tmp/tmux-1000/default,123,0" FAKE_TMUX_SHOW_ENV="WT_SESSION=forwarded-guid" \
        run copilot-launch-plan --no-resume --json
    [ "$status" -eq 0 ]
    [ "$(jq -c '.env' <<< "$output")" = '{"WT_SESSION":"forwarded-guid","COPILOT_MULTIPLEXER":"none"}' ]
}

@test "auto mode inside tmux activates on progressbar feature for generic xterm clients" {
    TMUX="/tmp/tmux-1000/default,123,0" \
        FAKE_TMUX_SHOW_ENV="-WT_SESSION" \
        FAKE_TMUX_CLIENT_INFO="xterm-256color||256,RGB,clipboard,progressbar,sync" \
        run copilot-launch-plan --no-resume --json
    [ "$status" -eq 0 ]
    [ "$(jq -c '.env' <<< "$output")" = '{"WT_SESSION":"1","COPILOT_MULTIPLEXER":"none"}' ]
}

@test "auto mode inside tmux does not trigger progressbar override for non-WT recognized terminals" {
    # Non-empty client_termtype (e.g. kitty/ghostty/wezterm XTVERSION)
    TMUX="/tmp/tmux-1000/default,123,0" \
        FAKE_TMUX_CLIENT_INFO="xterm-256color|kitty(0.39.0)|256,RGB,progressbar" \
        run copilot-launch-plan --no-resume --json
    [ "$status" -eq 0 ]
    [ "$(jq -c '.env' <<< "$output")" = '{}' ]

    # xterm-kitty termname
    TMUX="/tmp/tmux-1000/default,123,0" \
        FAKE_TMUX_CLIENT_INFO="xterm-kitty||256,RGB,progressbar" \
        run copilot-launch-plan --no-resume --json
    [ "$status" -eq 0 ]
    [ "$(jq -c '.env' <<< "$output")" = '{}' ]

    # Outer TERM_PROGRAM / KITTY_WINDOW_ID
    TMUX="/tmp/tmux-1000/default,123,0" TERM_PROGRAM="WezTerm" \
        FAKE_TMUX_CLIENT_INFO="xterm-256color||256,RGB,progressbar" \
        run copilot-launch-plan --no-resume --json
    [ "$status" -eq 0 ]
    [ "$(jq -c '.env' <<< "$output")" = '{}' ]

    TMUX="/tmp/tmux-1000/default,123,0" KITTY_WINDOW_ID="1" \
        FAKE_TMUX_CLIENT_INFO="xterm-256color||256,RGB,progressbar" \
        run copilot-launch-plan --no-resume --json
    [ "$status" -eq 0 ]
    [ "$(jq -c '.env' <<< "$output")" = '{}' ]
}

@test "auto mode respects existing COPILOT_MULTIPLEXER while --terminal-progress overrides it" {
    TMUX="/tmp/tmux-1000/default,123,0" WT_SESSION="wt-guid" COPILOT_MULTIPLEXER="tmux" \
        run copilot-launch-plan --no-resume --json
    [ "$status" -eq 0 ]
    [ "$(jq -c '.env' <<< "$output")" = '{}' ]

    TMUX="/tmp/tmux-1000/default,123,0" WT_SESSION="wt-guid" COPILOT_MULTIPLEXER="tmux" \
        run copilot-launch-plan --no-resume --terminal-progress --json
    [ "$status" -eq 0 ]
    [ "$(jq -c '.env' <<< "$output")" = '{"WT_SESSION":"wt-guid","COPILOT_MULTIPLEXER":"none"}' ]
}

@test "--terminal-progress works outside and inside tmux and preserves WT_SESSION" {
    run copilot-launch-plan --no-resume --terminal-progress --json
    [ "$status" -eq 0 ]
    [ "$(jq -c '.env' <<< "$output")" = '{"WT_SESSION":"1"}' ]

    WT_SESSION="keep-me" run copilot-launch-plan --no-resume --terminal-progress --json
    [ "$status" -eq 0 ]
    [ "$(jq -c '.env' <<< "$output")" = '{"WT_SESSION":"keep-me"}' ]

    TMUX="/tmp/tmux-1000/default,123,0" run copilot-launch-plan --no-resume --terminal-progress --json
    [ "$status" -eq 0 ]
    [ "$(jq -c '.env' <<< "$output")" = '{"WT_SESSION":"1","COPILOT_MULTIPLEXER":"none"}' ]
}

@test "--no-terminal-progress takes precedence over --terminal-progress, auto, and env var" {
    TMUX="/tmp/tmux-1000/default,123,0" WT_SESSION="wt-guid" SHM_COPILOT_TERMINAL_PROGRESS="on" \
        run copilot-launch-plan --no-resume --terminal-progress --no-terminal-progress --json
    [ "$status" -eq 0 ]
    [ "$(jq -c '.env' <<< "$output")" = '{}' ]
}

@test "SHM_COPILOT_TERMINAL_PROGRESS supports on/off/auto and rejects invalid values" {
    SHM_COPILOT_TERMINAL_PROGRESS="on" run copilot-launch-plan --no-resume --json
    [ "$status" -eq 0 ]
    [ "$(jq -c '.env' <<< "$output")" = '{"WT_SESSION":"1"}' ]

    TMUX="/tmp/tmux-1000/default,123,0" WT_SESSION="wt-guid" SHM_COPILOT_TERMINAL_PROGRESS="off" \
        run copilot-launch-plan --no-resume --json
    [ "$status" -eq 0 ]
    [ "$(jq -c '.env' <<< "$output")" = '{}' ]

    SHM_COPILOT_TERMINAL_PROGRESS="bogus" run copilot-launch-plan --no-resume --json
    [ "$status" -ne 0 ]
    [[ "$output" == *"Invalid SHM_COPILOT_TERMINAL_PROGRESS"* ]]
}

@test "passthrough commands skip terminal progress env overrides" {
    TMUX="/tmp/tmux-1000/default,123,0" WT_SESSION="wt-guid" \
        run copilot-launch-plan --terminal-progress update --json
    [ "$status" -eq 0 ]
    [ "$(jq -c '{passthrough, env}' <<< "$output")" = '{"passthrough":true,"env":{}}' ]
}

@test "start-copilot surfaces env in --passthru and --dry-run and passes env to copilot" {
    TMUX="/tmp/tmux-1000/default,123,0" WT_SESSION="wt-guid" \
        run start-copilot --no-resume --passthru
    [ "$status" -eq 0 ]
    [[ "$output" == *"Env: WT_SESSION=wt-guid COPILOT_MULTIPLEXER=none"* ]]

    TMUX="/tmp/tmux-1000/default,123,0" WT_SESSION="wt-guid" \
        run start-copilot --no-resume --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"What if: Execute: WT_SESSION=wt-guid COPILOT_MULTIPLEXER=none "* ]]

    TMUX="/tmp/tmux-1000/default,123,0" WT_SESSION="wt-guid" \
        run start-copilot --no-resume
    [ "$status" -eq 0 ]
    [ "$(cat "$COPILOT_ENV_LOG")" = $'WT_SESSION=wt-guid\nCOPILOT_MULTIPLEXER=none' ]
}

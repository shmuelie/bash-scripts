#!/usr/bin/env bats

setup() {
    REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    WORK="$BATS_TEST_TMPDIR/resurrect"
    mkdir -p "$WORK/bin" "$WORK/proc" "$WORK/copilot/session-state" "$WORK/resurrect"
    export REPO_ROOT WORK
    export COPILOT_HOME="$WORK/copilot"
    export SHM_PROC_ROOT="$WORK/proc"
    export PATH="$WORK/bin:$REPO_ROOT/bin:$PATH"
}

# Helper to fabricate a fake /proc/<pid> entry with NUL-separated cmdline and stat.
make_fake_proc() {
    local pid="$1" ppid="$2" comm="$3"
    shift 3
    mkdir -p "$WORK/proc/$pid"
    printf '%s\n' "$comm" > "$WORK/proc/$pid/comm"
    printf '%s (%s) S %s 1 1 0 -1 0\n' "$pid" "$comm" "$ppid" > "$WORK/proc/$pid/stat"
    if [[ $# -gt 0 ]]; then
        printf '%s\0' "$@" > "$WORK/proc/$pid/cmdline"
    else
        : > "$WORK/proc/$pid/cmdline"
    fi
}

make_fake_tmux() {
    local pane_lines="$1"
    cat > "$WORK/bin/tmux" <<EOF
#!/usr/bin/env bash
if [[ "\$1" == "list-panes" ]]; then
    cat <<'PANES'
$pane_lines
PANES
    exit 0
fi
exit 0
EOF
    chmod +x "$WORK/bin/tmux"
}

@test "tmux-resurrect-copilot-save distinguishes duplicate-CWD panes and preserves empty pane_title" {
    local s1="11111111-1111-1111-1111-111111111111"
    local s2="22222222-2222-2222-2222-222222222222"
    mkdir -p "$COPILOT_HOME/session-state/$s1" "$COPILOT_HOME/session-state/$s2"
    touch "$COPILOT_HOME/session-state/$s1/inuse.1003.lock"
    touch "$COPILOT_HOME/session-state/$s2/inuse.2002.lock"

    # Pane 0: bash(1001) -> start-copilot(1002) -> copilot(1003)
    make_fake_proc 1001 1 bash /bin/bash
    make_fake_proc 1002 1001 start-copilot bash /usr/local/bin/start-copilot --no-resume --model claude-sonnet-5 --remote --no-allow-all -p "one shot" "extra prompt"
    make_fake_proc 1003 1002 copilot /usr/local/bin/copilot --allow-all --model claude-sonnet-5

    # Pane 1: bash(2001) -> raw node copilot(2002) in the SAME CWD
    make_fake_proc 2001 1 bash /bin/bash
    make_fake_proc 2002 2001 node /usr/bin/node /usr/lib/node_modules/@github/copilot/index.js --continue --agent reviewer --mode plan -i "hello"

    # Pane 2: unrelated shell pane (3001)
    make_fake_proc 3001 1 bash /bin/bash

    make_fake_tmux "$(printf 'work\t0\t0\t1001\nwork\t0\t1\t2001\nwork\t0\t2\t3001')"

    local snapshot="$WORK/resurrect/tmux_resurrect.txt"
    {
        printf 'pane\twork\t0\t1\t:*\t0\t\t:/tmp/shared-repo\t1\tcopilot\t:start-copilot --no-resume\n'
        printf 'pane\twork\t0\t1\t:*\t1\t\t:/tmp/shared-repo\t0\tnode\t:copilot --continue\n'
        printf 'pane\twork\t0\t1\t:*\t2\tshell title\t:/tmp/shared-repo\t0\tbash\t:\n'
        printf 'window\twork\t0\t:main\t1\t:*\tabcd\n'
        printf 'state\twork\t\n'
    } > "$snapshot"

    run tmux-resurrect-copilot-save "$snapshot"
    [ "$status" -eq 0 ]

    # Verify pane 0 (start-copilot, delay 0 -> omitted, stripped --no-resume / -p / positional prompt, preserved flags, empty pane_title intact)
    local line0 line1 line2 line3
    line0="$(sed -n '1p' "$snapshot")"
    line1="$(sed -n '2p' "$snapshot")"
    line2="$(sed -n '3p' "$snapshot")"
    line3="$(sed -n '4p' "$snapshot")"

    local expected0
    expected0="$(printf 'pane\twork\t0\t1\t:*\t0\t\t:/tmp/shared-repo\t1\ttmux-restore-copilot\t:tmux-restore-copilot --session-id %s --mode start-copilot -- --model claude-sonnet-5 --remote --no-allow-all' "$s1")"
    [ "$line0" = "$expected0" ]

    # Verify pane 1 (raw copilot, default 2s stagger delay on second pane, stripped --continue and -i, preserved --agent and --mode)
    local expected1
    expected1="$(printf 'pane\twork\t0\t1\t:*\t1\t\t:/tmp/shared-repo\t0\ttmux-restore-copilot\t:tmux-restore-copilot --session-id %s --mode copilot --delay 2 -- --agent reviewer --mode plan' "$s2")"
    [ "$line1" = "$expected1" ]

    # Unrelated pane and window rows remain untouched.
    [ "$line2" = "$(printf 'pane\twork\t0\t1\t:*\t2\tshell title\t:/tmp/shared-repo\t0\tbash\t:')" ]
    [ "$line3" = "$(printf 'window\twork\t0\t:main\t1\t:*\tabcd')" ]
}

@test "tmux-resurrect-copilot-save strips conflicting = flags and respects --delay 0 and --dry-run" {
    local s1="33333333-3333-3333-3333-333333333333"
    local s2="44444444-4444-4444-4444-444444444444"
    mkdir -p "$COPILOT_HOME/session-state/$s1" "$COPILOT_HOME/session-state/$s2"
    touch "$COPILOT_HOME/session-state/$s1/inuse.4002.lock"
    touch "$COPILOT_HOME/session-state/$s2/inuse.5002.lock"

    make_fake_proc 4001 1 bash /bin/bash
    make_fake_proc 4002 4001 start-copilot /usr/local/bin/start-copilot --resume-latest --resume-session=old-id --session-id=bad --prompt=hi --model=gpt-5 -- --resume old2 --model=gpt-5
    make_fake_proc 4003 4002 copilot /usr/local/bin/copilot
    mv "$COPILOT_HOME/session-state/$s1/inuse.4002.lock" "$COPILOT_HOME/session-state/$s1/inuse.4003.lock"

    make_fake_proc 5001 1 bash /bin/bash
    make_fake_proc 5002 5001 copilot /usr/local/bin/copilot --resume=old-id --model fast

    make_fake_tmux "$(printf 'dev\t1\t0\t4001\ndev\t1\t1\t5001')"

    local snapshot="$WORK/resurrect/snap.txt"
    {
        printf 'pane\tdev\t1\t1\t:*\t0\t\t:/tmp/a\t1\tcopilot\t:start-copilot\n'
        printf 'pane\tdev\t1\t1\t:*\t1\t\t:/tmp/b\t0\tcopilot\t:copilot\n'
    } > "$snapshot"
    local orig
    orig="$(cat "$snapshot")"

    # Dry-run previews without modifying file
    run tmux-resurrect-copilot-save --dry-run --delay 0 "$snapshot"
    [ "$status" -eq 0 ]
    [[ "$output" == *"What if: Rewrite pane dev:1.0"* ]]
    [ "$(cat "$snapshot")" = "$orig" ]

    # Real run with --delay 0 omits --delay on both panes
    run tmux-resurrect-copilot-save --delay 0 "$snapshot"
    [ "$status" -eq 0 ]
    local l0 l1
    l0="$(sed -n '1p' "$snapshot")"
    l1="$(sed -n '2p' "$snapshot")"
    [[ "$l0" != *"--delay"* ]]
    [[ "$l1" != *"--delay"* ]]
    [[ "$l0" == *"-- --model=gpt-5 -- --model=gpt-5" ]]
    [[ "$l0" != *"--resume-latest"* ]]
    [[ "$l0" != *"--resume-session"* ]]
    [[ "$l0" != *"--session-id=bad"* ]]
    [[ "$l0" != *"--prompt=hi"* ]]
    [[ "$l1" == *"--mode copilot -- --model fast" ]]
    [[ "$l1" != *"old-id"* ]]
}

@test "tmux-resurrect-copilot-save follows last symlink atomically without replacing symlink" {
    local s1="55555555-5555-5555-5555-555555555555"
    mkdir -p "$COPILOT_HOME/session-state/$s1"
    touch "$COPILOT_HOME/session-state/$s1/inuse.6002.lock"
    make_fake_proc 6001 1 bash /bin/bash
    make_fake_proc 6002 6001 copilot /usr/local/bin/copilot
    make_fake_tmux "$(printf 'main\t0\t0\t6001')"

    local real_snap="$WORK/resurrect/tmux_resurrect_20261229.txt"
    local link_snap="$WORK/resurrect/last"
    printf 'pane\tmain\t0\t1\t:*\t0\t\t:/tmp/a\t1\tcopilot\t:copilot\n' > "$real_snap"
    ln -s "$real_snap" "$link_snap"

    run tmux-resurrect-copilot-save "$link_snap"
    [ "$status" -eq 0 ]
    [ -L "$link_snap" ]
    [[ "$(cat "$real_snap")" == *"tmux-restore-copilot --session-id $s1 --mode copilot"* ]]
}

@test "tmux-restore-copilot cleans stale dead-PID and non-copilot locks then execs start-copilot" {
    local sid="66666666-6666-6666-6666-666666666666"
    mkdir -p "$COPILOT_HOME/session-state/$sid"
    # Dead PID (no /proc/99991) and reused PID running unrelated sleep process
    touch "$COPILOT_HOME/session-state/$sid/inuse.99991.lock"
    touch "$COPILOT_HOME/session-state/$sid/inuse.99992.lock"
    make_fake_proc 99992 1 sleep /bin/sleep 60

    cat > "$WORK/bin/start-copilot" <<'EOF'
#!/usr/bin/env bash
printf 'EXEC_START_COPILOT:%s\n' "$*"
EOF
    chmod +x "$WORK/bin/start-copilot"

    run tmux-restore-copilot --session-id "$sid" --mode start-copilot -- --model claude-sonnet-5 --remote
    [ "$status" -eq 0 ]
    [ ! -e "$COPILOT_HOME/session-state/$sid/inuse.99991.lock" ]
    [ ! -e "$COPILOT_HOME/session-state/$sid/inuse.99992.lock" ]
    [ "$output" = "EXEC_START_COPILOT:--resume-session $sid --model claude-sonnet-5 --remote" ]
}

@test "tmux-restore-copilot execs raw copilot when --mode copilot is selected" {
    local sid="77777777-7777-7777-7777-777777777777"
    mkdir -p "$COPILOT_HOME/session-state/$sid"

    cat > "$WORK/bin/copilot" <<'EOF'
#!/usr/bin/env bash
printf 'EXEC_COPILOT:%s\n' "$*"
EOF
    chmod +x "$WORK/bin/copilot"

    run tmux-restore-copilot --session-id "$sid" --mode copilot -- --agent reviewer
    [ "$status" -eq 0 ]
    [ "$output" = "EXEC_COPILOT:--resume $sid --agent reviewer" ]
}

@test "tmux-restore-copilot aborts cleanly to interactive shell when live copilot holds lock" {
    local sid="88888888-8888-8888-8888-888888888888"
    mkdir -p "$COPILOT_HOME/session-state/$sid"
    touch "$COPILOT_HOME/session-state/$sid/inuse.77771.lock"
    make_fake_proc 77771 1 copilot /usr/local/bin/copilot --resume "$sid"

    cat > "$WORK/bin/fake-shell" <<'EOF'
#!/usr/bin/env bash
printf 'FALLBACK_SHELL_STARTED\n'
EOF
    chmod +x "$WORK/bin/fake-shell"

    cat > "$WORK/bin/start-copilot" <<'EOF'
#!/usr/bin/env bash
printf 'SHOULD_NOT_LAUNCH\n'
exit 99
EOF
    chmod +x "$WORK/bin/start-copilot"

    run tmux-restore-copilot --session-id "$sid" --mode start-copilot --shell "$WORK/bin/fake-shell"
    [ "$status" -eq 0 ]
    [[ "$output" == *"already held by live copilot process 77771"* ]]
    [[ "$output" == *"FALLBACK_SHELL_STARTED"* ]]
    [[ "$output" != *"SHOULD_NOT_LAUNCH"* ]]
    # Live lock file must remain untouched
    [ -e "$COPILOT_HOME/session-state/$sid/inuse.77771.lock" ]
}

@test "tmux-restore-copilot falls back cleanly to interactive shell when session directory is missing" {
    local sid="99999999-9999-9999-9999-999999999999"

    cat > "$WORK/bin/fake-shell" <<'EOF'
#!/usr/bin/env bash
printf 'MISSING_SESSION_FALLBACK\n'
EOF
    chmod +x "$WORK/bin/fake-shell"

    run tmux-restore-copilot --session-id "$sid" --mode start-copilot --shell "$WORK/bin/fake-shell"
    [ "$status" -eq 0 ]
    [[ "$output" == *"no longer exists"* ]]
    [[ "$output" == *"MISSING_SESSION_FALLBACK"* ]]
}

@test "tmux-restore-copilot supports --dry-run and rejects invalid arguments" {
    local sid="aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"
    mkdir -p "$COPILOT_HOME/session-state/$sid"
    touch "$COPILOT_HOME/session-state/$sid/inuse.88881.lock"

    cat > "$WORK/bin/start-copilot" <<'EOF'
#!/usr/bin/env bash
printf 'SHOULD_NOT_RUN\n'
exit 99
EOF
    chmod +x "$WORK/bin/start-copilot"

    run tmux-restore-copilot --session-id "$sid" --delay 5 --dry-run -- --model fast
    [ "$status" -eq 0 ]
    [[ "$output" == *"What if: Remove stale lock file"* ]]
    [[ "$output" == *"What if: Sleep 5s"* ]]
    [[ "$output" == *"What if: exec"* ]]
    [ -e "$COPILOT_HOME/session-state/$sid/inuse.88881.lock" ]

    run tmux-restore-copilot --session-id "../escape"
    [ "$status" -ne 0 ]

    run tmux-restore-copilot --session-id "$sid" --mode invalid
    [ "$status" -ne 0 ]

    run tmux-restore-copilot --session-id "$sid" --delay -1
    [ "$status" -ne 0 ]
}

@test "tmux-resurrect-copilot-save captures /new session switch and safely quotes flags with spaces" {
    local old_sid="bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"
    local new_sid="cccccccc-cccc-cccc-cccc-cccccccccccc"
    mkdir -p "$COPILOT_HOME/session-state/$new_sid"
    touch "$COPILOT_HOME/session-state/$new_sid/inuse.7003.lock"

    make_fake_proc 7001 1 bash /bin/bash
    make_fake_proc 7002 7001 start-copilot bash /usr/local/bin/start-copilot --resume-session "$old_sid" --add-dir "/tmp/my dir" --model fast
    make_fake_proc 7003 7002 copilot /usr/local/bin/copilot
    make_fake_tmux "$(printf 'work\t0\t0\t7001')"

    local snapshot="$WORK/resurrect/switch.txt"
    printf 'pane\twork\t0\t1\t:*\t0\t\t:/tmp/repo\t1\tcopilot\t:start-copilot --resume-session %s\n' "$old_sid" > "$snapshot"

    run tmux-resurrect-copilot-save "$snapshot"
    [ "$status" -eq 0 ]

    local rewritten
    rewritten="$(cat "$snapshot")"
    [[ "$rewritten" == *"--session-id $new_sid --mode start-copilot -- --add-dir /tmp/my\\ dir --model fast" ]]
    [[ "$rewritten" != *"$old_sid"* ]]
}

@test "tmux-resurrect-copilot-save captures inuse.<pid>.hold-only sessions and deduplicates mixed lock/hold by mtime" {
    local hold_only="dddddddd-dddd-dddd-dddd-dddddddddddd"
    local older_lock="eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee"
    local newer_hold="ffffffff-ffff-ffff-ffff-ffffffffffff"
    mkdir -p \
        "$COPILOT_HOME/session-state/$hold_only" \
        "$COPILOT_HOME/session-state/$older_lock" \
        "$COPILOT_HOME/session-state/$newer_hold"

    # Pane 0: only has inuse.<pid>.hold (no .lock)
    touch "$COPILOT_HOME/session-state/$hold_only/inuse.8103.lock.ignore"
    touch "$COPILOT_HOME/session-state/$hold_only/inuse.8103.hold"
    make_fake_proc 8101 1 bash /bin/bash
    make_fake_proc 8102 8101 start-copilot bash /usr/local/bin/start-copilot --no-resume --model claude-sonnet-5
    make_fake_proc 8103 8102 copilot /usr/local/bin/copilot

    # Pane 1: has both an older .lock and a newer .hold for the same live PID
    touch -d '2026-01-01 00:00:00' "$COPILOT_HOME/session-state/$older_lock/inuse.8202.lock"
    touch -d '2026-01-02 00:00:00' "$COPILOT_HOME/session-state/$newer_hold/inuse.8202.hold"
    make_fake_proc 8201 1 bash /bin/bash
    make_fake_proc 8202 8201 copilot /usr/local/bin/copilot --agent reviewer

    make_fake_tmux "$(printf 'work\t0\t0\t8101\nwork\t0\t1\t8201')"

    local snapshot="$WORK/resurrect/hold.txt"
    {
        printf 'pane\twork\t0\t1\t:*\t0\t\t:/tmp/repo\t1\tcopilot\t:start-copilot --no-resume\n'
        printf 'pane\twork\t0\t1\t:*\t1\t\t:/tmp/repo\t0\tcopilot\t:copilot\n'
    } > "$snapshot"

    run tmux-resurrect-copilot-save "$snapshot"
    [ "$status" -eq 0 ]

    local line0 line1
    line0="$(sed -n '1p' "$snapshot")"
    line1="$(sed -n '2p' "$snapshot")"
    [[ "$line0" == *"--session-id $hold_only --mode start-copilot -- --model claude-sonnet-5" ]]
    [[ "$line1" == *"--session-id $newer_hold --mode copilot --delay 2 -- --agent reviewer" ]]
}

@test "tmux-restore-copilot guards live inuse.<pid>.hold and cleans stale .hold files" {
    local live_sid="12121212-1212-1212-1212-121212121212"
    local stale_sid="34343434-3434-3434-3434-343434343434"
    mkdir -p "$COPILOT_HOME/session-state/$live_sid" "$COPILOT_HOME/session-state/$stale_sid"

    # Live .hold guard
    touch "$COPILOT_HOME/session-state/$live_sid/inuse.8301.hold"
    make_fake_proc 8301 1 copilot /usr/local/bin/copilot --resume "$live_sid"

    cat > "$WORK/bin/fake-shell" <<'EOF'
#!/usr/bin/env bash
printf 'HOLD_LIVE_FALLBACK\n'
EOF
    chmod +x "$WORK/bin/fake-shell"

    cat > "$WORK/bin/start-copilot" <<'EOF'
#!/usr/bin/env bash
printf 'EXEC_START_COPILOT:%s\n' "$*"
EOF
    chmod +x "$WORK/bin/start-copilot"

    run tmux-restore-copilot --session-id "$live_sid" --mode start-copilot --shell "$WORK/bin/fake-shell"
    [ "$status" -eq 0 ]
    [[ "$output" == *"already held by live copilot process 8301"* ]]
    [[ "$output" == *"HOLD_LIVE_FALLBACK"* ]]
    [[ "$output" != *"EXEC_START_COPILOT"* ]]
    [ -e "$COPILOT_HOME/session-state/$live_sid/inuse.8301.hold" ]

    # Stale dead-PID .hold + reused non-copilot .hold + stale .lock all cleaned
    touch "$COPILOT_HOME/session-state/$stale_sid/inuse.98881.hold"
    touch "$COPILOT_HOME/session-state/$stale_sid/inuse.98882.hold"
    touch "$COPILOT_HOME/session-state/$stale_sid/inuse.98883.lock"
    make_fake_proc 98882 1 sleep /bin/sleep 60

    run tmux-restore-copilot --session-id "$stale_sid" --mode start-copilot
    [ "$status" -eq 0 ]
    [ ! -e "$COPILOT_HOME/session-state/$stale_sid/inuse.98881.hold" ]
    [ ! -e "$COPILOT_HOME/session-state/$stale_sid/inuse.98882.hold" ]
    [ ! -e "$COPILOT_HOME/session-state/$stale_sid/inuse.98883.lock" ]
    [ "$output" = "EXEC_START_COPILOT:--resume-session $stale_sid" ]
}

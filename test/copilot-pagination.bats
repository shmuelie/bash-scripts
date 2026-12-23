#!/usr/bin/env bats

setup() {
    REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    WORK="$REPO_ROOT/.test-pagination-$$-$BATS_TEST_NUMBER"
    mkdir -p "$WORK/home/session-state" "$WORK/project" "$WORK/bin"
    export COPILOT_HOME="$WORK/home" RECORD="$WORK/record"
    export GIT_CEILING_DIRECTORIES="$WORK" SHM_TTY_PATH="$WORK/input"
    printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$PWD" "$@" > "$RECORD"\n' > "$WORK/bin/copilot"
    chmod +x "$WORK/bin/copilot"
    export PATH="$WORK/bin:$REPO_ROOT/bin:$PATH"
    source "$REPO_ROOT/lib/common.sh"
    source "$REPO_ROOT/lib/copilot/copilot-common.sh"
    source "$REPO_ROOT/lib/copilot/session-selector.sh"
    cd "$WORK/project"
    rows=()
}

teardown() { cd "$REPO_ROOT"; rm -rf -- "$WORK"; }

candidates() {
    local count="$1" i id name branch
    rows=()
    for ((i = 1; i <= count; i++)); do
        printf -v id 'session-%03d' "$i"
        name="Task $i"; branch="branch/$i"
        rows+=("$id$SHM_FS$name$SHM_FS$PWD$SHM_FS$branch${SHM_FS}owner/repo${SHM_FS}2026-01-01${SHM_FS}2026-01-02${SHM_FS}3${SHM_FS}10$SHM_FS$COPILOT_HOME/session-state/$id")
    done
}

pick() {
    printf '%s' "$1" > "$SHM_TTY_PATH"
    copilot_paginated_picker rows > "$WORK/selection"
}

@test "first page exposes exactly 22 descriptive shortcut choices including final Z key" {
    candidates 23
    run pick $'Z\n'
    [ "$status" -eq 0 ]
    [ "$(cat "$WORK/selection")" = session-022 ]
    [[ "$output" == *'A - Task 1'* && "$output" == *'Z - Task 22'* ]]
    [[ "$output" != *'Task 23'* ]]
    [[ "$output" == *'M - Next page'* && "$output" != *'P - Previous page'* ]]
    [[ "$output" == *'N - New session'* && "$output" == *'C - Cancel'* ]]
}

@test "every candidate beyond available shortcuts remains reachable across bounded pages" {
    candidates 70
    run pick $'M\nM\nM\nE\n'
    [ "$status" -eq 0 ]
    [ "$(cat "$WORK/selection")" = session-070 ]
    [[ "$output" == *'Sessions 67-70 of 70 (page 4 of 4)'* ]]
    [[ "$output" == *'E - Task 70'* ]]
}

@test "previous navigation retains exact original identity and candidate ordering" {
    candidates 45
    run pick $'M\nM\nP\nP\nB\n'
    [ "$status" -eq 0 ]
    [ "$(cat "$WORK/selection")" = session-002 ]
    [[ "$output" == *'P - Previous page'* ]]
}

@test "new and cancel actions exist on every page and never implicitly select a session" {
    candidates 45
    local prefix action
    for prefix in '' $'M\n' $'M\nM\n'; do
        for action in N C; do
            run pick "$prefix$action"$'\n'
            if [[ "$action" == N ]]; then [ "$status" -eq 0 ]
            else [ "$status" -eq 130 ]; fi
            [ ! -s "$WORK/selection" ]
            [[ "$output" == *'N - New session'* && "$output" == *'C - Cancel'* ]]
        done
    done
}

@test "blank numeric and unavailable navigation input cannot supply an implicit default" {
    candidates 2
    run pick $'\n1\n22\nZ\nM\nP\nb\n'
    [ "$status" -eq 0 ]
    [ "$(cat "$WORK/selection")" = session-002 ]
    [[ "$output" == *'there is no default'* ]]
    run pick ''
    [ "$status" -eq 1 ]
    [ ! -s "$WORK/selection" ]
}

@test "help preserves full sanitized context and literal ampersands while labels truncate Unicode graphemes" {
    candidates 2
    local family='👨‍👩‍👧‍👦' long='' i
    for ((i = 0; i < 81; i++)); do long+="$family"; done
    rows[0]="first${SHM_FS}$long & full${SHM_FS}$PWD${SHM_FS}unique${SHM_FS}owner/repo${SHM_FS}${SHM_FS}2026-01-02${SHM_FS}3${SHM_FS}10${SHM_FS}/session/first"
    rows[1]="second${SHM_FS}Literal & text"$'\e[31m\u2028'"safe${SHM_FS}$PWD${SHM_FS}other${SHM_FS}owner/repo${SHM_FS}${SHM_FS}2026-01-02${SHM_FS}3${SHM_FS}10${SHM_FS}/session/second"
    run pick $'?A\nB\n'
    [ "$status" -eq 0 ]
    [ "$(cat "$WORK/selection")" = second ]
    [[ "$output" == *"Name: $long & full"* ]]
    [[ "$output" == *'Id: first'* && "$output" == *'Repository: owner/repo'* ]]
    [[ "$output" == *"Cwd: $PWD"* && "$output" == *'Events: 3'* ]]
    [[ "$output" == *'Literal & text [31m safe'* ]]
    [[ "$output" != *$'\e'* && "$output" != *$'\u2028'* ]]
    printf '%s\n' "${rows[@]}" | copilot_rows_json | node "$REPO_ROOT/lib/copilot/session-display.js" > "$WORK/display"
    node - "$WORK/display" "$family" <<'JS'
var data = require('fs').readFileSync(process.argv[2], 'utf8');
var label = JSON.parse(data)[0].label;
if (label !== process.argv[3].repeat(77) + '...') process.exit(1);
JS
}

@test "duplicate and truncated names get branch suffixes across the full candidate set only" {
    candidates 23
    rows[0]="first${SHM_FS}Duplicate${SHM_FS}$PWD${SHM_FS}branch/one${SHM_FS}owner/repo${SHM_FS}${SHM_FS}2026-01-02${SHM_FS}3${SHM_FS}10${SHM_FS}/session/first"
    rows[22]="last${SHM_FS}Duplicate${SHM_FS}$PWD${SHM_FS}branch/last${SHM_FS}owner/repo${SHM_FS}${SHM_FS}2026-01-02${SHM_FS}3${SHM_FS}10${SHM_FS}/session/last"
    run pick $'M\nA\n'
    [ "$status" -eq 0 ]
    [ "$(cat "$WORK/selection")" = last ]
    [[ "$output" == *'A - Duplicate (branch/one)'* ]]
    [[ "$output" == *'A - Duplicate (branch/last)'* ]]
    [[ "$output" != *'Task 2 (branch/2)'* ]]
    local long
    printf -v long '%081d' 0
    rows[0]="first${SHM_FS}${long}x${SHM_FS}$PWD${SHM_FS}one${SHM_FS}repo${SHM_FS}${SHM_FS}2026-01-02${SHM_FS}3${SHM_FS}10${SHM_FS}/session/first"
    rows[22]="last${SHM_FS}${long}y${SHM_FS}$PWD${SHM_FS}last${SHM_FS}repo${SHM_FS}${SHM_FS}2026-01-02${SHM_FS}3${SHM_FS}10${SHM_FS}/session/last"
    run pick $'M\nA\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *'... (one)'* && "$output" == *'... (last)'* ]]
}

@test "actual console input drives global select and launcher without native session access" {
    local i id
    for ((i = 1; i <= 23; i++)); do
        printf -v id 'session-%03d' "$i"
        mkdir -p "$COPILOT_HOME/session-state/$id"
        printf 'name: Task %s\ncwd: %s\nupdated_at: 2026-01-01\n' "$i" "$PWD" \
            > "$COPILOT_HOME/session-state/$id/workspace.yaml"
    done
    printf 'M\nA\n' > "$SHM_TTY_PATH"
    run copilot-session select
    [ "$status" -eq 0 ]
    grep -Fxq session-023 "$RECORD"
    rm "$RECORD"
    printf 'M\nA\n' > "$SHM_TTY_PATH"
    run copilot-launch-plan --json
    [ "$status" -eq 0 ]
    [[ "$output" == *session-023* ]]
    [ ! -e "$RECORD" ]
    printf 'M\nC\n' > "$SHM_TTY_PATH"
    run start-copilot
    [ "$status" -eq 130 ]
    [ ! -e "$RECORD" ]
    printf 'M\nN\n' > "$SHM_TTY_PATH"
    run copilot-session select
    [ "$status" -eq 0 ]
    ! grep -Fxq -- --resume "$RECORD"
}

@test "Node 12 display fallback retains combining emoji modifier flag and joined clusters" {
    node - "$REPO_ROOT/lib/copilot/session-display.js" <<'JS'
var fs = require('fs'), vm = require('vm');
['e\u0301', '👍🏽', '🇺🇸', '👨‍👩‍👧‍👦'].forEach(function (cluster) {
    var output = '';
    vm.runInNewContext(fs.readFileSync(process.argv[2], 'utf8'), {
        require: function () { return { readFileSync: function () {
            return JSON.stringify([{ name: cluster.repeat(81), branch: 'main' }]);
        } }; },
        Intl: {}, process: { stdout: { write: function (value) { output = value; } } }
    });
    if (JSON.parse(output)[0].label !== cluster.repeat(77) + '...') process.exit(1);
});
JS
}

@test "fzf receives all candidates in one scrollable fullscreen list and rejects forged lines" {
    candidates 45
    unset SHM_TTY_PATH
    export FZF_CALLS="$WORK/fzf-calls" FZF_INPUT="$WORK/fzf-input" FZF_ARGS="$WORK/fzf-args"
    export FZF_PREVIEW_PATH="$WORK/fzf-preview-path" FZF_PICK_LINE=$'44\t45 - Task 45'
    cat > "$WORK/bin/fzf" <<'EOF'
#!/usr/bin/env bash
printf 'call\n' >> "$FZF_CALLS"
printf '%s\n' "$@" > "$FZF_ARGS"
printf '%s\n' "${_SHM_PREVIEW_DIR:-}" > "$FZF_PREVIEW_PATH"
cat > "$FZF_INPUT"
if [[ -n "${FZF_STATUS:-}" ]]; then exit "$FZF_STATUS"; fi
printf '%s\n' "$FZF_PICK_LINE"
EOF
    chmod +x "$WORK/bin/fzf"
    run copilot_paginated_picker rows
    [ "$status" -eq 0 ]
    [ "$output" = session-045 ]
    [ "$(wc -l < "$FZF_CALLS")" -eq 1 ]
    grep -Fxq -- '--no-height' "$FZF_ARGS"
    grep -Fxq -- '--with-nth=2..' "$FZF_ARGS"
    grep -Fxq -- '--header=Sessions 1-45 of 45. Type to filter; no default selection.' "$FZF_ARGS"
    ! grep -Fq 'Id: session-' "$FZF_ARGS"
    ! grep -Fq 'Next page' "$FZF_INPUT"
    ! grep -Fq 'Previous page' "$FZF_INPUT"
    grep -Fxq $'0\t1 - Task 1' "$FZF_INPUT"
    grep -Fxq $'44\t45 - Task 45' "$FZF_INPUT"
    local pdir
    pdir="$(cat "$FZF_PREVIEW_PATH")"
    [ -n "$pdir" ]
    [ ! -e "$pdir" ]

    FZF_PICK_LINE=$'0\t1 - Forged session' run copilot_paginated_picker rows
    [ "$status" -eq 1 ]
    [[ "$output" == *'Invalid Copilot session selection'* ]]
    [ ! -e "$(cat "$FZF_PREVIEW_PATH")" ]

    FZF_STATUS=130 run copilot_paginated_picker rows
    [ "$status" -eq 130 ]
    [ ! -e "$(cat "$FZF_PREVIEW_PATH")" ]
}

@test "fzf without the start event opens help on Enter before accepting a session choice" {
    candidates 2
    unset SHM_TTY_PATH
    export FZF_OPENED="$WORK/fzf-opened"
    cat > "$WORK/bin/fzf" <<'EOF'
#!/usr/bin/env bash
for arg in "$@"; do
    if [[ "$arg" == --bind=start:* ]]; then
        printf 'unsupported key: start\n' >&2
        exit 2
    fi
done
mapfile -t options
if [[ ! -e "$FZF_OPENED" ]]; then
    touch "$FZF_OPENED"
    printf '%s\n' "${options[0]}"
else
    printf '%s\n' "${options[@]}" | grep -Fx $'1\t2 - Task 2'
fi
EOF
    chmod +x "$WORK/bin/fzf"
    run copilot_paginated_picker rows
    [ "$status" -eq 0 ]
    [[ "$output" == *'Name: Task 1'* && "$output" == *'Name: Task 2'* ]]
    [ "${lines[-1]}" = session-002 ]
}

@test "actual fzf accepts a descriptive choice through an explicit filter without a terminal" {
    have_cmd fzf || skip 'fzf is not installed'
    candidates 2
    unset SHM_TTY_PATH
    export FZF_DEFAULT_OPTS='--filter=^2'
    run copilot_paginated_picker rows
    [ "$status" -eq 0 ]
    [ "$output" = session-002 ]
}

@test "fzf chooses responsive preview-window layouts and serves safe per-key previews" {
    candidates 2
    unset SHM_TTY_PATH
    export FZF_ARGS="$WORK/fzf-args" FZF_PREV_OUT="$WORK/fzf-prev"
    cat > "$WORK/bin/fzf" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$FZF_ARGS"
preview_cmd=''
for arg in "$@"; do
    case "$arg" in
        --preview=*) preview_cmd="${arg#--preview=}" ;;
    esac
done
{
    printf '===HELP===\n'
    sh -c "${preview_cmd//\{1\}/help}"
    printf '===ITEM0===\n'
    sh -c "${preview_cmd//\{1\}/0}"
    printf '===NEW===\n'
    sh -c "${preview_cmd//\{1\}/new}"
    printf '===CANCEL===\n'
    sh -c "${preview_cmd//\{1\}/cancel}"
    printf '===BAD===\n'
    sh -c "${preview_cmd//\{1\}/'../etc/passwd'}"
} > "$FZF_PREV_OUT"
cat >/dev/null
printf '0\t1 - Task 1\n'
EOF
    chmod +x "$WORK/bin/fzf"

    LINES=30 COLUMNS=120 run copilot_paginated_picker rows
    [ "$status" -eq 0 ]
    grep -Fxq -- '--preview-window=right:45%:wrap' "$FZF_ARGS"
    grep -Fq 'Id: session-001' "$FZF_PREV_OUT"
    grep -Fq 'Full session details' "$FZF_PREV_OUT"
    grep -Fq 'Start a new Copilot session' "$FZF_PREV_OUT"
    grep -Fq 'Abort session selection' "$FZF_PREV_OUT"
    [ "$(awk '/^===BAD===/{f=1;next} f' "$FZF_PREV_OUT")" = "" ]

    LINES=24 COLUMNS=80 run copilot_paginated_picker rows
    [ "$status" -eq 0 ]
    grep -Fxq -- '--preview-window=down:40%:wrap' "$FZF_ARGS"

    LINES=10 COLUMNS=80 run copilot_paginated_picker rows
    [ "$status" -eq 0 ]
    grep -Fxq -- '--preview-window=down:40%:wrap:hidden' "$FZF_ARGS"
}

@test "console picker adapts page size to short terminal heights and keeps M/P navigation exact" {
    candidates 25
    LINES=12 COLUMNS=80 run pick $'M\nP\nA\n'
    [ "$status" -eq 0 ]
    [ "$(cat "$WORK/selection")" = session-001 ]
    [[ "$output" == *'Sessions 1-6 of 25 (page 1 of 5)'* ]]
    [[ "$output" == *'G - Task 6'* ]]
    [[ "$output" == *'Sessions 7-11 of 25 (page 2 of 5)'* ]]
    [[ "$output" == *'A - Task 7'* && "$output" == *'P - Previous page'* ]]

    LINES=12 COLUMNS=80 run pick $'M\nM\nM\nM\nE\n'
    [ "$status" -eq 0 ]
    [ "$(cat "$WORK/selection")" = session-025 ]
    [[ "$output" == *'Sessions 22-25 of 25 (page 5 of 5)'* ]]

    # Even on an extreme tiny terminal, at least 1 candidate is shown per page.
    candidates 3
    LINES=6 COLUMNS=80 run pick $'M\nM\nA\n'
    [ "$status" -eq 0 ]
    [ "$(cat "$WORK/selection")" = session-003 ]
    [[ "$output" == *'Sessions 1-1 of 3 (page 1 of 3)'* ]]
    [[ "$output" == *'Sessions 3-3 of 3 (page 3 of 3)'* ]]
}

@test "console picker packs pages with wrap-aware line counts for long and wide-Unicode labels" {
    local i id long_name
    rows=()
    for ((i = 1; i <= 15; i++)); do
        printf -v id 'session-%03d' "$i"
        long_name="Task $i $(printf '%065d' 0)"
        rows+=("$id$SHM_FS$long_name$SHM_FS$PWD${SHM_FS}main${SHM_FS}owner/repo${SHM_FS}2026-01-01${SHM_FS}2026-01-02${SHM_FS}3${SHM_FS}10$SHM_FS$COPILOT_HOME/session-state/$id")
    done
    # At 50 columns, each ~77-col line wraps to 2 rows and context wraps to 2 rows:
    # 24 - (2 context + 1 M + 1 N + 1 C + 1 ? + 1 prompt) = 17 rows -> 8 wrapped items per page.
    LINES=24 COLUMNS=50 run pick $'M\nP\nA\n'
    [ "$status" -eq 0 ]
    [ "$(cat "$WORK/selection")" = session-001 ]
    [[ "$output" == *'Sessions 1-8 of 15 (page 1 of 2)'* ]]
    [[ "$output" == *'Sessions 9-15 of 15 (page 2 of 2)'* ]]

    # Wide emoji clusters (width 2 each) also trigger wrap-aware packing.
    rows=()
    local wide=''
    for ((i = 0; i < 30; i++)); do wide+='👨‍👩‍👧‍👦'; done
    for ((i = 1; i <= 10; i++)); do
        printf -v id 'wide-%03d' "$i"
        rows+=("$id$SHM_FS$wide $i$SHM_FS$PWD${SHM_FS}main${SHM_FS}owner/repo${SHM_FS}2026-01-01${SHM_FS}2026-01-02${SHM_FS}3${SHM_FS}10$SHM_FS$COPILOT_HOME/session-state/$id")
    done
    LINES=16 COLUMNS=50 run pick $'M\nA\n'
    [ "$status" -eq 0 ]
    [ "$(cat "$WORK/selection")" = wide-005 ]
    [[ "$output" == *'Sessions 1-4 of 10 (page 1 of 3)'* ]]
}

@test "real tmux PTY renders visible fzf list and non-scrolling console pages on short terminals" {
    have_cmd tmux || skip 'tmux is required for PTY regression'
    have_cmd python3 || skip 'python3 is required for PTY regression'
    unset SHM_TTY_PATH
    run python3 - "$REPO_ROOT" "$WORK" <<'PY'
import os, shutil, subprocess, sys, tempfile, time

repo_root, work = sys.argv[1], sys.argv[2]

def run_tmux(rows, cols, cmd, keys_seq=None, wait_text=None):
    with tempfile.TemporaryDirectory() as d:
        sock = os.path.join(d, "s")
        env = dict(os.environ)
        env.pop("TMUX", None)
        subprocess.check_call(
            ["tmux", "-S", sock, "-f", "/dev/null", "new-session", "-d",
             "-x", str(cols), "-y", str(rows), "-s", "t", cmd],
            env=env
        )
        try:
            deadline = time.monotonic() + 10
            pane = ""
            while time.monotonic() < deadline:
                pane = subprocess.check_output(
                    ["tmux", "-S", sock, "capture-pane", "-t", "t:0.0", "-p"], env=env
                ).decode()
                if wait_text is None or wait_text in pane:
                    break
                time.sleep(0.05)
            captured = pane
            if keys_seq:
                for key in keys_seq:
                    subprocess.check_call(["tmux", "-S", sock, "send-keys", "-t", "t:0.0", key], env=env)
                    time.sleep(0.15)
                pane = subprocess.check_output(
                    ["tmux", "-S", sock, "capture-pane", "-t", "t:0.0", "-p"], env=env
                ).decode()
            return captured, pane
        finally:
            subprocess.run(["tmux", "-S", sock, "kill-server"], env=env,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)

# 1. Console fallback on 15x80 with 25 sessions: first line must not scroll off.
out_file = os.path.join(work, "console-sel")
console_cmd = f"""bash -c '
source "{repo_root}/lib/common.sh"
source "{repo_root}/lib/copilot/copilot-common.sh"
source "{repo_root}/lib/copilot/session-selector.sh"
rows=()
for i in $(seq 1 25); do
  printf -v id "session-%03d" "$i"
  rows+=("$id${{SHM_FS}}Task $i${{SHM_FS}}/tmp${{SHM_FS}}main${{SHM_FS}}owner/repo${{SHM_FS}}2026-01-01${{SHM_FS}}2026-01-02${{SHM_FS}}3${{SHM_FS}}10${{SHM_FS}}/tmp/$id")
done
SHM_TTY_PATH=/dev/tty copilot_paginated_picker rows > "{out_file}"
echo DONE
sleep 2
'"""
initial, _ = run_tmux(15, 80, console_cmd, keys_seq=["M", "Enter", "A", "Enter"],
                      wait_text="Session key (? or ?A for details):")
lines = [l for l in initial.splitlines() if l.strip()]
assert lines[0].startswith("Sessions 1-9 of 25 (page 1 of 3)"), initial
assert "A - Task 1" in initial, initial
assert lines[-1].startswith("Session key (? or ?A for details):"), initial
deadline = time.monotonic() + 5
while time.monotonic() < deadline and not os.path.exists(out_file):
    time.sleep(0.05)
assert open(out_file).read().strip() == "session-010", open(out_file).read()

# 2. Real fzf on 24x80 with 45 sessions: choices and preview must be visible.
if shutil.which("fzf"):
    fzf_out = os.path.join(work, "fzf-sel")
    fzf_cmd = f"""bash -c '
source "{repo_root}/lib/common.sh"
source "{repo_root}/lib/copilot/copilot-common.sh"
source "{repo_root}/lib/copilot/session-selector.sh"
rows=()
for i in $(seq 1 45); do
  printf -v id "session-%03d" "$i"
  rows+=("$id${{SHM_FS}}Task $i${{SHM_FS}}/tmp${{SHM_FS}}main${{SHM_FS}}owner/repo${{SHM_FS}}2026-01-01${{SHM_FS}}2026-01-02${{SHM_FS}}3${{SHM_FS}}10${{SHM_FS}}/tmp/$id")
done
copilot_paginated_picker rows > "{fzf_out}"
echo DONE
sleep 2
'"""
    initial, after_down = run_tmux(24, 80, fzf_cmd, keys_seq=["Down"], wait_text="1 - Task 1")
    assert "? - Full session details" in initial, initial
    assert "1 - Task 1" in initial, initial
    assert "Id: session-001" in after_down, after_down
PY
    [ "$status" -eq 0 ]
}

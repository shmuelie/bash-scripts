#!/usr/bin/env bash
# tmux-resurrect.sh — capture and restore Copilot CLI sessions across
# tmux-resurrect save/restore cycles.
#
# Source lib/common.sh and lib/copilot/copilot-common.sh first.

if [[ -n "${_SHM_COPILOT_TMUX_RESURRECT_SOURCED:-}" ]]; then
    return 0
fi
_SHM_COPILOT_TMUX_RESURRECT_SOURCED=1

# Overridable procfs root for deterministic offline testing.
_tmux_resurrect_proc_root() {
    printf '%s\n' "${SHM_PROC_ROOT:-/proc}"
}

# _tmux_resurrect_pid_alive PID — return 0 if PID exists in procfs (and passes
# kill -0 when using live /proc).
_tmux_resurrect_pid_alive() {
    local pid="$1" proc_root
    [[ "$pid" =~ ^[0-9]+$ && "$pid" -gt 0 ]] || return 1
    proc_root="$(_tmux_resurrect_proc_root)"
    [[ -d "$proc_root/$pid" ]] || return 1
    if [[ "$proc_root" == "/proc" ]]; then
        kill -0 "$pid" 2>/dev/null || return 1
    fi
    return 0
}

# _tmux_resurrect_read_cmdline PID — populate global array _TMUX_RESURRECT_ARGV
# from NUL-delimited /proc/<pid>/cmdline. Returns 0 if at least one arg was read.
_tmux_resurrect_read_cmdline() {
    local pid="$1" proc_root cmdline_file arg
    _TMUX_RESURRECT_ARGV=()
    proc_root="$(_tmux_resurrect_proc_root)"
    cmdline_file="$proc_root/$pid/cmdline"
    [[ -r "$cmdline_file" ]] || return 1
    while IFS= read -r -d '' arg; do
        _TMUX_RESURRECT_ARGV+=("$arg")
    done < "$cmdline_file"
    # Handle synthetic or non-NUL-terminated final token.
    if [[ -n "${arg:-}" ]]; then
        _TMUX_RESURRECT_ARGV+=("$arg")
    fi
    [[ ${#_TMUX_RESURRECT_ARGV[@]} -gt 0 ]]
}

# _tmux_resurrect_read_comm PID — print trimmed /proc/<pid>/comm if readable.
_tmux_resurrect_read_comm() {
    local pid="$1" proc_root comm_file line=''
    proc_root="$(_tmux_resurrect_proc_root)"
    comm_file="$proc_root/$pid/comm"
    [[ -r "$comm_file" ]] || return 1
    IFS= read -r line < "$comm_file" || [[ -n "$line" ]] || return 1
    printf '%s\n' "$line"
}

# _tmux_resurrect_read_ppid PID — print parent PID from /proc/<pid>/stat.
# Strips through the last ')' so process names containing spaces/parens parse safely.
_tmux_resurrect_read_ppid() {
    local pid="$1" proc_root stat_file stat_line='' after_comm state ppid _rest
    proc_root="$(_tmux_resurrect_proc_root)"
    stat_file="$proc_root/$pid/stat"
    [[ -r "$stat_file" ]] || return 1
    IFS= read -r stat_line < "$stat_file" || [[ -n "$stat_line" ]] || return 1
    [[ "$stat_line" == *") "* ]] || return 1
    after_comm="${stat_line##*) }"
    # shellcheck disable=SC2034  # state and _rest unpack /proc/<pid>/stat
    read -r state ppid _rest <<< "$after_comm"
    [[ "$ppid" =~ ^[0-9]+$ ]] || return 1
    printf '%s\n' "$ppid"
}

# _tmux_resurrect_is_start_copilot_argv ARGV... — return 0 and set
# _TMUX_RESURRECT_ARG_START to the index of the first user argument if ARGV
# represents a start-copilot invocation.
_tmux_resurrect_is_start_copilot_argv() {
    _TMUX_RESURRECT_ARG_START=0
    local argc=$# base0 base1 base2
    [[ $argc -gt 0 ]] || return 1
    base0="${1##*/}"
    if [[ "$base0" == "start-copilot" ]]; then
        _TMUX_RESURRECT_ARG_START=1
        return 0
    fi
    if [[ $argc -ge 2 && ( "$base0" == "bash" || "$base0" == "sh" || "$base0" == "dash" ) ]]; then
        base1="${2##*/}"
        if [[ "$base1" == "start-copilot" ]]; then
            _TMUX_RESURRECT_ARG_START=2
            return 0
        fi
    fi
    if [[ $argc -ge 2 && "$base0" == "env" ]]; then
        base1="${2##*/}"
        if [[ "$base1" == "start-copilot" ]]; then
            _TMUX_RESURRECT_ARG_START=2
            return 0
        fi
        if [[ $argc -ge 3 && ( "$base1" == "bash" || "$base1" == "sh" ) ]]; then
            base2="${3##*/}"
            if [[ "$base2" == "start-copilot" ]]; then
                _TMUX_RESURRECT_ARG_START=3
                return 0
            fi
        fi
    fi
    return 1
}

# _tmux_resurrect_is_copilot_argv ARGV... — return 0 and set
# _TMUX_RESURRECT_ARG_START to the index of the first user argument if ARGV
# represents a native or Node-hosted copilot CLI process (excluding start-copilot
# and tmux-restore-copilot wrappers).
_tmux_resurrect_is_copilot_argv() {
    _TMUX_RESURRECT_ARG_START=0
    local argc=$# base0 i arg base
    [[ $argc -gt 0 ]] || return 1
    base0="${1##*/}"
    case "$base0" in
        start-copilot|tmux-restore-copilot|tmux-resurrect-copilot-save)
            return 1 ;;
        copilot|copilot-cli|copilot.js)
            _TMUX_RESURRECT_ARG_START=1
            return 0 ;;
    esac
    case "$base0" in
        node|nodejs|bun|deno)
            local -a argv=("$@")
            for ((i = 1; i < argc; i++)); do
                arg="${argv[i]}"
                [[ "$arg" == -* ]] && continue
                base="${arg##*/}"
                if [[ "$base" == "copilot" || "$base" == "copilot.js" || "$base" == "copilot-cli" ||
                      "$arg" == *"/@github/copilot/"* || "$arg" == *"/copilot/"* ]]; then
                    _TMUX_RESURRECT_ARG_START=$((i + 1))
                    return 0
                fi
                break
            done
            ;;
        env)
            if [[ $argc -ge 2 ]]; then
                shift
                if _tmux_resurrect_is_copilot_argv "$@"; then
                    _TMUX_RESURRECT_ARG_START=$((_TMUX_RESURRECT_ARG_START + 1))
                    return 0
                fi
            fi
            ;;
    esac
    return 1
}

# _tmux_resurrect_pid_is_copilot PID — return 0 if PID is an alive copilot CLI
# process (not a dead PID or a PID reused by an unrelated program).
_tmux_resurrect_pid_is_copilot() {
    local pid="$1" comm=''
    _tmux_resurrect_pid_alive "$pid" || return 1
    if _tmux_resurrect_read_cmdline "$pid"; then
        _tmux_resurrect_is_copilot_argv "${_TMUX_RESURRECT_ARGV[@]}" && return 0
        # If cmdline is readable and clearly non-copilot, do not fall back to comm.
        return 1
    fi
    comm="$(_tmux_resurrect_read_comm "$pid" 2>/dev/null || true)"
    [[ "$comm" == "copilot" || "$comm" == "copilot-cli" ]]
}

# _tmux_resurrect_sanitize_start_copilot_flags ARGS...
# Populates global array _TMUX_RESURRECT_PRESERVED_FLAGS with safe user flags
# from a start-copilot invocation, stripping conflicting resume/one-shot flags
# and positional autopilot prompts.
_tmux_resurrect_sanitize_start_copilot_flags() {
    _TMUX_RESURRECT_PRESERVED_FLAGS=()
    local -a before_ddash=() after_ddash=()
    local saw_ddash=0 arg
    while [[ $# -gt 0 ]]; do
        arg="$1"
        shift
        if [[ "$saw_ddash" == "1" ]]; then
            # Strip conflicting native copilot flags after `--`.
            case "$arg" in
                --resume|--session-id|-p|--prompt|-i|--interactive)
                    if [[ $# -gt 0 && "$1" != -* ]]; then shift; fi
                    ;;
                --resume=*|--session-id=*|--prompt=*|--interactive=*)
                    ;;
                --continue)
                    ;;
                *)
                    after_ddash+=("$arg")
                    ;;
            esac
            continue
        fi
        case "$arg" in
            --)
                saw_ddash=1
                ;;
            # Conflicting boolean flags to strip.
            --no-resume|--resume-latest|--no-auto-resume|--defer-resume|--continue|--passthru|--dry-run|--whatif|--fleet|--trust-folder)
                ;;
            # Conflicting value-taking flags (space-separated).
            --resume-session|--resume|--session-id|-p|--prompt|-i|--interactive|--decision|--choice)
                if [[ $# -gt 0 ]]; then shift; fi
                ;;
            # Conflicting value-taking flags (= form).
            --resume-session=*|--resume=*|--session-id=*|--prompt=*|--interactive=*|--decision=*|--choice=*)
                ;;
            # Preserved value-taking flags (space-separated).
            --selector|--usage-output-file|--enable-mcp-server|--disable-mcp-server|--additional-mcp-config|--mcp-github-auth|--auto-tier|--dynamic-retrieval|--mouse|--prefer-version|--name|--model|--reasoning-effort|--agent|--mode|--context|--add-dir|--log-level|--output-format|-C|--change-dir|--extension-preload|--sync-session)
                before_ddash+=("$arg")
                if [[ $# -gt 0 ]]; then
                    before_ddash+=("$1")
                    shift
                fi
                ;;
            # Preserved value-taking flags (= form) and preserved boolean flags.
            -*)
                before_ddash+=("$arg")
                ;;
            # Bare positional argument (autopilot prompt) — strip.
            *)
                ;;
        esac
    done

    if [[ ${#before_ddash[@]} -gt 0 ]]; then
        _TMUX_RESURRECT_PRESERVED_FLAGS+=("${before_ddash[@]}")
    fi
    if [[ ${#after_ddash[@]} -gt 0 ]]; then
        _TMUX_RESURRECT_PRESERVED_FLAGS+=(-- "${after_ddash[@]}")
    fi
}

# _tmux_resurrect_sanitize_copilot_flags ARGS...
# Populates global array _TMUX_RESURRECT_PRESERVED_FLAGS with safe user flags
# from a raw copilot invocation, stripping conflicting resume/one-shot flags.
_tmux_resurrect_sanitize_copilot_flags() {
    _TMUX_RESURRECT_PRESERVED_FLAGS=()
    local arg
    while [[ $# -gt 0 ]]; do
        arg="$1"
        shift
        case "$arg" in
            --resume)
                # Native `copilot --resume` accepts an optional session ID.
                if [[ $# -gt 0 && "$1" != -* ]]; then shift; fi
                ;;
            --session-id|-p|--prompt|-i|--interactive|--decision|--choice)
                if [[ $# -gt 0 ]]; then shift; fi
                ;;
            --resume=*|--session-id=*|--prompt=*|--interactive=*|--decision=*|--choice=*)
                ;;
            --continue|--fleet|--trust-folder)
                ;;
            # Known copilot value-taking flags so their values aren't treated as bare prompts.
            --model|--reasoning-effort|--agent|--mode|--context|--add-dir|--log-level|--output-format|-C|--change-dir|--name|--usage-output-file|--enable-mcp-server|--disable-mcp-server|--additional-mcp-config|--mcp-github-auth|--auto-tier|--dynamic-retrieval|--mouse|--prefer-version|--extension-preload|--sync-session|--deny-tool|--allow-tool)
                _TMUX_RESURRECT_PRESERVED_FLAGS+=("$arg")
                if [[ $# -gt 0 ]]; then
                    _TMUX_RESURRECT_PRESERVED_FLAGS+=("$1")
                    shift
                fi
                ;;
            -*)
                _TMUX_RESURRECT_PRESERVED_FLAGS+=("$arg")
                ;;
            *)
                # Strip bare positional prompts (e.g., autopilot prompts).
                ;;
        esac
    done
}

# _tmux_resurrect_format_restore_cmd SESSION_ID MODE DELAY [FLAGS...]
# Prints a safely shell-quoted tmux-restore-copilot command line.
_tmux_resurrect_format_restore_cmd() {
    local session_id="$1" mode="$2" delay="$3"
    shift 3
    local -a cmd=(tmux-restore-copilot --session-id "$session_id" --mode "$mode")
    if [[ -n "$delay" && "$delay" != "0" ]]; then
        cmd+=(--delay "$delay")
    fi
    if [[ $# -gt 0 ]]; then
        cmd+=(-- "$@")
    fi
    local out='' part q first=1
    for part in "${cmd[@]}"; do
        printf -v q '%q' "$part"
        if [[ "$first" == "1" ]]; then
            out="$q"
            first=0
        else
            out+=" $q"
        fi
    done
    printf '%s\n' "$out"
}

# _tmux_resurrect_split_pane_line LINE — splits a tmux-resurrect `pane` row on
# literal TABs into global array _TMUX_RESURRECT_FIELDS (preserving empty fields
# such as empty pane_title without IFS-whitespace collapsing).
_tmux_resurrect_split_pane_line() {
    local rem="$1" i
    _TMUX_RESURRECT_FIELDS=()
    for ((i = 0; i < 10; i++)); do
        if [[ "$rem" != *$'\t'* ]]; then
            return 1
        fi
        _TMUX_RESURRECT_FIELDS+=("${rem%%$'\t'*}")
        rem="${rem#*$'\t'}"
    done
    _TMUX_RESURRECT_FIELDS+=("$rem")
    return 0
}

# _tmux_resurrect_extract_lock_pid FILENAME — print positive integer PID from
# an inuse.<pid>.lock or inuse.<pid>.hold filename; return 1 otherwise.
_tmux_resurrect_extract_lock_pid() {
    local name="$1" pid=''
    case "$name" in
        inuse.*.lock) pid="${name#inuse.}"; pid="${pid%.lock}" ;;
        inuse.*.hold) pid="${name#inuse.}"; pid="${pid%.hold}" ;;
        *) return 1 ;;
    esac
    [[ "$pid" =~ ^[0-9]+$ && "$pid" -gt 0 ]] || return 1
    printf '%s\n' "$pid"
}

# _tmux_resurrect_file_mtime PATH — print integer epoch mtime (0 on failure).
_tmux_resurrect_file_mtime() {
    local path="$1" mtime=''
    if mtime="$(stat -c %Y -- "$path" 2>/dev/null)"; then
        printf '%s\n' "$mtime"
    elif mtime="$(stat -f %m -- "$path" 2>/dev/null)"; then
        printf '%s\n' "$mtime"
    else
        printf '0\n'
    fi
}

# _tmux_resurrect_default_snapshot — locate the current tmux-resurrect snapshot.
_tmux_resurrect_default_snapshot() {
    local dir='' candidate
    if have_cmd tmux; then
        dir="$(tmux show-option -gqv '@resurrect-dir' 2>/dev/null || true)"
        if [[ -n "$dir" ]]; then
            dir="${dir/#\~/$HOME}"
            if [[ -e "$dir/last" ]]; then
                readlink -f -- "$dir/last"
                return 0
            fi
        fi
    fi
    for candidate in \
        "${XDG_DATA_HOME:-$HOME/.local/share}/tmux/resurrect/last" \
        "$HOME/.tmux/resurrect/last"; do
        if [[ -e "$candidate" ]]; then
            readlink -f -- "$candidate"
            return 0
        fi
    done
    return 1
}

# tmux_resurrect_copilot_save [OPTIONS] [SNAPSHOT_FILE]
# Hook for @resurrect-hook-post-save-layout.
tmux_resurrect_copilot_save() {
    local snapshot_file='' stagger="${SHM_TMUX_RESURRECT_COPILOT_DELAY:-2}"
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --dry-run|--whatif) DRY_RUN=1; shift ;;
            -v|--verbose)
                # shellcheck disable=SC2034  # consumed by log_verbose in lib/common.sh
                VERBOSE=1; shift ;;
            -h|--help)
                cat <<'EOF'
Usage: tmux-resurrect-copilot-save [--delay <sec>] [--dry-run] [--verbose] [snapshot-file]

tmux-resurrect @resurrect-hook-post-save-layout helper that captures live
Copilot CLI session UUIDs and flags for each tmux pane and rewrites matching
pane rows to invoke tmux-restore-copilot.

Options:
  --delay, --stagger <sec>  Per-pane startup stagger in seconds for multiple
                            Copilot panes (default: 2, 0 disables staggering).
  --dry-run, --whatif       Preview pane rewrites without modifying the file.
  -v, --verbose             Log matched panes and skipped locks to stderr.
  -h, --help                Show this help.
EOF
                return 0
                ;;
            --delay|--stagger)
                [[ $# -ge 2 ]] || die "Option $1 requires a value."
                stagger="$2"; shift 2
                ;;
            --delay=*|--stagger=*)
                stagger="${1#*=}"; shift
                ;;
            --)
                shift
                if [[ $# -gt 0 ]]; then
                    [[ -z "$snapshot_file" ]] || die "Unexpected extra argument: $1"
                    snapshot_file="$1"; shift
                fi
                [[ $# -eq 0 ]] || die "Unexpected extra argument: $1"
                ;;
            -*)
                die "Unknown option: $1"
                ;;
            *)
                [[ -z "$snapshot_file" ]] || die "Unexpected extra argument: $1"
                snapshot_file="$1"; shift
                ;;
        esac
    done

    [[ "$stagger" =~ ^[0-9]+$ ]] || die "Invalid stagger delay '$stagger': expected non-negative integer seconds."

    if [[ -z "$snapshot_file" ]]; then
        snapshot_file="$(_tmux_resurrect_default_snapshot)" ||
            die "No tmux-resurrect snapshot file specified or found."
    fi
    [[ -f "$snapshot_file" ]] || die "Resurrect snapshot file not found: $snapshot_file"
    local target_file
    target_file="$(readlink -f -- "$snapshot_file")" || die "Cannot resolve snapshot path: $snapshot_file"
    [[ -f "$target_file" ]] || die "Resolved resurrect snapshot is not a regular file: $target_file"

    require_cmd tmux 'tmux is required to map live panes to Copilot sessions.'

    local state_dir
    state_dir="$(copilot_session_state_dir)"
    if [[ ! -d "$state_dir" ]]; then
        log_verbose "Copilot session state directory does not exist: $state_dir"
        return 0
    fi

    # Build map of live tmux pane_pid -> "session_name<FS>window_index<FS>pane_index".
    local -A pane_by_pid=()
    local tmux_panes tmux_line s_name w_idx p_idx p_pid
    if ! tmux_panes="$(tmux list-panes -a -F $'#{session_name}\t#{window_index}\t#{pane_index}\t#{pane_pid}')"; then
        die "Failed to query live tmux panes."
    fi
    while IFS= read -r tmux_line; do
        [[ -n "$tmux_line" ]] || continue
        IFS="$SHM_FS" read -r s_name w_idx p_idx p_pid <<< "${tmux_line//$'\t'/$SHM_FS}"
        if [[ "$p_pid" =~ ^[0-9]+$ && "$p_pid" -gt 0 ]]; then
            pane_by_pid["$p_pid"]="${s_name}${SHM_FS}${w_idx}${SHM_FS}${p_idx}"
        fi
    done <<< "$tmux_panes"

    if [[ ${#pane_by_pid[@]} -eq 0 ]]; then
        log_verbose "No live tmux panes found."
        return 0
    fi

    # Walk active inuse.<pid>.lock and inuse.<pid>.hold files and trace ancestor PIDs up to pane_pid.
    local -A pane_session=() pane_mode=() pane_flags_serialized=() pane_mtime=()
    local lock_file lock_name lock_pid session_id session_dir cur_pid ppid depth matched_pane_key
    local -a chain=()
    local mtime prev_mtime mode chain_pid start_idx
    local -a raw_args=()
    shopt -s nullglob
    local -a lock_files=("$state_dir"/*/inuse.*.lock "$state_dir"/*/inuse.*.hold)
    shopt -u nullglob

    for lock_file in "${lock_files[@]}"; do
        [[ -f "$lock_file" && ! -L "$lock_file" ]] || continue
        lock_name="${lock_file##*/}"
        lock_pid="$(_tmux_resurrect_extract_lock_pid "$lock_name")" || continue

        session_dir="${lock_file%/*}"
        session_id="${session_dir##*/}"
        if ! copilot_resolve_session_dir "$session_id" 1 >/dev/null; then
            log_verbose "Skipping invalid session directory: $session_dir"
            continue
        fi

        if ! _tmux_resurrect_pid_is_copilot "$lock_pid"; then
            log_verbose "Skipping inactive or non-copilot lock: $lock_file"
            continue
        fi

        # Trace ancestor PIDs until hitting a live tmux pane_pid.
        chain=("$lock_pid")
        cur_pid="$lock_pid"
        matched_pane_key=''
        depth=0
        while [[ $depth -lt 64 ]]; do
            if [[ -n "${pane_by_pid[$cur_pid]:-}" ]]; then
                matched_pane_key="${pane_by_pid[$cur_pid]}"
                break
            fi
            ppid="$(_tmux_resurrect_read_ppid "$cur_pid" 2>/dev/null || true)"
            if [[ -z "$ppid" || "$ppid" -le 1 || "$ppid" == "$cur_pid" ]]; then
                break
            fi
            chain+=("$ppid")
            cur_pid="$ppid"
            depth=$((depth + 1))
        done

        if [[ -z "$matched_pane_key" ]]; then
            log_verbose "Copilot PID $lock_pid (session $session_id) does not belong to any live tmux pane."
            continue
        fi

        # Deduplicate per pane by preferring the newest lock file mtime.
        mtime="$(_tmux_resurrect_file_mtime "$lock_file")"
        prev_mtime="${pane_mtime[$matched_pane_key]:--1}"
        if [[ "$prev_mtime" != "-1" && "$mtime" -lt "$prev_mtime" ]]; then
            continue
        fi

        # Determine whether the pane launched via start-copilot or raw copilot.
        mode='copilot'
        raw_args=()
        # Walk from pane_pid down toward copilot_pid so outer start-copilot wins.
        local idx
        for ((idx = ${#chain[@]} - 1; idx >= 0; idx--)); do
            chain_pid="${chain[idx]}"
            if _tmux_resurrect_read_cmdline "$chain_pid"; then
                if _tmux_resurrect_is_start_copilot_argv "${_TMUX_RESURRECT_ARGV[@]}"; then
                    mode='start-copilot'
                    start_idx="$_TMUX_RESURRECT_ARG_START"
                    if [[ $start_idx -lt ${#_TMUX_RESURRECT_ARGV[@]} ]]; then
                        raw_args=("${_TMUX_RESURRECT_ARGV[@]:start_idx}")
                    fi
                    break
                fi
            fi
        done

        if [[ "$mode" == "copilot" ]]; then
            if _tmux_resurrect_read_cmdline "$lock_pid" &&
               _tmux_resurrect_is_copilot_argv "${_TMUX_RESURRECT_ARGV[@]}"; then
                start_idx="$_TMUX_RESURRECT_ARG_START"
                if [[ $start_idx -lt ${#_TMUX_RESURRECT_ARGV[@]} ]]; then
                    raw_args=("${_TMUX_RESURRECT_ARGV[@]:start_idx}")
                fi
            fi
            _tmux_resurrect_sanitize_copilot_flags "${raw_args[@]+"${raw_args[@]}"}"
        else
            _tmux_resurrect_sanitize_start_copilot_flags "${raw_args[@]+"${raw_args[@]}"}"
        fi

        # Pack preserved flags using SHM_FS (empty string when none).
        local packed='' f first_f=1
        for f in "${_TMUX_RESURRECT_PRESERVED_FLAGS[@]+"${_TMUX_RESURRECT_PRESERVED_FLAGS[@]}"}"; do
            if [[ "$first_f" == "1" ]]; then
                packed="$f"
                first_f=0
            else
                packed+="${SHM_FS}${f}"
            fi
        done

        pane_session["$matched_pane_key"]="$session_id"
        pane_mode["$matched_pane_key"]="$mode"
        pane_flags_serialized["$matched_pane_key"]="$packed"
        pane_mtime["$matched_pane_key"]="$mtime"
        log_verbose "Matched pane ($matched_pane_key) -> session=$session_id mode=$mode"
    done

    if [[ ${#pane_session[@]} -eq 0 ]]; then
        log_verbose "No tmux panes matched active Copilot sessions."
        return 0
    fi

    # Rewrite matching pane rows atomically.
    local target_dir tmp_file
    target_dir="$(dirname -- "$target_file")"
    tmp_file=''
    if [[ "${DRY_RUN:-0}" != "1" ]]; then
        tmp_file="$(mktemp "$target_dir/.tmux-resurrect-copilot.XXXXXX")" ||
            die "Failed to create temporary file in $target_dir"
    fi

    local line pane_key match_count=0 delay_sec restore_cmd rewritten_line
    local -a unpacked_flags=()
    local had_error=0
    while IFS= read -r line || [[ -n "$line" ]]; do
        if [[ "$line" == pane$'\t'* ]] && _tmux_resurrect_split_pane_line "$line"; then
            pane_key="${_TMUX_RESURRECT_FIELDS[1]}${SHM_FS}${_TMUX_RESURRECT_FIELDS[2]}${SHM_FS}${_TMUX_RESURRECT_FIELDS[5]}"
            if [[ -n "${pane_session[$pane_key]:-}" ]]; then
                delay_sec=$((match_count * stagger))
                unpacked_flags=()
                if [[ -n "${pane_flags_serialized[$pane_key]}" ]]; then
                    IFS="$SHM_FS" read -r -a unpacked_flags <<< "${pane_flags_serialized[$pane_key]}"
                fi
                restore_cmd="$(_tmux_resurrect_format_restore_cmd \
                    "${pane_session[$pane_key]}" \
                    "${pane_mode[$pane_key]}" \
                    "$delay_sec" \
                    "${unpacked_flags[@]+"${unpacked_flags[@]}"}")"
                _TMUX_RESURRECT_FIELDS[9]='tmux-restore-copilot'
                _TMUX_RESURRECT_FIELDS[10]=":${restore_cmd}"
                printf -v rewritten_line '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s' \
                    "${_TMUX_RESURRECT_FIELDS[0]}" \
                    "${_TMUX_RESURRECT_FIELDS[1]}" \
                    "${_TMUX_RESURRECT_FIELDS[2]}" \
                    "${_TMUX_RESURRECT_FIELDS[3]}" \
                    "${_TMUX_RESURRECT_FIELDS[4]}" \
                    "${_TMUX_RESURRECT_FIELDS[5]}" \
                    "${_TMUX_RESURRECT_FIELDS[6]}" \
                    "${_TMUX_RESURRECT_FIELDS[7]}" \
                    "${_TMUX_RESURRECT_FIELDS[8]}" \
                    "${_TMUX_RESURRECT_FIELDS[9]}" \
                    "${_TMUX_RESURRECT_FIELDS[10]}"
                match_count=$((match_count + 1))
                if [[ "${DRY_RUN:-0}" == "1" ]]; then
                    should_process "Rewrite pane ${_TMUX_RESURRECT_FIELDS[1]}:${_TMUX_RESURRECT_FIELDS[2]}.${_TMUX_RESURRECT_FIELDS[5]} -> ${restore_cmd}" || true
                else
                    printf '%s\n' "$rewritten_line" >> "$tmp_file" || { had_error=1; break; }
                fi
                continue
            fi
        fi
        if [[ "${DRY_RUN:-0}" != "1" ]]; then
            printf '%s\n' "$line" >> "$tmp_file" || { had_error=1; break; }
        fi
    done < "$target_file"

    if [[ "${DRY_RUN:-0}" == "1" ]]; then
        return 0
    fi

    if [[ "$had_error" != "0" ]]; then
        rm -f -- "$tmp_file"
        die "Failed to write updated resurrect snapshot."
    fi

    if [[ "$match_count" -eq 0 ]]; then
        rm -f -- "$tmp_file"
        return 0
    fi

    mv -f -- "$tmp_file" "$target_file" || {
        rm -f -- "$tmp_file"
        die "Failed to atomically replace resurrect snapshot: $target_file"
    }
    log_verbose "Rewrote $match_count Copilot pane(s) in $target_file"
}

# _tmux_resurrect_exec_fallback_shell SHELL_PATH
_tmux_resurrect_exec_fallback_shell() {
    local shell_bin="$1"
    if ! should_process "Start fallback interactive shell: $shell_bin"; then
        return 0
    fi
    exec "$shell_bin"
}

# tmux_restore_copilot [OPTIONS] [-- PRESERVED_FLAGS...]
tmux_restore_copilot() {
    local session_id='' mode='start-copilot' delay='0' fallback_shell="${SHELL:-/bin/bash}"
    local -a extra_flags=()
    local saw_ddash=0

    while [[ $# -gt 0 ]]; do
        if [[ "$saw_ddash" == "1" ]]; then
            extra_flags+=("$1"); shift; continue
        fi
        case "$1" in
            --dry-run|--whatif) DRY_RUN=1; shift ;;
            -v|--verbose)
                # shellcheck disable=SC2034  # consumed by log_verbose in lib/common.sh
                VERBOSE=1; shift ;;
            -h|--help)
                cat <<'EOF'
Usage: tmux-restore-copilot --session-id <uuid> [--mode <start-copilot|copilot>] [--delay <sec>] [--dry-run] [-- <flags...>]

Pane restore wrapper written by tmux-resurrect-copilot-save. Cleans stale
dead-PID session locks, guards against live copilot locks, optionally delays
startup to avoid thundering-herd contention, and execs start-copilot or copilot
to resume the exact captured session.

Options:
  --session-id <uuid>              Copilot session ID to resume (required).
  --mode <start-copilot|copilot>   Launcher mode (default: start-copilot).
  --delay <sec>                    Optional non-negative stagger delay in seconds (default: 0).
  --shell <path>                   Fallback interactive shell if session is missing or in use.
  --dry-run, --whatif              Preview lock cleanup and exec without executing.
  -v, --verbose                    Log lock and launch details to stderr.
  -h, --help                       Show this help.
EOF
                return 0
                ;;
            --session-id)
                [[ $# -ge 2 ]] || die "Option --session-id requires a value."
                session_id="$2"; shift 2
                ;;
            --session-id=*)
                session_id="${1#*=}"; shift
                ;;
            --mode)
                [[ $# -ge 2 ]] || die "Option --mode requires a value."
                mode="$2"; shift 2
                ;;
            --mode=*)
                mode="${1#*=}"; shift
                ;;
            --delay)
                [[ $# -ge 2 ]] || die "Option --delay requires a value."
                delay="$2"; shift 2
                ;;
            --delay=*)
                delay="${1#*=}"; shift
                ;;
            --shell)
                [[ $# -ge 2 ]] || die "Option --shell requires a value."
                fallback_shell="$2"; shift 2
                ;;
            --shell=*)
                fallback_shell="${1#*=}"; shift
                ;;
            --)
                saw_ddash=1; shift
                ;;
            *)
                die "Unknown option or argument: $1 (pass forwarded flags after '--')."
                ;;
        esac
    done

    [[ -n "$session_id" ]] || die "tmux-restore-copilot requires --session-id <uuid>."
    copilot_validate_session_id "$session_id" || return 1
    case "$mode" in
        start-copilot|copilot) ;;
        *) die "Invalid --mode '$mode': expected 'start-copilot' or 'copilot'." ;;
    esac
    [[ "$delay" =~ ^[0-9]+(\.[0-9]+)?$ ]] || die "Invalid --delay '$delay': expected non-negative number of seconds."

    local session_dir=''
    if ! session_dir="$(copilot_resolve_session_dir "$session_id" 1)"; then
        log_warn "Copilot session '$session_id' no longer exists; falling back to interactive shell."
        _tmux_resurrect_exec_fallback_shell "$fallback_shell"
        return 0
    fi

    # Inspect inuse.<pid>.lock and inuse.<pid>.hold files for this session.
    shopt -s nullglob
    local -a locks=("$session_dir"/inuse.*.lock "$session_dir"/inuse.*.hold)
    shopt -u nullglob
    local lock_file lock_name lock_pid
    local -a stale_locks=()
    for lock_file in "${locks[@]}"; do
        [[ -e "$lock_file" && ! -L "$lock_file" ]] || continue
        lock_name="${lock_file##*/}"
        lock_pid="$(_tmux_resurrect_extract_lock_pid "$lock_name")" || continue
        if _tmux_resurrect_pid_is_copilot "$lock_pid"; then
            log_warn "Copilot session '$session_id' is already held by live copilot process $lock_pid; falling back to interactive shell."
            _tmux_resurrect_exec_fallback_shell "$fallback_shell"
            return 0
        fi
        stale_locks+=("$lock_file")
    done

    for lock_file in "${stale_locks[@]+"${stale_locks[@]}"}"; do
        if should_process "Remove stale lock file: $lock_file"; then
            rm -f -- "$lock_file"
            log_verbose "Removed stale lock file: $lock_file"
        fi
    done

    # Optional stagger delay before launching.
    if [[ "$delay" != "0" && ! "$delay" =~ ^0+(\.0+)?$ ]]; then
        if should_process "Sleep ${delay}s before restoring session $session_id"; then
            sleep "$delay"
        fi
    fi

    local target_exe=''
    local -a target_cmd=()
    if [[ "$mode" == "start-copilot" ]]; then
        if target_exe="$(command -v start-copilot 2>/dev/null)"; then
            :
        elif [[ -n "${_SHM_ROOT:-}" && -x "$_SHM_ROOT/bin/start-copilot" ]]; then
            target_exe="$_SHM_ROOT/bin/start-copilot"
        else
            die "start-copilot executable not found on PATH."
        fi
        target_cmd=("$target_exe" --resume-session "$session_id" "${extra_flags[@]+"${extra_flags[@]}"}")
    else
        target_exe="$(resolve_copilot)"
        target_cmd=("$target_exe" --resume "$session_id" "${extra_flags[@]+"${extra_flags[@]}"}")
    fi

    if ! should_process "exec ${target_cmd[*]}"; then
        return 0
    fi
    exec "${target_cmd[@]}"
}

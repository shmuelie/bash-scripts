#!/usr/bin/env bash
# Value-only selector protocol shared by session selection and launch planning.
# Source common.sh and copilot-common.sh first.

copilot_rows_json() {
    require_cmd jq
    jq -R -s 'def nz: if .=="" then null else . end;
        split("\n") | map(select(length>0) | split("\u001f") |
        {id:.[0], name:.[1], cwd:(.[2]|nz), branch:(.[3]|nz),
         repository:(.[4]|nz), createdAt:(.[5]|nz), updatedAt:(.[6]|nz),
         eventCount:(.[7]|tonumber), eventSize:(.[8]|tonumber), path:.[9]})'
}

# Emit the original candidate ID, nothing for new, or status 130 for cancel.
# The selector is one executable, never a shell command string.
copilot_select_callback() {
    local selector="$1" result decision row id
    local -n _candidate_rows="$2"
    [[ ${#_candidate_rows[@]} -gt 0 ]] || return 0
    require_cmd jq
    if ! result="$(printf '%s\n' "${_candidate_rows[@]}" | copilot_rows_json | "$selector")"; then
        log_error "Copilot selector failed: $selector"
        return 1
    fi
    if ! decision="$(printf '%s' "$result" | jq -er -s '
        if length != 1 then error("expected one result") else .[0] end |
        if type != "object" then error("expected an object")
        elif (.id | type) == "string" and (.id | length) > 0 and (has("action") | not)
            then "id:" + .id
        elif (has("id") | not) and (.action == "new" or .action == "cancel")
            then "action:" + .action
        else error("expected id or new/cancel action") end' 2>/dev/null)"; then
        log_error 'Invalid Copilot selector result: expected {"id":"candidate-id"}, {"action":"new"}, or {"action":"cancel"}.'
        return 1
    fi
    case "$decision" in
        action:new) return 0 ;;
        action:cancel) log_verbose 'Copilot selection cancelled.'; return 130 ;;
        id:*)
            id="${decision#id:}"
            for row in "${_candidate_rows[@]}"; do
                if [[ "${row%%"$SHM_FS"*}" == "$id" ]]; then
                    printf '%s\n' "$id"
                    return 0
                fi
            done
            log_error "Copilot selector returned an ID outside the candidate set: $id"
            return 1 ;;
    esac
}

_copilot_terminal_size() {
    local tty="$1" term_rows=0 term_cols=0 stty_out stty_rows stty_cols
    if [[ "${LINES:-}" =~ ^[1-9][0-9]*$ ]]; then
        term_rows="$LINES"
    fi
    if [[ "${COLUMNS:-}" =~ ^[1-9][0-9]*$ ]]; then
        term_cols="$COLUMNS"
    fi
    if [[ "$term_rows" -eq 0 || "$term_cols" -eq 0 ]] && [[ -c "$tty" && -r "$tty" ]]; then
        if stty_out="$({ stty size < "$tty"; } 2>/dev/null)" &&
            [[ "$stty_out" =~ ^([1-9][0-9]*)[[:space:]]+([1-9][0-9]*)$ ]]; then
            stty_rows="${BASH_REMATCH[1]}"
            stty_cols="${BASH_REMATCH[2]}"
            [[ "$term_rows" -gt 0 ]] || term_rows="$stty_rows"
            [[ "$term_cols" -gt 0 ]] || term_cols="$stty_cols"
        elif { [[ -t 0 ]] < "$tty"; } 2>/dev/null && have_cmd tput; then
            if [[ "$term_rows" -eq 0 ]]; then
                stty_rows="$({ tput lines < "$tty"; } 2>/dev/null || true)"
                [[ "$stty_rows" =~ ^[1-9][0-9]*$ ]] && term_rows="$stty_rows"
            fi
            if [[ "$term_cols" -eq 0 ]]; then
                stty_cols="$({ tput cols < "$tty"; } 2>/dev/null || true)"
                [[ "$stty_cols" =~ ^[1-9][0-9]*$ ]] && term_cols="$stty_cols"
            fi
        fi
    fi
    printf '%s %s\n' "$term_rows" "$term_cols"
}

_copilot_wrapped_lines() {
    local width="$1" cols="$2"
    if [[ "$cols" -le 0 || "$width" -le "$cols" ]]; then
        _SHM_WRAPPED_LINES=1
        return 0
    fi
    _SHM_WRAPPED_LINES=$(((width + cols - 1) / cols))
}

_copilot_console_page_end() {
    local start="$1" count="$2" rows="$3" cols="$4" max_items="$5"
    local -n _widths="$6"
    local limit=$((start + max_items))
    [[ "$limit" -le "$count" ]] || limit="$count"
    if [[ "$rows" -le 0 ]]; then
        _SHM_PAGE_END="$limit"
        return 0
    fi
    local sample_context="Sessions $((start + 1))-$limit of $count (page 99 of 99). No default selection."
    local context_lines p_lines=0 m_lines n_lines c_lines help_lines prompt_lines fixed_chrome
    _copilot_wrapped_lines "${#sample_context}" "$cols"; context_lines="$_SHM_WRAPPED_LINES"
    if [[ "$start" -gt 0 ]]; then
        _copilot_wrapped_lines 19 "$cols"; p_lines="$_SHM_WRAPPED_LINES"
    fi
    _copilot_wrapped_lines 15 "$cols"; m_lines="$_SHM_WRAPPED_LINES"
    _copilot_wrapped_lines 15 "$cols"; n_lines="$_SHM_WRAPPED_LINES"
    _copilot_wrapped_lines 10 "$cols"; c_lines="$_SHM_WRAPPED_LINES"
    _copilot_wrapped_lines 24 "$cols"; help_lines="$_SHM_WRAPPED_LINES"
    _copilot_wrapped_lines 36 "$cols"; prompt_lines="$_SHM_WRAPPED_LINES"
    fixed_chrome=$((context_lines + p_lines + n_lines + c_lines + help_lines + prompt_lines))

    local i used=0 budget=$((rows - fixed_chrome))
    if [[ "$limit" -eq "$count" ]]; then
        for ((i = start; i < count; i++)); do
            _copilot_wrapped_lines "$((4 + _widths[i]))" "$cols"
            used=$((used + _SHM_WRAPPED_LINES))
        done
        if [[ "$used" -le "$budget" ]]; then
            _SHM_PAGE_END="$count"
            return 0
        fi
    fi

    budget=$((rows - fixed_chrome - m_lines))
    used=0
    local end="$start"
    for ((i = start; i < limit; i++)); do
        _copilot_wrapped_lines "$((4 + _widths[i]))" "$cols"
        if [[ "$end" -gt "$start" && $((used + _SHM_WRAPPED_LINES)) -gt "$budget" ]]; then
            break
        fi
        used=$((used + _SHM_WRAPPED_LINES))
        end=$((i + 1))
    done
    _SHM_PAGE_END="$end"
}

_copilot_show_details() {
    local details="$1" tty_path="$2" tty_fd="$3" interactive="$4" rows="$5"
    [[ -n "$details" ]] || return 0
    if [[ "$interactive" != "1" ]]; then
        printf '%s\n' "$details" >&2
        return 0
    fi
    local line_count
    line_count="$(printf '%s\n' "$details" | wc -l)"
    if [[ "$rows" -gt 0 && "$line_count" -ge "$rows" ]] && have_cmd less && [[ -r "$tty_path" ]]; then
        printf '%s\n' "$details" | less -K < "$tty_path" >&2 && return 0
    fi
    printf '\n%s\n' "$details" >&2
    printf 'Press Enter to return to session list...' >&2
    if [[ -n "$tty_fd" ]]; then
        IFS= read -r -u "$tty_fd" _ || true
    elif [[ -r "$tty_path" ]]; then
        IFS= read -r _ < "$tty_path" || true
    fi
}

# One shared native picker; each selection maps to an original row, never a label.
copilot_paginated_picker() {
    local -n _page_rows="$1"
    [[ ${#_page_rows[@]} -gt 0 ]] || return 0
    require_cmd node
    require_cmd jq
    local tty="${SHM_TTY_PATH:-/dev/tty}" tty_fd='' use_fzf=0
    if [[ -z "${SHM_TTY_PATH:-}" ]] && have_cmd fzf; then
        use_fzf=1
    elif ! { exec {tty_fd}<"$tty"; } 2>/dev/null; then
        log_error 'Session selection requires console input or --selector.'
        return 1
    fi

    local display_script preview_dir='' presentation
    display_script="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/session-display.js"
    if [[ "$use_fzf" == "1" ]]; then
        preview_dir="$(mktemp -d)" || return 1
        presentation="$(printf '%s\n' "${_page_rows[@]}" | copilot_rows_json |
            node "$display_script" --preview-dir "$preview_dir")" || {
            rm -rf -- "$preview_dir"
            return 1
        }
    else
        presentation="$(printf '%s\n' "${_page_rows[@]}" | copilot_rows_json |
            node "$display_script")" || {
            [[ -z "$tty_fd" ]] || exec {tty_fd}<&-
            return 1
        }
    fi

    local -a display_labels=() display_widths=()
    mapfile -t display_labels < <(printf '%s' "$presentation" | jq -r '.[].label')
    # shellcheck disable=SC2034  # passed by nameref to _copilot_console_page_end
    mapfile -t display_widths < <(printf '%s' "$presentation" | jq -r '.[].width')

    local count=${#_page_rows[@]} help_choice='? - Full session details'
    local interactive_tty=0 term_rows=0 term_cols=0
    if [[ -z "${SHM_TTY_PATH:-}" && -t 2 ]]; then
        interactive_tty=1
    fi

    if [[ "$use_fzf" == "1" ]]; then
        cat > "$preview_dir/help" <<'EOF'
Full session details

Use Up/Down arrows or type to filter all sessions.
The preview pane shows full metadata for the highlighted session.
Press Enter here to view full details for all sessions.
Select N for a new session, or C / Esc to cancel.
EOF
        cat > "$preview_dir/new" <<'EOF'
New session

Start a new Copilot session without resuming an existing one.
EOF
        cat > "$preview_dir/cancel" <<'EOF'
Cancel

Abort session selection without launching Copilot (exit status 130).
EOF
        local -a choices=()
        local i choice entry key matched status context preview_window details
        choices+=("help"$'\t'"$help_choice")
        for ((i = 0; i < count; i++)); do
            choices+=("${i}"$'\t'"$((i + 1)) - ${display_labels[i]}")
        done
        choices+=("new"$'\t''N - New session' "cancel"$'\t''C - Cancel')
        context="Sessions 1-$count of $count. Type to filter; no default selection."

        while :; do
            read -r term_rows term_cols < <(_copilot_terminal_size "$tty")
            if [[ "$term_cols" -ge 100 && ( "$term_rows" -eq 0 || "$term_rows" -ge 10 ) ]]; then
                preview_window='right:45%:wrap'
            elif [[ "$term_rows" -gt 0 && "$term_rows" -lt 12 ]]; then
                preview_window='down:40%:wrap:hidden'
            else
                preview_window='down:40%:wrap'
            fi
            status=0
            # shellcheck disable=SC2016  # fzf evaluates the preview command in its own subshell
            choice="$(printf '%s\n' "${choices[@]}" |
                _SHM_PREVIEW_DIR="$preview_dir" fzf --prompt='Session> ' --no-height --reverse \
                    --delimiter=$'\t' --with-nth=2.. \
                    --header="$context" \
                    --preview='k={1}; case "$k" in ""|*[!0-9a-z]*) ;; *) cat -- "$_SHM_PREVIEW_DIR/$k" 2>/dev/null ;; esac' \
                    --preview-window="$preview_window")" || status=$?
            if [[ "$status" -ne 0 ]]; then
                rm -rf -- "$preview_dir"
                [[ "$status" -eq 130 ]] || log_error 'No Copilot session selected.'
                return "$status"
            fi
            matched=0
            for entry in "${choices[@]}"; do
                if [[ "$entry" == "$choice" ]]; then
                    matched=1
                    break
                fi
            done
            if [[ "$matched" == "0" ]]; then
                rm -rf -- "$preview_dir"
                log_error 'Invalid Copilot session selection.'
                return 1
            fi
            key="${choice%%$'\t'*}"
            case "$key" in
                new) rm -rf -- "$preview_dir"; return 0 ;;
                cancel) rm -rf -- "$preview_dir"; return 130 ;;
                help)
                    details="$(printf '%s' "$presentation" | jq -r 'map(.help) | join("\n\n")')" || {
                        rm -rf -- "$preview_dir"
                        return 1
                    }
                    _copilot_show_details "$details" "$tty" '' "$interactive_tty" "$term_rows"
                    continue ;;
                *)
                    rm -rf -- "$preview_dir"
                    printf '%s\n' "${_page_rows[key]%%"$SHM_FS"*}"
                    return 0 ;;
            esac
        done
    fi

    local keys='ABDEFGHIJKLOQRSTUVWXYZ' page_start=0 page_end i choice key context details
    local max_page_items=${#keys} page_num total_pages scan_start _SHM_PAGE_END=0 _SHM_WRAPPED_LINES=1
    local -a choices=() page_starts=()
    while :; do
        read -r term_rows term_cols < <(_copilot_terminal_size "$tty")
        _copilot_console_page_end "$page_start" "$count" "$term_rows" "$term_cols" "$max_page_items" display_widths
        page_end="$_SHM_PAGE_END"
        page_num=$((${#page_starts[@]} + 1))
        total_pages="$page_num"
        scan_start="$page_end"
        while [[ "$scan_start" -lt "$count" ]]; do
            _copilot_console_page_end "$scan_start" "$count" "$term_rows" "$term_cols" "$max_page_items" display_widths
            total_pages=$((total_pages + 1))
            scan_start="$_SHM_PAGE_END"
        done

        choices=()
        for ((i = page_start; i < page_end; i++)); do
            choices+=("${keys:i-page_start:1} - ${display_labels[i]}")
        done
        [[ "$page_start" -eq 0 ]] || choices+=('P - Previous page')
        [[ "$page_end" -ge "$count" ]] || choices+=('M - Next page')
        choices+=('N - New session' 'C - Cancel')
        context="Sessions $((page_start + 1))-$page_end of $count (page $page_num of $total_pages). No default selection."

        printf '\n%s\n' "$context" >&2
        printf '%s\n' "${choices[@]}" "$help_choice" >&2
        printf 'Session key (? or ?A for details): ' >&2
        if ! IFS= read -r -u "$tty_fd" choice; then
            exec {tty_fd}<&-
            log_error 'No Copilot session selected.'
            return 1
        fi
        choice="$(_workspace_yaml_trim "$choice")"
        choice="${choice^^}"
        case "$choice" in
            N) exec {tty_fd}<&-; return 0 ;;
            C) exec {tty_fd}<&-; return 130 ;;
            M)
                if [[ "$page_end" -lt "$count" ]]; then
                    page_starts+=("$page_start")
                    page_start="$page_end"
                fi
                continue ;;
            P)
                if [[ ${#page_starts[@]} -gt 0 ]]; then
                    page_start="${page_starts[-1]}"
                    unset 'page_starts[-1]'
                elif [[ "$page_start" -gt 0 ]]; then
                    page_start=0
                fi
                continue ;;
            \?*)
                key="${choice#?}"
                details=''
                for ((i = page_start; i < page_end; i++)); do
                    if [[ -z "$key" || "$key" == "${keys:i-page_start:1}" ]]; then
                        local item_help
                        item_help="$(printf '%s' "$presentation" | jq -r --argjson index "$i" '.[$index].help')"
                        details+="${details:+$'\n\n'}$item_help"
                    fi
                done
                _copilot_show_details "$details" "$tty" "$tty_fd" "$interactive_tty" "$term_rows"
                continue ;;
        esac
        for ((i = page_start; i < page_end; i++)); do
            if [[ "$choice" == "${keys:i-page_start:1}" ]]; then
                exec {tty_fd}<&-
                printf '%s\n' "${_page_rows[i]%%"$SHM_FS"*}"
                return 0
            fi
        done
        log_warn 'Choose a displayed session key or action; there is no default.'
    done
}

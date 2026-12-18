#!/usr/bin/env bash
# copilot-common.sh — shared helpers ported from Shmuelie.Copilot.
#
# Session enumeration (from ~/.copilot/session-state workspace.yaml), display-name
# parsing (handling YAML block scalars), and the copilot executable resolver.
# Source lib/common.sh first.

if [[ -n "${_SHM_COPILOT_COMMON_SOURCED:-}" ]]; then
    return 0
fi
_SHM_COPILOT_COMMON_SOURCED=1

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/workspace-yaml.sh"

# Field separator for internal structured rows. A non-whitespace character (US,
# 0x1f) is used instead of TAB so `IFS=... read` preserves empty middle fields
# (with a whitespace IFS like TAB, runs of the delimiter collapse and shift
# columns). jq consumers split on "\u001f".
SHM_FS=$'\x1f'

# copilot_home — the ~/.copilot root. Overridable with COPILOT_HOME for testing.
copilot_home() {
    printf '%s\n' "${COPILOT_HOME:-$HOME/.copilot}"
}

# copilot_session_state_dir — the session-state directory.
copilot_session_state_dir() {
    printf '%s/session-state\n' "$(copilot_home)"
}

# copilot_validate_session_id ID [QUIET] — require one safe path component.
copilot_validate_session_id() {
    local id="${1:-}" quiet="${2:-0}"
    if [[ -z "${id//[[:space:]]/}" || "$id" == "." || "$id" == ".." ||
          "$id" == *"/"* || "$id" == *"\\"* || "$id" == *":"* ]]; then
        [[ "$quiet" == "1" ]] || log_error "Invalid Copilot session id: '$id'."
        return 1
    fi
}

# copilot_resolve_session_dir ID [QUIET] — print the canonical directory for an
# existing session. Session IDs are names, never paths, and session directories
# must be real direct children of session-state (not symlinks).
copilot_resolve_session_dir() {
    local id="${1:-}" quiet="${2:-0}" state_dir state_real candidate resolved
    copilot_validate_session_id "$id" "$quiet" || return 1

    state_dir="$(copilot_session_state_dir)"
    if [[ ! -d "$state_dir" ]]; then
        [[ "$quiet" == "1" ]] || log_error "Copilot session state directory not found: $state_dir"
        return 1
    fi
    state_real="$(cd -- "$state_dir" && pwd -P)" || return 1
    candidate="$state_real/$id"

    if [[ -L "$candidate" ]]; then
        [[ "$quiet" == "1" ]] ||
            log_error "Session '$id' is not a canonical direct child of $state_real."
        return 1
    fi
    if [[ ! -d "$candidate" ]]; then
        [[ "$quiet" == "1" ]] || log_error "Session '$id' not found."
        return 1
    fi

    resolved="$(cd -- "$candidate" && pwd -P)" || return 1
    if [[ "$(dirname -- "$resolved")" != "$state_real" ||
          "$(basename -- "$resolved")" != "$id" ]]; then
        [[ "$quiet" == "1" ]] ||
            log_error "Session '$id' is not a canonical direct child of $state_real."
        return 1
    fi
    printf '%s\n' "$resolved"
}

# resolve_copilot — print the path to the copilot executable, or die.
resolve_copilot() {
    local exe
    exe="$(command -v copilot 2>/dev/null)" || die 'copilot executable not found on PATH.'
    printf '%s\n' "$exe"
}

# Capture completion before parsing: failed native output is never inventory.
copilot_discover() {
    local exe output status
    exe="$(resolve_copilot)" || return 1
    if output="$("$exe" "$@" 2>&1)"; then
        printf '%s\n' "$output"
    else
        status=$?
        log_error "copilot $* failed (exit $status)."
        [[ -z "$output" ]] || printf '%s\n' "$output" >&2
        return "$status"
    fi
}

copilot_json_flag_unsupported() {
    local output="$1" line lower
    while IFS= read -r line; do
        lower="${line,,}"
        if [[ "$lower" =~ (unexpected|unknown|unrecognized|invalid).*--json|--json.*(unexpected|unknown|unrecognized|invalid) ]]; then
            return 0
        fi
    done <<< "$output"
    return 1
}

# Current native JSON is an array, not a map or a wrapper object.
copilot_plugins_json() {
    require_cmd jq
    local exe output status normalized line section=managed records='' full name marketplace version enabled source
    exe="$(resolve_copilot)" || return 1
    if output="$("$exe" plugin list --json 2>&1)"; then
        [[ -n "${output//[[:space:]]/}" ]] || { printf '[]\n'; return 0; }
        if ! normalized="$(jq -cs '
            def nonempty: type == "string" and test("\\S");
            def optional_string: . == null or type == "string";
            def nz: if . == null or . == "" then null else . end;
            if length != 1 then error("Expected one JSON array") else .[0] end |
            if type != "array" or (all(.[];
                type == "object" and (.name | nonempty) and (.source | nonempty) and
                (.enabled | type == "boolean") and
                (.marketplace | optional_string) and (.version | optional_string) and
                (.installedFrom | optional_string)) | not)
            then error("Invalid plugin inventory schema") else
                map({name, fullName:(.name + (if (.marketplace // "") != ""
                    then "@" + .marketplace else "" end)),
                    marketplace:(.marketplace | nz), version:(.version // ""),
                    enabled, source, installedFrom:(.installedFrom | nz),
                    managed:((.source | ascii_downcase) != "builtin" and
                        (.source | ascii_downcase) != "plugin-dir")})
            end' <<< "$output" 2>/dev/null)"; then
            log_error 'copilot plugin list --json returned invalid JSON or schema.'
            return 1
        fi
        printf '%s\n' "$normalized"
        return 0
    else
        status=$?
    fi
    if ! copilot_json_flag_unsupported "$output"; then
        log_error "copilot plugin list --json failed (exit $status)."
        [[ -z "$output" ]] || printf '%s\n' "$output" >&2
        return "$status"
    fi
    output="$(copilot_discover plugin list)" || return $?
    while IFS= read -r line; do
        case "$line" in
            *'Built-in plugins:') section=builtin; continue ;;
            *'External Plugins (via --plugin-dir):') section=plugin-dir; continue ;;
            '') section=managed; continue ;;
        esac
        if [[ "$line" =~ ^[[:space:]]+•[[:space:]]+(.+)[[:space:]]+\(v([^\)]+)\)([[:space:]]+\[disabled\])?[[:space:]]*$ ]]; then
            full="${BASH_REMATCH[1]}" version="${BASH_REMATCH[2]}" enabled=true
            [[ -z "${BASH_REMATCH[3]}" ]] || enabled=false
            full="${full%"${full##*[![:space:]]}"}"
            name="$full"; marketplace=''
            if [[ "$full" =~ ^(.+)@(.+)$ ]]; then
                name="${BASH_REMATCH[1]}"; marketplace="${BASH_REMATCH[2]}"
            fi
            source="$section"
            [[ "$section" != managed || -z "$marketplace" ]] || source=marketplace
            records+="$(jq -cn --arg name "$name" --arg full "$full" --arg mkt "$marketplace" \
                --arg version "$version" --arg source "$source" --argjson enabled "$enabled" \
                '{name:$name,fullName:$full,marketplace:(if $mkt=="" then null else $mkt end),
                  version:$version,source:$source,enabled:$enabled,installedFrom:null,
                  managed:($source!="builtin" and $source!="plugin-dir")}')"$'\n'
        fi
    done <<< "$output"
    jq -cs '.' <<< "$records"
}

copilot_marketplaces_json() {
    require_cmd jq
    local exe output status normalized line mkt src records=''
    exe="$(resolve_copilot)" || return 1
    if output="$("$exe" plugin marketplace list --json 2>&1)"; then
        [[ -n "${output//[[:space:]]/}" ]] || { printf '[]\n'; return 0; }
        if ! normalized="$(jq -cs '
            def nonempty: type == "string" and test("\\S");
            def trim: sub("^\\s+"; "") | sub("\\s+$"; "");
            if length != 1 then error("Expected one JSON array") else .[0] end |
            if type != "array" or (all(.[];
                type == "object" and (.name | nonempty) and (.source | nonempty) and
                ((has("isDefault") | not) or .isDefault == null or (.isDefault | type == "boolean"))) | not)
            then error("Invalid marketplace inventory schema") else
                map({
                    name: (.name | trim),
                    repository: (.source | sub("^(?i)(GitHub|URL):\\s+"; "") | trim),
                    isDefault: ((.isDefault // false) == true)
                })
            end' <<< "$output" 2>/dev/null)"; then
            log_error 'copilot plugin marketplace list --json returned invalid JSON or schema.'
            return 1
        fi
        printf '%s\n' "$normalized"
        return 0
    else
        status=$?
    fi
    if ! copilot_json_flag_unsupported "$output"; then
        log_error "copilot plugin marketplace list --json failed (exit $status)."
        [[ -z "$output" ]] || printf '%s\n' "$output" >&2
        return "$status"
    fi
    output="$(copilot_discover plugin marketplace list)" || return $?
    while IFS= read -r line; do
        if [[ "$line" =~ ^[[:space:]]+[◆•][[:space:]]+([^[:space:]]+)[[:space:]]+\((GitHub|URL):[[:space:]]+(.+)\) ]]; then
            mkt="${BASH_REMATCH[1]}"; src="${BASH_REMATCH[3]}"
            records+="$(jq -cn --arg name "$mkt" --arg repo "$src" \
                '{name:$name,repository:$repo,isDefault:false}')"$'\n'
        fi
    done <<< "$output"
    jq -cs '.' <<< "$records"
}

copilot_marketplace_browse_json() {
    require_cmd jq
    local target="$1" exe output status normalized line pname desc records=''
    exe="$(resolve_copilot)" || return 1
    if output="$("$exe" plugin marketplace browse "$target" --json 2>&1)"; then
        [[ -n "${output//[[:space:]]/}" ]] || { printf '[]\n'; return 0; }
        if ! normalized="$(jq -cs --arg mkt "$target" '
            def nonempty: type == "string" and test("\\S");
            def optional_string: . == null or type == "string";
            def trim: sub("^\\s+"; "") | sub("\\s+$"; "");
            if length != 1 then error("Expected one JSON array") else .[0] end |
            if type != "array" or (all(.[];
                type == "object" and (.name | nonempty) and
                (.description | optional_string) and
                (.marketplace | optional_string)) | not)
            then error("Invalid marketplace browse schema") else
                map({
                    name: (.name | trim),
                    description: ((.description // "") | trim),
                    marketplace: (if ((.marketplace // "") | trim) != "" then (.marketplace | trim) else $mkt end)
                })
            end' <<< "$output" 2>/dev/null)"; then
            log_error "copilot plugin marketplace browse $target --json returned invalid JSON or schema."
            return 1
        fi
        printf '%s\n' "$normalized"
        return 0
    else
        status=$?
    fi
    if ! copilot_json_flag_unsupported "$output"; then
        log_error "copilot plugin marketplace browse $target --json failed (exit $status)."
        [[ -z "$output" ]] || printf '%s\n' "$output" >&2
        return "$status"
    fi
    output="$(copilot_discover plugin marketplace browse "$target")" || return $?
    while IFS= read -r line; do
        if [[ "$line" =~ ^[[:space:]]+•[[:space:]]+([^[:space:]]+)[[:space:]]+-[[:space:]]+(.+)$ ]]; then
            pname="${BASH_REMATCH[1]}"; desc="${BASH_REMATCH[2]%"${BASH_REMATCH[2]##*[![:space:]]}"}"
            records+="$(jq -cn --arg name "$pname" --arg desc "$desc" --arg mkt "$target" \
                '{name:$name,description:$desc,marketplace:$mkt}')"$'\n'
        fi
    done <<< "$output"
    jq -cs '.' <<< "$records"
}

# Return 0 for the exact managed install, 1 for absent, 2 for ambiguous source.
# Explicit names identify direct URL/archive requests but never relax source matching.
copilot_plugin_install_match() {
    local inventory="$1" request="$2" name="${3:-}" leaf
    if [[ "$request" =~ ^[^@]+@[^@]+$ ]]; then
        jq -e --arg request "$request" \
            'any(.[]; .managed == true and .fullName == $request)' <<< "$inventory" >/dev/null
        return $?
    fi
    if jq -e --arg request "$request" \
        'any(.[]; .managed == true and .installedFrom == $request)' <<< "$inventory" >/dev/null; then
        return 0
    fi
    if [[ -z "$name" ]]; then
        leaf="${request%%\?*}"; leaf="${leaf%%#*}"
        [[ "$request" != *:* || "$request" == *://* ]] || leaf="${leaf##*:}"
        while [[ "$leaf" == */ ]]; do leaf="${leaf%/}"; done
        name="${leaf##*/}"
        name="${name%.tar.gz}"; name="${name%.zip}"; name="${name%.tgz}"; name="${name%.git}"
    fi
    if jq -e --arg name "$name" 'any(.[]; .managed == true and
        ((.marketplace // "") == "") and .name == $name and
        ((.installedFrom // "") == ""))' <<< "$inventory" >/dev/null; then
        log_error "Cannot determine whether plugin '$name' is installed: native inventory did not report its install source."
        return 2
    fi
    return 1
}

# copilot_ws_field FILE KEY — print a decoded top-level YAML scalar.
copilot_ws_field() {
    local file="$1" key="$2"
    workspace_yaml_get "$file" "$key"
}

# copilot_ws_name FILE — print the decoded session name.
copilot_ws_name() {
    workspace_yaml_get "$1" name
}

# copilot_display_name FILE — name, else summary, else "(no summary)".
copilot_display_name() {
    local file="$1" name summary
    name="$(copilot_ws_name "$file")"
    name="${name//[[:cntrl:]]/ }"
    if [[ -n "$name" ]]; then printf '%s\n' "$name"; return; fi
    summary="$(copilot_ws_field "$file" summary)"
    summary="${summary//[[:cntrl:]]/ }"
    if [[ -n "$summary" ]]; then printf '%s\n' "$summary"; return; fi
    printf '%s\n' '(no summary)'
}

copilot_glob_matches() {
    local value="$1" pattern="$2" status=1 had_nocasematch=0
    shopt -q nocasematch && had_nocasematch=1
    shopt -s nocasematch
    # shellcheck disable=SC2053  # intentional case-insensitive metadata glob
    if [[ "$value" == $pattern ]]; then status=0; fi
    [[ "$had_nocasematch" == "1" ]] || shopt -u nocasematch
    return "$status"
}

copilot_timestamp() {
    local value="$1"
    [[ "$value" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}([Tt\ ][0-9]{2}:[0-9]{2}(:[0-9]{2}(\.[0-9]{1,9})?)?([Zz]|[+-][0-9]{2}:[0-9]{2})?)?$ ]] ||
        return 1
    date -d "$value" +%s.%N 2>/dev/null
}

# Compare seconds and nanoseconds separately: no floating-point rounding at
# exclusive boundaries, and no epoch-nanosecond integer overflow.
copilot_timestamp_before() {
    local left="$1" right="$2"
    (( ${left%.*} < ${right%.*} ||
       (${left%.*} == ${right%.*} && 10#${left#*.} < 10#${right#*.}) ))
}

# Identity resolution is deliberately limited to one unambiguous origin URL.
copilot_origin_identity() {
    local url="${1,,}" owner repository
    if [[ "$url" =~ ^(https://github\.com/|git@github\.com:|ssh://git@github\.com/)([a-z0-9_.-]+)/([a-z0-9_.-]+)/?$ ]]; then
        owner="${BASH_REMATCH[2]}"
        repository="${BASH_REMATCH[3]%.git}"
        [[ -n "$repository" && "$repository" != '.' && "$repository" != '..' &&
           "$owner" != '.' && "$owner" != '..' ]] || return 1
        printf '%s/%s\n' "$owner" "$repository"
        return 0
    fi
    if have_cmd node; then
        printf '%s' "$1" | node "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/repository-identity.js"
        return $?
    fi
    return 1
}

# Populate caller-local scope variables; no directory changes or remote access.
copilot_session_scope() {
    _SCOPE_CWD="$(pwd -P)"
    _SCOPE_BRANCH="$(copilot_current_branch)"
    _SCOPE_REPOSITORY=''
    local -a urls=()
    mapfile -t urls < <(git config --get-all remote.origin.url 2>/dev/null || true)
    if [[ ${#urls[@]} -eq 1 ]]; then
        _SCOPE_REPOSITORY="$(copilot_origin_identity "${urls[0]}")" || _SCOPE_REPOSITORY=''
    fi
}

copilot_repo_compatible() {
    local recorded="${1,,}" canonical="${2,,}"
    [[ -z "$recorded" || "$recorded" == "$canonical" ]] && return 0
    if [[ "$canonical" == */*/* ]]; then
        local rest="${canonical#*/}"
        [[ "$recorded" == "$rest" || "$recorded" == "defaultcollection/$rest" ]] && return 0
    fi
    return 1
}

copilot_needs_identity_recovery() {
    local repo="$1" branch="$2"
    [[ -n "$_SCOPE_REPOSITORY" && -n "$_SCOPE_BRANCH" ]] || return 1
    if [[ -n "$branch" && "$branch" != "$_SCOPE_BRANCH" ]]; then return 1; fi
    if [[ -n "$repo" ]] && ! copilot_repo_compatible "$repo" "$_SCOPE_REPOSITORY"; then return 1; fi
    local legacy=0
    if [[ "$_SCOPE_REPOSITORY" == */*/* && -n "$repo" ]]; then
        if [[ "${repo,,}" == defaultcollection/* ]]; then
            legacy=1
        else
            local stripped="${repo#*/}"
            [[ "$stripped" == "$repo" || "$stripped" != */* ]] && legacy=1
        fi
    fi
    if [[ -n "$repo" && -n "$branch" && "$legacy" == "0" ]]; then return 1; fi
    return 0
}

copilot_session_in_scope() {
    local cwd="$1" repository="$2" branch="$3"
    if [[ -n "$_SCOPE_REPOSITORY" && -n "$repository" &&
          "${repository,,}" != "${_SCOPE_REPOSITORY,,}" ]]; then return 1; fi
    if [[ -n "$_SCOPE_BRANCH" && -n "$branch" ]] &&
       ! test "$branch" = "$_SCOPE_BRANCH"; then return 1; fi
    if [[ -n "$_SCOPE_REPOSITORY" && -n "$_SCOPE_BRANCH" &&
          -n "$repository" && -n "$branch" ]]; then return 0; fi
    test "$cwd" = "$_SCOPE_CWD"
}

# copilot_sessions [--all] [--id ID] [filters] — emit SHM_FS rows, newest first:
#   id  display  cwd  branch  repository  created  updated  eventCount  eventSize  path
# Without --all, --id, or --cwd, use origin/branch identity with legacy cwd fallback.
copilot_sessions() {
    local all=0 only_id='' id_glob='' repository='' branch='' recorded_cwd='' summary=''
    local before='' before_raw='' older='' now='' age_cutoff='' with_effective=0 skip_event_count=0
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --all) all=1; shift ;;
            --with-effective-identity) with_effective=1; shift ;;
            --skip-event-count) skip_event_count=1; shift ;;
            --id|--id-glob|--repository|--branch|--cwd|--summary|--updated-before|--older-than)
                [[ $# -ge 2 && -n "$2" ]] || { log_error "$1 requires a nonempty value."; return 1; }
                case "$1" in
                    --id) only_id="$2"; copilot_validate_session_id "$only_id" || return 1 ;;
                    --id-glob) id_glob="$2" ;;
                    --repository) repository="$2" ;;
                    --branch) branch="$2" ;;
                    --cwd) recorded_cwd="$2" ;;
                    --summary) summary="$2" ;;
                    --updated-before)
                        before_raw="$2"
                        before="$(copilot_timestamp "$2")" ||
                            { log_error '--updated-before requires an ISO 8601 date or timestamp.'; return 1; } ;;
                    --older-than) older="$2" ;;
                esac
                shift 2 ;;
            *) log_error "Unknown session filter: $1"; return 1 ;;
        esac
    done
    if [[ -n "$older" ]]; then
        [[ "$older" =~ ^([1-9][0-9]{0,8})([smhdw])$ ]] ||
            { log_error '--older-than requires a positive elapsed duration, e.g. 30d (1-999999999 s/m/h/d/w).'; return 1; }
        local amount="${BASH_REMATCH[1]}" unit="${BASH_REMATCH[2]}" multiplier
        case "$unit" in s) multiplier=1 ;; m) multiplier=60 ;; h) multiplier=3600 ;; d) multiplier=86400 ;; w) multiplier=604800 ;; esac
        now="$(date +%s.%N)" || return 1
        age_cutoff="$(( ${now%.*} - amount * multiplier )).${now#*.}"
    fi
    local state_dir; state_dir="$(copilot_session_state_dir)"
    [[ -d "$state_dir" ]] || return 0
    local _SCOPE_CWD _SCOPE_REPOSITORY _SCOPE_BRANCH
    copilot_session_scope

    if have_cmd node; then
        local scanner_args=(
            --state-dir "$state_dir"
            --scope-cwd "$_SCOPE_CWD"
            --scope-repository "$_SCOPE_REPOSITORY"
            --scope-branch "$_SCOPE_BRANCH"
        )
        [[ "$all" == "1" ]] && scanner_args+=(--all)
        [[ -n "$only_id" ]] && scanner_args+=(--id "$only_id")
        [[ -n "$id_glob" ]] && scanner_args+=(--id-glob "$id_glob")
        [[ -n "$repository" ]] && scanner_args+=(--repository "$repository")
        [[ -n "$branch" ]] && scanner_args+=(--branch "$branch")
        [[ -n "$recorded_cwd" ]] && scanner_args+=(--cwd "$recorded_cwd")
        [[ -n "$summary" ]] && scanner_args+=(--summary "$summary")
        [[ -n "$before_raw" ]] && scanner_args+=(--updated-before "$before_raw")
        [[ -n "$age_cutoff" ]] && scanner_args+=(--age-cutoff "$age_cutoff")
        [[ "$skip_event_count" == "1" ]] && scanner_args+=(--skip-event-count)
        [[ "$with_effective" == "1" ]] && scanner_args+=(--with-effective-identity)
        [[ "${VERBOSE:-0}" == "1" ]] && scanner_args+=(--verbose)
        node "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/session-store-scanner.js" "${scanner_args[@]}"
        return $?
    fi

    local dir ws
    local rows=()
    for dir in "$state_dir"/*/; do
        [[ -d "$dir" ]] || continue
        dir="${dir%/}"
        local id; id="$(basename -- "$dir")"
        [[ -n "$only_id" && "$id" != "$only_id" ]] && continue
        dir="$(copilot_resolve_session_dir "$id" 1)" || continue
        ws="$dir/workspace.yaml"
        [[ -f "$ws" ]] || continue

        local s_cwd s_updated s_created s_branch s_repo display
        s_cwd="$(copilot_ws_field "$ws" cwd)"
        s_updated="$(copilot_ws_field "$ws" updated_at)"
        s_created="$(copilot_ws_field "$ws" created_at)"
        s_branch="$(copilot_ws_field "$ws" branch)"
        s_repo="$(copilot_ws_field "$ws" repository)"
        display="$(copilot_display_name "$ws")"

        local updated_epoch='' sort_key='-999999999999999999' malformed=0
        if [[ -n "$s_created" ]] && ! copilot_timestamp "$s_created" >/dev/null; then
            log_error "Session '$id' has invalid created_at in '$ws'."
            malformed=1
        fi
        if [[ -n "$s_updated" ]]; then
            if updated_epoch="$(copilot_timestamp "$s_updated")"; then
                sort_key="$updated_epoch"
            else
                log_error "Session '$id' has invalid updated_at in '$ws'."
                malformed=1
            fi
        fi
        [[ "$malformed" == "0" ]] || continue

        if [[ -n "$id_glob" ]]; then copilot_glob_matches "$id" "$id_glob" || continue; fi
        if [[ -n "$repository" ]]; then
            [[ -n "$s_repo" ]] || continue
            copilot_glob_matches "$s_repo" "$repository" || continue
        fi
        if [[ -n "$branch" ]]; then
            [[ -n "$s_branch" ]] || continue
            copilot_glob_matches "$s_branch" "$branch" || continue
        fi
        if [[ -n "$recorded_cwd" ]]; then
            [[ -n "$s_cwd" ]] || continue
            copilot_glob_matches "$s_cwd" "$recorded_cwd" || continue
        fi
        if [[ -n "$summary" ]]; then copilot_glob_matches "$display" "$summary" || continue; fi

        if [[ -n "$before" ]]; then
            [[ -n "$updated_epoch" ]] || continue
            copilot_timestamp_before "$updated_epoch" "$before" || continue
        fi
        if [[ -n "$age_cutoff" ]]; then
            [[ -n "$updated_epoch" ]] || continue
            copilot_timestamp_before "$updated_epoch" "$age_cutoff" || continue
        fi

        local eff_cwd="$s_cwd" eff_repo="$s_repo" eff_branch="$s_branch"
        if [[ "$all" == "0" && -z "$only_id" && -z "$recorded_cwd" ]]; then
            if copilot_needs_identity_recovery "$s_repo" "$s_branch" && have_cmd node; then
                local rec_out rec_unavail='' rec_err=''
                if rec_out="$(node "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/session-identity.js" --args \
                    "$dir" "$s_cwd" "$s_repo" "$s_branch" "$_SCOPE_REPOSITORY" "$_SCOPE_BRANCH")"; then
                    IFS="$SHM_FS" read -r eff_cwd eff_repo eff_branch rec_unavail rec_err <<< "$rec_out"
                    if [[ -n "$rec_unavail" ]]; then
                        log_verbose "Identity recovery unavailable for Copilot session '$id': $rec_unavail"
                    fi
                    if [[ -n "$rec_err" ]]; then
                        log_error "Invalid identity recovery evidence for Copilot session '$id' in '$dir': $rec_err"
                    fi
                fi
            fi
            copilot_session_in_scope "$eff_cwd" "$eff_repo" "$eff_branch" || continue
        fi

        local events="$dir/events.jsonl" ecount=0 esize=0
        if [[ -f "$events" ]]; then
            if [[ "$skip_event_count" != "1" ]]; then
                ecount="$(wc -l < "$events" | tr -d ' ')"
            fi
            esize="$(stat -c '%s' "$events" 2>/dev/null || stat -f '%z' "$events" 2>/dev/null || echo 0)"
        fi

        if [[ "$with_effective" == "1" ]]; then
            rows+=("$sort_key$SHM_FS$id$SHM_FS$display$SHM_FS$s_cwd$SHM_FS$s_branch$SHM_FS$s_repo$SHM_FS$s_created$SHM_FS$s_updated$SHM_FS$ecount$SHM_FS$esize$SHM_FS$dir$SHM_FS$eff_repo$SHM_FS$eff_branch")
        else
            rows+=("$sort_key$SHM_FS$id$SHM_FS$display$SHM_FS$s_cwd$SHM_FS$s_branch$SHM_FS$s_repo$SHM_FS$s_created$SHM_FS$s_updated$SHM_FS$ecount$SHM_FS$esize$SHM_FS$dir")
        fi
    done

    [[ ${#rows[@]} -eq 0 ]] && return 0
    printf '%s\n' "${rows[@]}" | LC_ALL=C sort -s -t"$SHM_FS" -k1,1nr | cut -d"$SHM_FS" -f2-
}

# copilot_current_branch — best-effort current git branch, or empty.
copilot_current_branch() {
    git symbolic-ref --short HEAD 2>/dev/null || true
}

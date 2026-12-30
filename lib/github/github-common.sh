#!/usr/bin/env bash
# github-common.sh — shared runner, validators, redaction, and process-scoped
# multi-account auth helpers ported from Shmuelie.GitHub (Private/GitHubCli.ps1).
#
# Sourcing this file never invokes `gh`, performs network calls, or mutates auth.
# Source lib/common.sh first.

if [[ -n "${_SHM_GITHUB_COMMON_SOURCED:-}" ]]; then
    return 0
fi
_SHM_GITHUB_COMMON_SOURCED=1

# --- Redaction --------------------------------------------------------------

# github_redact_text TEXT — strip GitHub tokens, bearer/token auth headers, and
# named credential assignments from stderr/error output.
github_redact_text() {
    local text="${1:-}"
    [[ -n "$text" ]] || return 0
    printf '%s' "$text" | sed -E \
        -e 's/\b(gh[pousr]_[A-Za-z0-9]+|github_pat_[A-Za-z0-9_]+)\b/[REDACTED]/g' \
        -e 's/\b([Bb][Ee][Aa][Rr][Ee][Rr]|[Tt][Oo][Kk][Ee][Nn])[[:space:]]+[A-Za-z0-9._~+\/=-]{8,}/Bearer [REDACTED]/g' \
        -e 's/(\b([Gg][Hh]_[Tt][Oo][Kk][Ee][Nn]|[Gg][Ii][Tt][Hh][Uu][Bb]_[Tt][Oo][Kk][Ee][Nn]|[Aa][Cc][Cc][Ee][Ss][Ss][_-]?[Tt][Oo][Kk][Ee][Nn]|[Aa][Uu][Tt][Hh][Oo][Rr][Ii][Zz][Aa][Tt][Ii][Oo][Nn])\b["'\'']?[[:space:]]*[:=][[:space:]]*["'\'']?)[^[:space:]"'\'',;]+/\1[REDACTED]/g'
}

# --- Strict validators (matching Shmuelie.GitHub/Private/GitHubCli.ps1) -----

github_assert_hostname() {
    local LC_ALL=C host="${1:-}" param="${2:-Hostname}"
    local re='^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*$'
    if [[ -z "${host//[[:space:]]/}" || "$host" == -* || "$host" == *$'\n'* || ! "$host" =~ $re ]]; then
        die "Invalid GitHub hostname '$host' for $param."
    fi
}

github_assert_owner() {
    local LC_ALL=C owner="${1:-}" param="${2:-Owner}"
    local re='^[A-Za-z0-9][A-Za-z0-9-]{0,38}$'
    if [[ -z "${owner//[[:space:]]/}" || "$owner" == -* || "$owner" == *$'\n'* || ! "$owner" =~ $re ]]; then
        die "Invalid GitHub owner or account login '$owner' for $param."
    fi
}

github_assert_repository() {
    local LC_ALL=C repo="${1:-}" param="${2:-Repository}"
    local re='^([A-Za-z0-9.-]+/)?[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9._-]+$'
    if [[ -z "${repo//[[:space:]]/}" || "$repo" == -* || "$repo" == *".."* || "$repo" == *$'\n'* || ! "$repo" =~ $re ]]; then
        die "Invalid GitHub repository '$repo' for $param. Expected 'owner/repo' (or 'host/owner/repo')."
    fi
}

github_assert_ref_name() {
    local LC_ALL=C ref="${1:-}" param="${2:-Ref}"
    if [[ -z "${ref//[[:space:]]/}" ||
          "$ref" == -* || "$ref" == /* || "$ref" == */ ||
          "$ref" == .* || "$ref" == *. || "$ref" == *.lock ||
          "$ref" == *".."* || "$ref" == *"//"* || "$ref" == *"@{"* ||
          "$ref" == *"\\"* || "$ref" == *[[:cntrl:]]* ||
          "$ref" == *[[:space:]]* || "$ref" == *[~^:?*\[]* ]]; then
        die "Invalid Git reference name '$ref' for $param."
    fi
}

# github_assert_token_text VALUE PARAM [DISALLOW_LEADING_DASH=0] [ALLOW_NEWLINES=0]
github_assert_token_text() {
    local LC_ALL=C val="${1:-}" param="${2:-Value}" no_dash="${3:-0}" allow_nl="${4:-0}"
    if [[ -z "$val" ]]; then
        die "Parameter '$param' cannot be empty."
    fi
    if [[ "$allow_nl" == "1" ]]; then
        # Reject non-newline/non-tab ASCII control characters.
        local stripped="${val//$'\n'/}"
        stripped="${stripped//$'\r'/}"
        stripped="${stripped//$'\t'/}"
        if [[ "$stripped" == *[[:cntrl:]]* ]]; then
            die "Parameter '$param' cannot contain control characters."
        fi
    else
        if [[ "$val" == *[[:cntrl:]]* ]]; then
            die "Parameter '$param' cannot contain control characters."
        fi
    fi
    if [[ "$no_dash" == "1" && "$val" == -* ]]; then
        die "Parameter '$param' cannot start with '-'."
    fi
}

github_assert_positive_int() {
    local LC_ALL=C val="${1:-}" param="${2:-Value}" max="${3:-}"
    if [[ ! "$val" =~ ^[1-9][0-9]*$ ]]; then
        die "Invalid positive integer '$val' for $param."
    fi
    if [[ -n "$max" ]] && (( val > max )); then
        die "Parameter '$param' must be between 1 and $max (got '$val')."
    fi
}

github_normalize_color() {
    local LC_ALL=C raw="${1:-}" trimmed
    trimmed="${raw#\#}"
    if [[ ! "$trimmed" =~ ^[0-9A-Fa-f]{6}$ ]]; then
        die "Invalid hex color '$raw'. Expected a 6-digit RGB hex value (for example, '1D76DB')."
    fi
    printf '%s\n' "$trimmed"
}

# --- Confirmation gate ------------------------------------------------------

# github_confirm_action TARGET ACTION HIGH_IMPACT YES_FLAG CONFIRM_FLAG
# Returns 0 to proceed, 1 to skip (dry-run preview handled separately).
# High-impact operations fail closed without a TTY unless --yes is passed.
github_confirm_action() {
    local target="$1" action="$2" high_impact="${3:-0}" yes_flag="${4:-0}" confirm_flag="${5:-0}"
    if [[ "${DRY_RUN:-0}" == "1" ]]; then
        return 0
    fi
    if [[ "$yes_flag" == "1" ]]; then
        return 0
    fi
    if [[ "$high_impact" == "1" || "$confirm_flag" == "1" ]]; then
        if [[ ! -t 0 ]]; then
            die "Confirmation required to $action ($target). Pass --yes in non-interactive shells."
        fi
        local reply=''
        read -r -p "$action ($target)? [y/N] " reply
        [[ "$reply" =~ ^[Yy]$ ]] || die "Operation cancelled."
    fi
    return 0
}

# --- Core gh process runner -------------------------------------------------

github_resolve_cli() {
    local exe
    exe="$(command -v gh 2>/dev/null)" ||
        die "GitHub CLI (gh) was not found on PATH. Install it from https://cli.github.com/ and authenticate with 'gh auth login'."
    printf '%s\n' "$exe"
}

# Globals populated by github_invoke_cli:
#   GH_LAST_EXIT    exit code of gh
#   GH_LAST_STDOUT  captured stdout text
#   GH_LAST_STDERR  redacted stderr text (empty when sensitive)
GH_LAST_EXIT=0
GH_LAST_STDOUT=''
GH_LAST_STDERR=''

# _github_run_process GH_EXE TOKEN HOSTNAME ALLOWED_CODES SENSITIVE TIMEOUT ARGS...
_github_run_process() {
    local gh_exe="$1" token="$2" host="$3" allowed_csv="$4" sensitive="$5" timeout_sec="$6"
    shift 6

    local tmp_dir out_file err_file
    tmp_dir="$(mktemp -d)" || die "Failed to create temporary capture directory."
    chmod 700 "$tmp_dir"
    out_file="$tmp_dir/stdout"
    err_file="$tmp_dir/stderr"

    local exit_code=0
    set +e
    (
        if [[ -n "$token" ]]; then
            export GH_TOKEN="$token"
        fi
        if [[ -n "$host" ]]; then
            export GH_HOST="$host"
        fi
        if have_cmd timeout; then
            exec timeout --kill-after=5 "$timeout_sec" "$gh_exe" "$@" </dev/null
        else
            exec "$gh_exe" "$@" </dev/null
        fi
    ) >"$out_file" 2>"$err_file"
    exit_code=$?
    set -e

    if [[ "$exit_code" -eq 124 || "$exit_code" -eq 137 ]]; then
        rm -rf -- "$tmp_dir"
        die "GitHub CLI (gh) timed out after ${timeout_sec}s."
    fi

    # shellcheck disable=SC2034  # GH_LAST_EXIT is read by callers (e.g. github-pr checks)
    GH_LAST_EXIT="$exit_code"
    GH_LAST_STDOUT="$(cat -- "$out_file")"
    local raw_err=''
    raw_err="$(cat -- "$err_file")"
    rm -rf -- "$tmp_dir"

    if [[ "$sensitive" == "1" ]]; then
        GH_LAST_STDERR=''
    else
        GH_LAST_STDERR="$(github_redact_text "$raw_err")"
    fi

    # Check whether exit_code is in comma-separated allowed_csv.
    local allowed=0 code
    local -a codes=()
    IFS=',' read -r -a codes <<< "$allowed_csv"
    for code in "${codes[@]}"; do
        if [[ "$exit_code" == "$code" ]]; then
            allowed=1
            break
        fi
    done

    if [[ "$allowed" != "1" ]]; then
        local msg="GitHub CLI (gh) failed (exit code $exit_code)."
        if [[ "$sensitive" != "1" && -n "${GH_LAST_STDERR//[[:space:]]/}" ]]; then
            msg+=$'\n'"$GH_LAST_STDERR"
        fi
        die "$msg"
    fi
}

# github_invoke_cli ACCOUNT HOSTNAME ALLOWED_CODES SENSITIVE ARGS...
# Resolves an ephemeral GH_TOKEN via `gh auth token` when ACCOUNT is set and
# scopes GH_TOKEN/GH_HOST strictly to the child gh process (never calling
# `gh auth switch` and never mutating caller environment).
github_invoke_cli() {
    local account="$1" hostname="$2" allowed_csv="$3" sensitive="$4"
    shift 4

    [[ -z "$hostname" ]] || github_assert_hostname "$hostname" 'Hostname'
    [[ -z "$account" ]] || github_assert_owner "$account" 'Account'

    local timeout_sec="${SHM_GH_TIMEOUT:-120}"
    github_assert_positive_int "$timeout_sec" 'SHM_GH_TIMEOUT' 3600

    local gh_exe
    gh_exe="$(github_resolve_cli)"

    local resolved_token=''
    if [[ -n "$account" ]]; then
        local token_host="${hostname:-github.com}"
        _github_run_process "$gh_exe" '' '' '0' '1' "$timeout_sec" \
            auth token --hostname "$token_host" --user "$account"
        resolved_token="${GH_LAST_STDOUT#"${GH_LAST_STDOUT%%[![:space:]]*}"}"
        resolved_token="${resolved_token%"${resolved_token##*[![:space:]]}"}"
        if [[ -z "$resolved_token" ]]; then
            die "GitHub CLI returned an empty token for account '$account' on '$token_host'."
        fi
    fi

    _github_run_process "$gh_exe" "$resolved_token" "$hostname" "$allowed_csv" "$sensitive" "$timeout_sec" "$@"
}

# --- Table helper -----------------------------------------------------------

# github_print_table HEADER_TSV < ROWS_TSV — print a simple aligned table.
github_print_table() {
    local header="$1"
    {
        printf '%s\n' "$header"
        cat
    } | awk -F'\t' '
        {
            rows[NR] = $0
            if (NF > max_cols) max_cols = NF
            for (i = 1; i <= NF; i++) {
                len = length($i)
                if (len > widths[i]) widths[i] = len
            }
        }
        END {
            if (NR <= 1) exit 0
            for (r = 1; r <= NR; r++) {
                n = split(rows[r], cols, "\t")
                line = ""
                for (i = 1; i <= max_cols; i++) {
                    val = (i <= n) ? cols[i] : ""
                    if (i < max_cols) {
                        line = line sprintf("%-*s  ", widths[i], val)
                    } else {
                        line = line val
                    }
                }
                sub(/[[:space:]]+$/, "", line)
                print line
                if (r == 1) {
                    sep = ""
                    for (i = 1; i <= max_cols; i++) {
                        dash = ""
                        for (d = 0; d < widths[i]; d++) dash = dash "-"
                        if (i < max_cols) {
                            sep = sep sprintf("%-*s  ", widths[i], dash)
                        } else {
                            sep = sep dash
                        }
                    }
                    print sep
                }
            }
        }
    '
}

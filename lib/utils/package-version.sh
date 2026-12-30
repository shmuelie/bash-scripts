#!/usr/bin/env bash
# package-version.sh — arbitrary-length numeric package version comparison.
# Ported from Shmuelie.Utilities Compare-PackageVersion.
#
# Source lib/common.sh first.

if [[ -n "${_SHM_PACKAGE_VERSION_SOURCED:-}" ]]; then
    return 0
fi
_SHM_PACKAGE_VERSION_SOURCED=1

# package_version_validate VALUE [PARAM_NAME] — require dot-separated
# non-negative ASCII integer segments (1 or more segments). Fails closed on
# empty strings, whitespace, signs, empty segments, or non-ASCII digits.
package_version_validate() {
    local LC_ALL=C value="$1" param_name="${2:-Version}"
    local re='^[0-9]+(\.[0-9]+)*$'
    if [[ -z "$value" || "$value" == *$'\n'* || ! "$value" =~ $re ]]; then
        log_error "Invalid numeric package version '$value' for parameter '$param_name'. Expected dot-separated non-negative ASCII integer segments (for example '2.56.1.0.1')."
        return 1
    fi
}

# package_version_compare REFERENCE DIFFERENCE — compare two dot-separated
# non-negative ASCII integer version strings of arbitrary segment count and
# segment width, right-padding shorter inputs with 0. Prints -1, 0, or 1.
package_version_compare() {
    local LC_ALL=C left="$1" right="$2"
    package_version_validate "$left" 'ReferenceVersion' || return 1
    package_version_validate "$right" 'DifferenceVersion' || return 1

    local -a left_segs=() right_segs=()
    IFS='.' read -r -a left_segs <<< "$left"
    IFS='.' read -r -a right_segs <<< "$right"

    local max_len=${#left_segs[@]}
    if (( ${#right_segs[@]} > max_len )); then
        max_len=${#right_segs[@]}
    fi

    local i l r
    for ((i = 0; i < max_len; i++)); do
        l="${left_segs[i]:-0}"
        r="${right_segs[i]:-0}"
        # Strip leading zeros for arbitrary-precision decimal comparison.
        l="${l#"${l%%[!0]*}"}"; l="${l:-0}"
        r="${r#"${r%%[!0]*}"}"; r="${r:-0}"

        if (( ${#l} < ${#r} )); then
            printf '%s\n' -1
            return 0
        elif (( ${#l} > ${#r} )); then
            printf '%s\n' 1
            return 0
        elif [[ "$l" < "$r" ]]; then
            printf '%s\n' -1
            return 0
        elif [[ "$l" > "$r" ]]; then
            printf '%s\n' 1
            return 0
        fi
    done

    printf '0\n'
}

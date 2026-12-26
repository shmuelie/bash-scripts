#!/usr/bin/env bash
# Rustup toolchain and Cargo binary providers for package-update.

packages_rustup_available() { packages_require_tool rustup; }
packages_cargo_available() { packages_require_tool cargo; }

packages_rustup_toolchain_version() {
    local tc="$1" raw line version=''
    raw="$(rustup run "$tc" rustc --version)" || return $?
    while IFS= read -r line; do
        [[ -n "${line//[[:space:]]/}" ]] || continue
        if [[ "$line" =~ ^rustc[[:space:]]+([0-9]+\.[0-9]+.*)$ ]]; then
            version="${BASH_REMATCH[1]}"
        fi
        break
    done <<< "$raw"
    if [[ -z "$version" ]]; then
        log_error "Could not determine rustc version for toolchain: $tc"
        return 1
    fi
    printf '%s\n' "$version"
}

packages_rustup_discover() {
    local raw line tc version rows='[]'
    raw="$(rustup toolchain list)" || return $?
    while IFS= read -r line; do
        [[ -n "${line//[[:space:]]/}" ]] || continue
        [[ "$line" != 'no installed toolchains' ]] || continue
        read -r tc _ <<< "$line"
        package_validate_rustup_toolchain "$tc" || return 1
        version="$(packages_rustup_toolchain_version "$tc")" || return $?
        rows="$(jq -c --arg n "$tc" --arg v "$version" \
            '. + [{target:("toolchain:" + $n), name:$n, version:$v, proposedVersion:null}]' <<< "$rows")" || return 1
    done <<< "$raw"
    printf '%s\n' "$rows"
}

packages_rustup_update() {
    local name version
    name="$(jq -r .name <<< "$1")"
    rustup update "$name" >&2 || return $?
    version="$(packages_rustup_toolchain_version "$name")" || return $?
    jq -cn --arg v "$version" '{resultingVersion:$v}'
}

packages_cargo_inventory() {
    local raw line name ver source observed_ver rows='[]'
    raw="$(cargo install --list)" || return $?
    while IFS= read -r line; do
        [[ -n "${line//[[:space:]]/}" ]] || continue
        # Indented lines enumerate installed binaries under the preceding crate.
        [[ "$line" != [[:space:]]* ]] || continue
        if [[ "$line" =~ ^([^[:space:]]+)[[:space:]]+v([^[:space:]:]+):$ ]]; then
            name="${BASH_REMATCH[1]}"
            ver="${BASH_REMATCH[2]}"
            source=''
        elif [[ "$line" =~ ^([^[:space:]]+)[[:space:]]+v([^[:space:]]+)[[:space:]]+\((.+)\):$ ]]; then
            name="${BASH_REMATCH[1]}"
            ver="${BASH_REMATCH[2]}"
            source="${BASH_REMATCH[3]}"
        else
            log_error "Unrecognized cargo install --list entry: $line"
            return 1
        fi
        package_validate_cargo "$name" || return 1
        observed_ver="$ver"
        if [[ "$source" =~ \#([0-9a-fA-F]+)$ ]]; then
            observed_ver="${ver}+${BASH_REMATCH[1]}"
        fi
        rows="$(jq -c --arg n "$name" --arg v "$observed_ver" --arg s "$source" \
            '. + [{name:$n, version:$v, source:$s}]' <<< "$rows")" || return 1
    done <<< "$raw"
    printf '%s\n' "$rows"
}

packages_cargo_discover() {
    local inventory has_updater=0
    inventory="$(packages_cargo_inventory)" || return $?
    ! have_cmd cargo-install-update || has_updater=1
    jq -c --argjson has_updater "$has_updater" 'map(
        if $has_updater == 1 then
            {target:("crate:" + .name), name:.name, version:.version,
             proposedVersion:null, updater:"cargo-install-update"}
        elif .source == "" then
            {target:("crate:" + .name), name:.name, version:.version,
             proposedVersion:null, updater:"cargo-install"}
        else
            {target:("crate:" + .name), name:.name, version:.version,
             proposedVersion:null,
             skipReason:("Non-crates.io install (" + .source + "); install cargo-install-update to update without clobbering git or local installs.")}
        end)' <<< "$inventory"
}

packages_cargo_update() {
    local name updater raw
    name="$(jq -r .name <<< "$1")"
    updater="$(jq -r .updater <<< "$1")"
    case "$updater" in
        cargo-install-update)
            cargo install-update "$name" >&2 || return $?
            ;;
        cargo-install)
            cargo install -q "$name" >&2 || return $?
            ;;
        *)
            log_error "Unknown cargo updater strategy: $updater"
            return 1
            ;;
    esac
    raw="$(packages_cargo_inventory)" || return $?
    jq -ce --arg n "$name" 'map(select(.name == $n)) |
        if length == 1 and (.[0].version | type == "string" and length > 0)
        then {resultingVersion:.[0].version}
        else error("Could not uniquely observe installed cargo crate version for " + $n) end' <<< "$raw"
}

packages_register rustup packages_rustup_available packages_rustup_discover packages_rustup_update
packages_register cargo packages_cargo_available packages_cargo_discover packages_cargo_update

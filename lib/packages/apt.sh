#!/usr/bin/env bash
# Opt-in APT system package provider for package-update.

packages_apt_euid() {
    printf '%s\n' "${SHM_EUID:-$EUID}"
}

packages_apt_available() {
    packages_require_tool apt-get || return 1
    if [[ "$(packages_apt_euid)" != 0 ]] && ! have_cmd sudo; then
        printf 'Optional command sudo is required to update APT packages as a non-root user; nothing was installed.\n'
        return 1
    fi
}

packages_apt_as_root() {
    local non_interactive="$1"; shift
    if [[ "$(packages_apt_euid)" == 0 ]]; then
        DEBIAN_FRONTEND=noninteractive "$@"
    else
        local -a sudo_args=(sudo)
        [[ "$non_interactive" != true ]] || sudo_args+=(-n)
        "${sudo_args[@]}" -- env DEBIAN_FRONTEND=noninteractive "$@"
    fi
}

packages_apt_simulate_inventory() {
    local options="$1" full_upgrade subcmd raw line pkg old_ver new_ver rows='[]'
    local re_upgrade='^Inst[[:space:]]+([^[:space:]]+)[[:space:]]+\[([^]]+)\][[:space:]]+\(([^[:space:])]+)'
    local re_install='^Inst[[:space:]]+([^[:space:]]+)[[:space:]]+\(([^[:space:])]+)'
    full_upgrade="$(jq -r 'if has("fullUpgrade") then .fullUpgrade else true end' <<< "$options")"
    subcmd=full-upgrade
    [[ "$full_upgrade" == true ]] || subcmd=upgrade
    raw="$(apt-get --simulate "$subcmd")" || return $?
    while IFS= read -r line; do
        if [[ "$line" =~ $re_upgrade ]]; then
            pkg="${BASH_REMATCH[1]}"
            old_ver="${BASH_REMATCH[2]}"
            new_ver="${BASH_REMATCH[3]}"
            rows="$(jq -c --arg n "$pkg" --arg o "$old_ver" --arg p "$new_ver" \
                '. + [{name:$n, version:$o, proposedVersion:$p}]' <<< "$rows")" || return 1
        elif [[ "$line" =~ $re_install ]]; then
            pkg="${BASH_REMATCH[1]}"
            new_ver="${BASH_REMATCH[2]}"
            rows="$(jq -c --arg n "$pkg" --arg p "$new_ver" \
                '. + [{name:$n, version:null, proposedVersion:$p}]' <<< "$rows")" || return 1
        fi
    done <<< "$raw"
    printf '%s\n' "$rows"
}

packages_apt_discover() {
    local inventory
    inventory="$(packages_apt_simulate_inventory "$1")" || return $?
    jq -cn --argjson inv "$inventory" \
        '[{target:"system:apt", version:null, proposedVersion:null, inventory:$inv}]'
}

packages_apt_update() {
    local options="$2" full_upgrade autoremove non_interactive subcmd inventory
    full_upgrade="$(jq -r 'if has("fullUpgrade") then .fullUpgrade else true end' <<< "$options")"
    autoremove="$(jq -r 'if has("autoremove") then .autoremove else true end' <<< "$options")"
    non_interactive="$(jq -r '.nonInteractive // false' <<< "$options")"
    subcmd=full-upgrade
    [[ "$full_upgrade" == true ]] || subcmd=upgrade
    local -a upgrade_args=(apt-get "$subcmd" -yqq)
    [[ "$autoremove" != true ]] || upgrade_args+=(--autoremove)
    packages_apt_as_root "$non_interactive" apt-get update -qq >&2 || return $?
    packages_apt_as_root "$non_interactive" "${upgrade_args[@]}" >&2 || return $?
    inventory="$(packages_apt_simulate_inventory "$options")" || return $?
    jq -cn --argjson i "$inventory" '{bulk:true,status:"Updated",resultingVersion:null,
        resultingInventory:$i,reason:"APT cache refresh and package upgrade completed; resultingInventory lists any remaining simulated upgrades."}'
}

packages_register apt packages_apt_available packages_apt_discover packages_apt_update 0

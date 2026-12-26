#!/usr/bin/env bash
# Copilot CLI and plugin provider for package-update.

packages_copilot_available() { packages_require_tool copilot; }

packages_copilot_cli_version() {
    local raw line version=''
    raw="$(copilot --version)" || return $?
    while IFS= read -r line; do
        [[ -n "${line//[[:space:]]/}" ]] || continue
        if [[ "$line" =~ ([0-9]+\.[0-9]+(\.[0-9]+)?([+-][A-Za-z0-9.+_-]+)?) ]]; then
            version="${BASH_REMATCH[1]%.}"
        fi
        break
    done <<< "$raw"
    if [[ -z "$version" ]]; then
        log_error 'Could not determine installed Copilot CLI version.'
        return 1
    fi
    printf '%s\n' "$version"
}

packages_copilot_plugins_inventory() {
    local raw
    raw="$("$_SHM_ROOT/bin/copilot-plugin" list --json)" || return $?
    jq -ce 'if type == "array" then map(select(.managed == true)) else error("Expected array") end' <<< "$raw" || {
        log_error 'Invalid Copilot plugin inventory.'
        return 1
    }
}

packages_copilot_discover() {
    local version inventory
    version="$(packages_copilot_cli_version)" || return $?
    inventory="$(packages_copilot_plugins_inventory)" || return $?
    jq -cn --arg v "$version" --argjson inv "$inventory" '
        [{target:"cli:copilot", kind:"cli", version:$v, proposedVersion:null}]
        + (if ($inv | length) > 0
           then [{target:"plugins:all", kind:"plugins", version:null, proposedVersion:null, inventory:$inv}]
           else [] end)'
}

packages_copilot_update() {
    local kind channel version inventory
    kind="$(jq -r .kind <<< "$1")"
    case "$kind" in
        cli)
            channel="$(jq -r '.channel // "stable"' <<< "$2")"
            copilot update "$channel" >&2 || return $?
            version="$(packages_copilot_cli_version)" || return $?
            jq -cn --arg v "$version" '{resultingVersion:$v}'
            ;;
        plugins)
            "$_SHM_ROOT/bin/copilot-plugin" update --all >&2 || return $?
            inventory="$(packages_copilot_plugins_inventory)" || return $?
            jq -cn --argjson i "$inventory" '{bulk:true,status:"Updated",resultingVersion:null,
                resultingInventory:$i,reason:"Native bulk update completed for installed Copilot plugins; individual plugin outcomes are not reported."}'
            ;;
        *)
            log_error "Unknown copilot update target kind: $kind"
            return 1
            ;;
    esac
}

packages_register copilot packages_copilot_available packages_copilot_discover packages_copilot_update

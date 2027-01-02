#!/usr/bin/env bash

# HyprVibe Headless OS, Hardware, Checksum, Elevation & D-Bus Primitives
# Zero TUI/ANSI/gum dependencies; sourced by common.sh, hyprvibe-theme, helpers, and plugins.

if [[ -n "${_HYPRVIBE_SYS_LOADED:-}" ]]; then
    return 0
fi
_HYPRVIBE_SYS_LOADED=1

_sys_log_error() {
    if declare -F log_error >/dev/null 2>&1; then
        log_error "$1"
    else
        printf '[ERROR] %s\n' "$1" >&2
    fi
}

resolve_user_home() {
    if [[ -n "${USER_HOME:-}" ]]; then
        printf '%s\n' "${USER_HOME}"
        return 0
    fi

    local resolved_home
    resolved_home="$(getent passwd "$(id -u)" 2>/dev/null | cut -d: -f6 || true)"

    if [[ -n "$resolved_home" ]]; then
        printf '%s\n' "$resolved_home"
    else
        printf '%s\n' "${HOME}"
    fi
}

# Only two canonical install roots are allowed for HyprVibe:
#   1) $USER_HOME/hyprvibe
#   2) $USER_HOME/.local/share/hyprvibe
is_allowed_hyprvibe_dir() {
    local candidate="$1"
    local home_dir="${2:-$(resolve_user_home)}"
    local resolved_home resolved_candidate
    resolved_home="$(realpath -m "$home_dir")"
    resolved_candidate="$(realpath -m "$candidate")"
    [[ -n "$resolved_home" && "$resolved_home" != "/" ]] || return 1
    [[ "$resolved_candidate" == "${resolved_home}/hyprvibe" || "$resolved_candidate" == "${resolved_home}/.local/share/hyprvibe" ]]
}

resolve_hyprvibe_repo_dir() {
    local home_dir="${1:-$(resolve_user_home)}"
    local resolved_home
    resolved_home="$(realpath -m "$home_dir")"
    if [[ -n "${HYPRVIBE_TARGET_DIR:-}" ]] && is_allowed_hyprvibe_dir "$HYPRVIBE_TARGET_DIR" "$resolved_home"; then
        realpath -m "$HYPRVIBE_TARGET_DIR"
        return 0
    fi
    local repo_path_file="${XDG_STATE_HOME:-${resolved_home}/.local/state}/hyprvibe/repo.path"
    if [[ -r "$repo_path_file" ]]; then
        local recorded=""
        recorded="$(tr -d '[:space:]' < "$repo_path_file")"
        if [[ -n "$recorded" ]] && is_allowed_hyprvibe_dir "$recorded" "$resolved_home" && [[ -d "${recorded}/dotfiles" ]]; then
            printf '%s\n' "$recorded"
            return 0
        fi
    fi
    if [[ -d "${resolved_home}/.local/share/hyprvibe/dotfiles" && ! -d "${resolved_home}/hyprvibe/dotfiles" ]]; then
        printf '%s\n' "${resolved_home}/.local/share/hyprvibe"
        return 0
    fi
    printf '%s\n' "${resolved_home}/hyprvibe"
}

detect_distro_id() {
    local os_release_file="${OS_RELEASE_FILE:-/etc/os-release}"
    DETECTED_DISTRO_ID=""
    DETECTED_DISTRO_NAME=""
    if [[ ! -f "$os_release_file" ]]; then
        return 1
    fi

    local os_id="" os_id_like="" os_pretty_name=""
    os_id="$(grep -E '^ID=' "$os_release_file" | cut -d= -f2 | tr -d '"' || true)"
    os_id_like="$(grep -E '^ID_LIKE=' "$os_release_file" | cut -d= -f2 | tr -d '"' || true)"
    os_pretty_name="$(grep -E '^PRETTY_NAME=' "$os_release_file" | cut -d= -f2 | tr -d '"' || true)"

    if [[ "$os_id" == "cachyos" || "$os_id_like" == *"cachyos"* ]]; then
        DETECTED_DISTRO_ID="cachyos"
        DETECTED_DISTRO_NAME="${os_pretty_name:-CachyOS Linux}"
        return 0
    elif [[ "$os_id" == "arch" || "$os_id_like" == *"arch"* ]]; then
        DETECTED_DISTRO_ID="arch"
        DETECTED_DISTRO_NAME="${os_pretty_name:-Arch Linux}"
        return 0
    fi

    DETECTED_DISTRO_NAME="${os_pretty_name:-${os_id:-Linux}}"
    return 1
}

is_laptop_chassis() {
    local ps_dir="${SYSFS_POWER_SUPPLY_DIR:-/sys/class/power_supply}"
    local bl_dir="${SYSFS_BACKLIGHT_DIR:-/sys/class/backlight}"
    local entry
    if [[ -d "$ps_dir" ]]; then
        shopt -s nullglob
        for entry in "${ps_dir}"/BAT* "${ps_dir}"/CMB*; do
            if [[ -d "$entry" ]]; then
                shopt -u nullglob
                return 0
            fi
        done
        shopt -u nullglob
    fi
    if [[ -d "$bl_dir" ]] && [[ -n "$(ls -A "$bl_dir" 2>/dev/null || true)" ]]; then
        return 0
    fi
    return 1
}

detect_bootloader_kind() {
    local boot_dir="${BOOT_DIR:-/boot}"
    if [[ -d "${boot_dir}/limine" || -f "${boot_dir}/limine.conf" || -f "${boot_dir}/limine/limine.conf" ]]; then
        printf 'limine\n'
    elif [[ "$boot_dir" == "/boot" ]] && { [[ -f /etc/default/limine ]] || command -v limine-update >/dev/null 2>&1; }; then
        printf 'limine\n'
    elif [[ -d "${boot_dir}/loader/entries" || -d "${boot_dir}/efi/loader/entries" ]]; then
        printf 'systemd-boot\n'
    elif [[ -d "${boot_dir}/grub" ]] || [[ "$boot_dir" == "/boot" && -f /etc/default/grub ]]; then
        printf 'grub\n'
    elif [[ "$boot_dir" == "/boot" ]] && command -v bootctl >/dev/null 2>&1; then
        printf 'systemd-boot\n'
    else
        printf 'unknown\n'
    fi
}

# Discovers laptop battery charge-cap sysfs nodes.
# Populates: HYPRVIBE_BAT_IDEAPAD_PATH, HYPRVIBE_BAT_THRESHOLD_PATH, HYPRVIBE_BAT_START_THRESHOLD_PATH
discover_battery_conservation_nodes() {
    local ps_dir="${SYSFS_POWER_SUPPLY_DIR:-/sys/class/power_supply}"
    local plat_dir="${SYSFS_PLATFORM_DIR:-/sys/devices}"
    HYPRVIBE_BAT_IDEAPAD_PATH=""
    HYPRVIBE_BAT_THRESHOLD_PATH=""
    HYPRVIBE_BAT_START_THRESHOLD_PATH=""

    local candidate ps ps_scope
    if [[ "$plat_dir" == "/sys/devices" ]]; then
        for candidate in \
            "/sys/bus/platform/drivers/ideapad_acpi/VPC2004:00/conservation_mode" \
            "/sys/devices/platform/ideapad_acpi/VPC2004:00/conservation_mode"; do
            if [[ -f "$candidate" ]]; then
                HYPRVIBE_BAT_IDEAPAD_PATH="$candidate"
                break
            fi
        done
    fi
    if [[ -z "$HYPRVIBE_BAT_IDEAPAD_PATH" && -d "$plat_dir" ]]; then
        candidate="$(find "$plat_dir" -maxdepth 5 -name "conservation_mode" 2>/dev/null | head -n 1 || true)"
        [[ -n "$candidate" && -f "$candidate" ]] && HYPRVIBE_BAT_IDEAPAD_PATH="$candidate"
    fi

    if [[ -d "$ps_dir" ]]; then
        for ps in "$ps_dir"/*; do
            [[ -d "$ps" && -f "$ps/charge_control_end_threshold" ]] || continue
            if [[ -f "$ps/scope" ]]; then
                ps_scope="$(< "$ps/scope")"
                ps_scope="${ps_scope//[[:space:]]/}"
                [[ "$ps_scope" == "Device" ]] && continue
            fi
            HYPRVIBE_BAT_THRESHOLD_PATH="$ps/charge_control_end_threshold"
            [[ -f "$ps/charge_control_start_threshold" ]] && HYPRVIBE_BAT_START_THRESHOLD_PATH="$ps/charge_control_start_threshold"
            break
        done
    fi

    [[ -n "$HYPRVIBE_BAT_IDEAPAD_PATH" || -n "$HYPRVIBE_BAT_THRESHOLD_PATH" ]]
}

require_command() {
    local cmd="$1"
    if ! command -v "$cmd" >/dev/null 2>&1; then
        _sys_log_error "Required command not found: $cmd"
        return 1
    fi
}

require_opt_arg() {
    if (( $# < 2 )) || [[ -z "${2:-}" ]]; then
        _sys_log_error "Option $1 requires a value."
        return 2
    fi
}

verify_sha256() {
    local file="$1"
    local expected="${2,,}"
    local actual=""
    if ! command -v sha256sum >/dev/null 2>&1; then
        _sys_log_error "Missing required command: sha256sum"
        return 1
    fi
    if [[ ! "$expected" =~ ^[0-9a-f]{64}$ ]]; then
        _sys_log_error "Missing or invalid SHA-256 checksum for $(basename "$file")."
        return 1
    fi
    actual="$(sha256sum "$file" | awk '{print tolower($1)}')"
    if [[ "$actual" != "$expected" ]]; then
        _sys_log_error "SHA-256 mismatch for $(basename "$file"): expected=${expected} actual=${actual}"
        return 1
    fi
    return 0
}

elevate_cmd() {
    local target="$1"
    shift
    if [[ -w "$(dirname "$target")" || "$EUID" -eq 0 ]]; then
        "$@"
    else
        sudo "$@"
    fi
}

effective_dbus_addr() {
    if [[ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ]]; then
        printf '%s\n' "$DBUS_SESSION_BUS_ADDRESS"
        return 0
    fi
    if (( ${IS_SANDBOX_HOME:-0} == 0 )); then
        local bus_sock="${XDG_RUNTIME_DIR:-/run/user/${UID}}/bus"
        if [[ -S "$bus_sock" ]]; then
            printf 'unix:path=%s\n' "$bus_sock"
            return 0
        fi
    fi
    return 1
}

run_gsettings_batch() {
    (( $# >= 3 )) || return 0
    local gs_bin="" bus_addr=""
    gs_bin="$(command -v gsettings 2>/dev/null || true)"
    [[ -n "$gs_bin" ]] || return 0
    bus_addr="$(effective_dbus_addr || true)"
    if [[ -n "$bus_addr" ]]; then
        while (( $# >= 3 )); do
            if (( ${IS_SANDBOX_HOME:-0} == 1 )) && [[ "$gs_bin" == /usr/* ]]; then
                GSETTINGS_BACKEND=memory DBUS_SESSION_BUS_ADDRESS="$bus_addr" "$gs_bin" set "$1" "$2" "$3" 2>/dev/null || true
            else
                DBUS_SESSION_BUS_ADDRESS="$bus_addr" "$gs_bin" set "$1" "$2" "$3" 2>/dev/null || true
            fi
            shift 3
        done
    elif (( ${IS_SANDBOX_HOME:-0} == 0 )) && command -v dbus-run-session >/dev/null 2>&1; then
        dbus-run-session -- bash -c '
            gs="$1"; shift
            while (( $# >= 3 )); do
                "$gs" set "$1" "$2" "$3" 2>/dev/null || true
                shift 3
            done
        ' _ "$gs_bin" "$@" >/dev/null 2>&1 || true
    fi
}

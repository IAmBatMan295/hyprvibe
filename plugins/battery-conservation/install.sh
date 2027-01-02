#!/usr/bin/env bash

set -euE -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd -- "${SCRIPT_DIR}/../.." && pwd)"
SYS_LIB="${ROOT_DIR}/bin/lib/sys.sh"

if [[ -r "$SYS_LIB" ]]; then
    # shellcheck disable=SC1090
    source "$SYS_LIB"
fi

PLUGIN_NAME="Battery Conservation Mode"
PLUGIN_TITLE="Battery Conservation Mode"
PLUGIN_DESC="Laptop charge cap (Lenovo/ThinkPad/ASUS/Framework/Dell — hardware-dependent, may not work on all hardware)"
PLUGIN_REQUIRES="laptop"

log_info() {
    printf "[INFO] %s\n" "$1"
}

log_success() {
    printf "[OK] %s\n" "$1"
}

log_warn() {
    printf "[WARN] %s\n" "$1"
}

log_error() {
    printf "[ERROR] %s\n" "$1" >&2
}

echo "==> Installing Plugin: ${PLUGIN_NAME}"

SYSFS_POWER_SUPPLY_DIR="${SYSFS_POWER_SUPPLY_DIR:-/sys/class/power_supply}"
SYSFS_PLATFORM_DIR="${SYSFS_PLATFORM_DIR:-/sys/devices}"
UDEV_RULE_FILE="${UDEV_RULE_FILE:-/etc/udev/rules.d/99-battery-conservation.rules}"
HYPRVIBE_SKIP_SUDO="${HYPRVIBE_SKIP_SUDO:-0}"

# Probe for Lenovo ideapad_acpi conservation_mode OR generic kernel charge_control_end_threshold
discover_battery_conservation_nodes || true
found_ideapad="${HYPRVIBE_BAT_IDEAPAD_PATH:-}"
found_threshold="${HYPRVIBE_BAT_THRESHOLD_PATH:-}"
found_start_threshold="${HYPRVIBE_BAT_START_THRESHOLD_PATH:-}"

if [[ -n "$found_ideapad" || -n "$found_threshold" ]]; then
    [[ -n "$found_ideapad" ]] && log_success "Detected Lenovo conservation node: ${found_ideapad}"
    [[ -n "$found_threshold" ]] && log_success "Detected power_supply charge limit node: ${found_threshold}"

    rules_content="# HyprVibe battery charge conservation rules (wheel group writable)"$'\n'
    if [[ -n "$found_ideapad" ]]; then
        ideapad_dev="$(basename "$(dirname "$found_ideapad")")"
        if [[ "$ideapad_dev" =~ ^([A-Za-z0-9_-]+): ]]; then
            ideapad_dev="${BASH_REMATCH[1]}:*"
        else
            ideapad_dev="VPC2004:*"
        fi
        rules_content+="ACTION==\"add|change\", SUBSYSTEM==\"platform\", KERNEL==\"${ideapad_dev}\", TEST==\"conservation_mode\", RUN+=\"/bin/chgrp wheel %S%p/conservation_mode\", RUN+=\"/bin/chmod 0660 %S%p/conservation_mode\""$'\n'
    fi
    if [[ -n "$found_threshold" ]]; then
        rules_content+='ACTION=="add|change", SUBSYSTEM=="power_supply", TEST=="charge_control_end_threshold", RUN+="/bin/chgrp wheel %S%p/charge_control_end_threshold", RUN+="/bin/chmod 0660 %S%p/charge_control_end_threshold"'$'\n'
        rules_content+='ACTION=="add|change", SUBSYSTEM=="power_supply", TEST=="charge_control_start_threshold", RUN+="/bin/chgrp wheel %S%p/charge_control_start_threshold", RUN+="/bin/chmod 0660 %S%p/charge_control_start_threshold"'$'\n'
    fi

    log_info "Creating udev rule at ${UDEV_RULE_FILE}"
    if [[ "$HYPRVIBE_SKIP_SUDO" == "1" || -w "$(dirname "$UDEV_RULE_FILE")" ]]; then
        mkdir -p "$(dirname "$UDEV_RULE_FILE")"
        printf '%s' "$rules_content" > "$UDEV_RULE_FILE"
    else
        if ! printf '%s' "$rules_content" | sudo tee "$UDEV_RULE_FILE" >/dev/null; then
            log_error "Failed to write udev rule at ${UDEV_RULE_FILE}."
            exit 1
        fi
        if command -v udevadm >/dev/null 2>&1; then
            sudo udevadm control --reload-rules >/dev/null 2>&1 || log_warn "Could not reload udev rules."
        fi
        [[ -n "$found_ideapad" ]] && { sudo chgrp wheel "$found_ideapad" 2>/dev/null && sudo chmod 660 "$found_ideapad" 2>/dev/null || log_warn "Could not update permissions on ${found_ideapad}"; }
        [[ -n "$found_threshold" ]] && { sudo chgrp wheel "$found_threshold" 2>/dev/null && sudo chmod 660 "$found_threshold" 2>/dev/null || log_warn "Could not update permissions on ${found_threshold}"; }
        [[ -n "$found_start_threshold" ]] && { sudo chgrp wheel "$found_start_threshold" 2>/dev/null && sudo chmod 660 "$found_start_threshold" 2>/dev/null || log_warn "Could not update permissions on ${found_start_threshold}"; }
    fi

    log_success "${PLUGIN_NAME} configured successfully."
else
    log_warn "No supported battery conservation / charge threshold hardware detected on this machine."
    log_info "Plugin registered, but feature will remain inactive until run on supported hardware."
fi

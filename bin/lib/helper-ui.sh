#!/usr/bin/env bash
# Shared helper window launcher, visual header, error trap, and q-to-close utilities.

if [[ -n "${_HYPRVIBE_HELPER_UI_LOADED:-}" ]]; then
    return 0
fi
_HYPRVIBE_HELPER_UI_LOADED=1

HELPER_HEADLESS="${HELPER_HEADLESS:-false}"
HELPER_FAIL_HANDLED=false

# Shared ANSI palette for rich terminal helpers
CLR_RESET="\033[0m"
CLR_BOLD="\033[1m"
CLR_GREEN="\033[32m"
CLR_RED="\033[31m"
CLR_YELLOW="\033[33m"
CLR_CYAN="\033[36m"
CLR_GRAY="\033[90m"
export CLR_RESET CLR_BOLD CLR_GREEN CLR_RED CLR_YELLOW CLR_CYAN CLR_GRAY

helper_has_flag() {
    local bypass_list="$1"
    shift
    local arg flag
    for arg in "$@"; do
        for flag in $bypass_list; do
            if [[ "$arg" == "$flag" ]]; then
                return 0
            fi
        done
    done
    return 1
}

helper_maybe_spawn_window() {
    local self_path="$1"
    # Keep positional sizing parameters accepted for backward compatibility,
    # but always open helpers as a full tiled Foot window (no cramped floating popup).
    local bypass_flags="${6:---inner --headless}"
    shift 6

    if helper_has_flag "$bypass_flags" "$@"; then
        return 0
    fi

    if ! command -v hyprctl >/dev/null 2>&1 || ! pgrep -x Hyprland >/dev/null 2>&1; then
        return 0
    fi

    local script_file title
    script_file="$(readlink -f "$self_path")"
    title="${HELPER_TITLE:-hyprvibe Helper}"
    if command -v setsid >/dev/null 2>&1; then
        setsid -f foot -T "$title" -- bash "$script_file" --inner "$@" </dev/null >/dev/null 2>&1
    else
        foot -T "$title" -- bash "$script_file" --inner "$@" </dev/null >/dev/null 2>&1 &
    fi
    exit 0
}

helper_print_title() {
    local title="${HELPER_TITLE:-hyprvibe Helper}"
    local icon="${HELPER_ICON:-*}"
    local rule_len=$(( ${#title} + 6 ))
    (( rule_len < 44 )) && rule_len=44
    local rule=""
    printf -v rule '%*s' "$rule_len" ''
    rule="${rule// /─}"

    printf '\n'
    printf '  %b%s%b  %b%s%b\n' "${CLR_CYAN}" "$icon" "${CLR_RESET}" "${CLR_BOLD}" "$title" "${CLR_RESET}"
    printf '  %b%s%b\n\n' "${CLR_GRAY}" "$rule" "${CLR_RESET}"
}

helper_notify() {
    local urgency="$1"
    local message="$2"
    if command -v notify-send >/dev/null 2>&1; then
        notify-send -u "$urgency" -a "${HELPER_TITLE:-hyprvibe}" "${HELPER_TITLE:-hyprvibe}" "$message" 2>/dev/null || true
    fi
}

helper_wait_for_q() {
    if [[ "${HELPER_HEADLESS:-false}" == "true" ]]; then
        return 0
    fi

    local prompt="${1:-  Press 'q' to close...}"
    printf '\n%b%s%b' "${CLR_GRAY}" "$prompt" "${CLR_RESET}"
    local key=""
    while IFS= read -rsn1 key; do
        if [[ "$key" == "q" || "$key" == "Q" ]]; then
            printf '\n'
            return 0
        fi
    done
    printf '\n'
    return 0
}

helper_fail() {
    local msg="${1:-Operation failed.}"
    trap - ERR
    HELPER_FAIL_HANDLED=true
    printf '\n  %b[✗] Error:%b %s\n' "${CLR_RED}${CLR_BOLD}" "${CLR_RESET}" "$msg" >&2
    helper_notify critical "$msg"
    helper_wait_for_q "  Press 'q' to close..."
    exit 1
}

helper_on_err() {
    local line="${1:-?}"
    trap - ERR
    if [[ "${HELPER_FAIL_HANDLED:-false}" == "true" ]]; then
        exit 1
    fi
    HELPER_FAIL_HANDLED=true
    printf '\n  %b[✗] Unexpected error at line %s.%b\n' "${CLR_RED}${CLR_BOLD}" "$line" "${CLR_RESET}" >&2
    helper_notify critical "Unexpected error at line ${line}"
    helper_wait_for_q "  Press 'q' to close..."
    exit 1
}

helper_enable_error_pause() {
    set -E
    trap 'helper_on_err "$LINENO"' ERR
}

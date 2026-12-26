#!/usr/bin/env bash

set -eEuo pipefail

SCRIPT_SOURCE="${BASH_SOURCE[0]:-$0}"
SCRIPT_DIR="$(cd -- "$(dirname -- "${SCRIPT_SOURCE}")" && pwd)"
COMMON_LIB="${SCRIPT_DIR}/lib/common.sh"

if [[ -r "$COMMON_LIB" ]]; then
    # shellcheck disable=SC1090
    source "$COMMON_LIB"
else
    echo "Error: Missing shared installer library: ${COMMON_LIB}" >&2
    exit 1
fi

HYPRVIBE_REPO_URL="${HYPRVIBE_REPO_URL:-https://github.com/IAmBatMan295/hyprvibe.git}"
USER_HOME="$(resolve_user_home)"
HYPRVIBE_TARGET_DIR="${HYPRVIBE_TARGET_DIR:-$(resolve_hyprvibe_repo_dir "$USER_HOME")}"
MODULES_DIR="$SCRIPT_DIR"
INSTALL_LOG_FILE="${USER_HOME}/hyprvibe-log.txt"
STATE_DIR="${XDG_STATE_HOME:-${USER_HOME}/.local/state}/hyprvibe"
INSTALL_STATE_FILE="${STATE_DIR}/install.state"

HYPRVIBE_AUTO_YES="false"
HYPRVIBE_RESUME="false"
HYPRVIBE_DRY_RUN="false"
HYPRVIBE_VERBOSE="${HYPRVIBE_VERBOSE:-0}"
HYPRVIBE_PROFILE="${HYPRVIBE_PROFILE:-}"
HYPRVIBE_PROFILE_SET="false"
DETECTED_DISTRO_ID=""
DETECTED_DISTRO_NAME=""

SUDO_KEEPALIVE_PID=""
CLONE_TMP_DIR=""
CURRENT_STEP_LABEL="initialization"

STEP_COMPLETED=()
STEP_WARNINGS=()
STEP_SKIPPED=()
STEP_HISTORY=()

_build_install_stage() {
    local step_num="$1"
    local total="$2"
    local step_title="$3"
    local pad
    pad="$(ui_content_pad)"

    # Fixed est_height=24 keeps the logo and progress bar pinned rock-solid across steps
    ui_draw_stage 24
    ui_progress_bar "$step_num" "$total"

    if (( ${#STEP_HISTORY[@]} > 0 )); then
        printf '\n'
        local hline
        for hline in "${STEP_HISTORY[@]}"; do
            printf '%s  %s\n' "$pad" "$hline"
        done
    fi

    log_step "$step_num" "$total" "$step_title"
}

render_install_stage() {
    ui_render_frame _build_install_stage "$@"
}

cleanup_install_session() {
    ui_leave_stage
    stop_sudo_keepalive
}

on_error() {
    local line_no="$1"
    local exit_code="$2"
    ui_leave_stage
    printf '\n' >&2
    log_error "Installer failed during '${CURRENT_STEP_LABEL}' (line ${line_no}, exit ${exit_code})."
    if [[ -r "$INSTALL_LOG_FILE" && -s "$INSTALL_LOG_FILE" ]]; then
        printf '\n%b── Last 15 log lines (%s) ──%b\n' "${COLOR_MUTED}" "$INSTALL_LOG_FILE" "${COLOR_RESET}" >&2
        tail -n 15 "$INSTALL_LOG_FILE" >&2
        printf '%b────────────────────────────────────────────%b\n' "${COLOR_MUTED}" "${COLOR_RESET}" >&2
    fi
    log_info "Resume from the last completed step with:"
    printf '  %bbash "%s/bin/install.sh" --resume%b\n' "${COLOR_BRIGHT}" "$HYPRVIBE_TARGET_DIR" "${COLOR_RESET}" >&2
}

trap 'on_error "$LINENO" "$?"' ERR

setup_run_logging() {
    if [[ "${HYPRVIBE_LOGGING_ACTIVE:-0}" == "1" ]]; then
        return 0
    fi

    if ! : >"$INSTALL_LOG_FILE"; then
        log_error "Failed to create log file at ${INSTALL_LOG_FILE}."
        exit 1
    fi

    export HYPRVIBE_LOGGING_ACTIVE=1
    export HYPRVIBE_INSTALL_LOG_FILE="$INSTALL_LOG_FILE"

    if command -v stdbuf >/dev/null 2>&1; then
        exec > >(stdbuf -o0 -e0 tee -a "$INSTALL_LOG_FILE") 2>&1
    else
        exec > >(tee -a "$INSTALL_LOG_FILE") 2>&1
    fi
}

require_interactive_tty() {
    if [[ "$HYPRVIBE_AUTO_YES" == "true" || "$HYPRVIBE_DRY_RUN" == "true" ]]; then
        return 0
    fi
    if [[ -r /dev/tty ]]; then
        return 0
    fi

    log_error "Interactive terminal input is required for this installer."
    log_warn "Run from a TTY/terminal, or pass --yes for non-interactive execution."
    return 1
}

cleanup_clone_temp() {
    if [[ -n "$CLONE_TMP_DIR" && -d "$CLONE_TMP_DIR" ]]; then
        rm -rf "$CLONE_TMP_DIR"
    fi
}

ensure_supported_distro() {
    local os_release_file="${OS_RELEASE_FILE:-/etc/os-release}"
    if [[ ! -f "$os_release_file" ]]; then
        log_error "${os_release_file} not found. HyprVibe requires Arch Linux or CachyOS."
        exit 1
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

    log_error "Unsupported distribution: ${os_pretty_name:-${os_id:-Linux}}."
    log_error "HyprVibe supports Arch Linux and CachyOS (base / no-desktop installs)."
    exit 1
}

run_preflight_checks() {
    local lock_file="${PACMAN_DB_LOCK:-/var/lib/pacman/db.lck}"
    if [[ -e "$lock_file" ]]; then
        log_error "Pacman database lock detected at ${lock_file}."
        log_info "Wait for any running pacman/yay transaction to finish, or remove a stale lock before retrying."
        exit 1
    fi

    if command -v df >/dev/null 2>&1; then
        local avail_kb=""
        avail_kb="$(df -Pk / 2>/dev/null | awk 'NR==2 {print $4}' || true)"
        if [[ "$avail_kb" =~ ^[0-9]+$ ]] && (( avail_kb < 5242880 )); then
            local avail_gb=$((avail_kb / 1048576))
            log_warn "Low free space on /: ~${avail_gb} GiB available (recommended >= 10 GiB)."
        fi
    fi
}

detect_invoked_repo_root() {
    local src="$SCRIPT_SOURCE"
    if [[ -z "$src" || "$src" == "bash" || "$src" == "-bash" || "$src" == "sh" || "$src" == "/dev/fd/"* || ! -e "$src" ]]; then
        return 1
    fi

    local src_dir
    src_dir="$(cd -- "$(dirname -- "$src")" 2>/dev/null && pwd -P)" || return 1

    if command -v git >/dev/null 2>&1; then
        local git_top=""
        if git_top="$(git -C "$src_dir" rev-parse --show-toplevel 2>/dev/null)"; then
            realpath -m "$git_top"
            return 0
        fi
    fi

    local candidate
    candidate="$(realpath -m "${src_dir}/..")"
    if [[ -d "${candidate}/dotfiles" && -d "${candidate}/themes" && -f "${candidate}/bin/install.sh" ]]; then
        printf '%s\n' "$candidate"
        return 0
    fi

    return 1
}

enforce_repo_location() {
    local invoked_root=""
    if invoked_root="$(detect_invoked_repo_root)"; then
        if is_allowed_hyprvibe_dir "$invoked_root" "$USER_HOME"; then
            HYPRVIBE_TARGET_DIR="$invoked_root"
            return 0
        fi
        local resolved_home
        resolved_home="$(realpath -m "$USER_HOME")"
        log_error "HyprVibe must be installed in ${resolved_home}/hyprvibe or ${resolved_home}/.local/share/hyprvibe (currently running from ${invoked_root})."
        log_info "Move your repository to one of the two allowed paths and re-run:"
        printf '  mv "%s" "%s/hyprvibe" && bash "%s/hyprvibe/bin/install.sh"\n' "$invoked_root" "$resolved_home" "$resolved_home" >&2
        printf '  # or:\n' >&2
        printf '  mkdir -p "%s/.local/share" && mv "%s" "%s/.local/share/hyprvibe" && bash "%s/.local/share/hyprvibe/bin/install.sh"\n' "$resolved_home" "$invoked_root" "$resolved_home" "$resolved_home" >&2
        return 1
    fi

    return 0
}

validate_target_dir() {
    local resolved_home
    resolved_home="$(realpath -m "$USER_HOME")"

    if [[ -z "$resolved_home" || "$resolved_home" == "/" ]]; then
        log_error "Could not determine a safe user home directory."
        exit 1
    fi

    if ! is_allowed_hyprvibe_dir "$HYPRVIBE_TARGET_DIR" "$resolved_home"; then
        log_error "Installer target must be ${resolved_home}/hyprvibe or ${resolved_home}/.local/share/hyprvibe"
        exit 1
    fi
}

refresh_hyprvibe_clone() {
    validate_target_dir

    if ! command -v git >/dev/null 2>&1; then
        log_error "git is required for bootstrap."
        exit 1
    fi

    if [[ -d "$HYPRVIBE_TARGET_DIR" ]]; then
        if git -C "$HYPRVIBE_TARGET_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
            if [[ "$HYPRVIBE_DRY_RUN" != "true" ]]; then
                log_info "Repository verified at ${HYPRVIBE_TARGET_DIR}; checking for updates..."
                if git -C "$HYPRVIBE_TARGET_DIR" pull --rebase >/dev/null 2>&1; then
                    log_success "Repository up to date."
                else
                    log_warn "Could not pull updates (offline or local changes). Continuing with local copy."
                fi
            fi
            MODULES_DIR="${HYPRVIBE_TARGET_DIR}/bin"
            if [[ -r "${HYPRVIBE_TARGET_DIR}/bin/lib/common.sh" ]]; then
                # shellcheck disable=SC1090
                source "${HYPRVIBE_TARGET_DIR}/bin/lib/common.sh"
                setup_colors
            fi
            return 0
        else
            log_warn "Target directory ${HYPRVIBE_TARGET_DIR} exists but is not a git repository."
            local backup_dir
            backup_dir="${HYPRVIBE_TARGET_DIR}.hyprvibe_bak_$(date +%s)"
            log_info "Backing up existing directory to ${backup_dir}"
            mv "$HYPRVIBE_TARGET_DIR" "$backup_dir"
        fi
    fi

    CLONE_TMP_DIR="$(mktemp -d)" || {
        log_error "Failed to create temporary directory for clone."
        exit 1
    }

    trap 'cleanup_clone_temp; exit 1' INT TERM

    local cloned_repo_dir="${CLONE_TMP_DIR}/hyprvibe"

    log_info "Cloning fresh HyprVibe copy from ${HYPRVIBE_REPO_URL}"
    if ! git clone --depth 1 "$HYPRVIBE_REPO_URL" "$cloned_repo_dir"; then
        cleanup_clone_temp
        log_error "Failed to clone ${HYPRVIBE_REPO_URL}"
        exit 1
    fi

    if [[ ! -f "${cloned_repo_dir}/bin/install.sh" ]]; then
        cleanup_clone_temp
        log_error "Cloned repository does not contain bin/install.sh"
        exit 1
    fi

    mkdir -p "$(dirname -- "$HYPRVIBE_TARGET_DIR")"
    mv "$cloned_repo_dir" "$HYPRVIBE_TARGET_DIR"
    cleanup_clone_temp
    trap - INT TERM

    MODULES_DIR="${HYPRVIBE_TARGET_DIR}/bin"
    if [[ -r "${HYPRVIBE_TARGET_DIR}/bin/lib/common.sh" ]]; then
        # shellcheck disable=SC1090
        source "${HYPRVIBE_TARGET_DIR}/bin/lib/common.sh"
        setup_colors
    fi

    log_success "Cloned repository to ${HYPRVIBE_TARGET_DIR}"
}

ensure_gum_bootstrap() {
    if command -v gum >/dev/null 2>&1; then
        return 0
    fi
    if ! ui_is_interactive_tty || ! command -v pacman >/dev/null 2>&1; then
        return 0
    fi
    # Best-effort silent bootstrap of gum for Omarchy-style interactive prompts
    sudo pacman -S --needed --noconfirm gum >/dev/null 2>&1 || true
}

start_sudo_keepalive() {
    log_phase "Sudo Session"
    log_info "Requesting sudo once for the full install run"
    if ! sudo -v; then
        log_error "Failed to validate sudo credentials."
        return 1
    fi

    (
        local sleep_pid=""
        trap '[[ -n "$sleep_pid" ]] && kill "$sleep_pid" 2>/dev/null || true; exit 0' INT TERM
        while true; do
            sleep 50 &
            sleep_pid=$!
            wait "$sleep_pid" 2>/dev/null || true
            sleep_pid=""

            if ! kill -0 "$$" 2>/dev/null; then
                exit 0
            fi

            if ! sudo -n true </dev/null >/dev/null 2>&1; then
                log_error "Sudo session expired during install. Stopping installer."
                kill -TERM "$$" >/dev/null 2>&1 || true
                exit 1
            fi
        done
    ) </dev/null >/dev/null 2>&1 &

    SUDO_KEEPALIVE_PID="$!"
}

stop_sudo_keepalive() {
    if [[ -n "$SUDO_KEEPALIVE_PID" ]] && kill -0 "$SUDO_KEEPALIVE_PID" 2>/dev/null; then
        kill "$SUDO_KEEPALIVE_PID" >/dev/null 2>&1 || true
        wait "$SUDO_KEEPALIVE_PID" 2>/dev/null || true
    fi
    sudo -k >/dev/null 2>&1 || true
}

step_is_done() {
    local key="$1"
    [[ "$HYPRVIBE_RESUME" == "true" && -r "$INSTALL_STATE_FILE" ]] || return 1
    grep -Fxq "$key" "$INSTALL_STATE_FILE"
}

mark_step_done() {
    local key="$1"
    mkdir -p "$STATE_DIR" 2>/dev/null || return 0
    if ! grep -Fxq "$key" "$INSTALL_STATE_FILE" 2>/dev/null; then
        printf '%s\n' "$key" >> "$INSTALL_STATE_FILE"
    fi
}

clear_install_state() {
    rm -f "$INSTALL_STATE_FILE" 2>/dev/null || true
}

run_module() {
    local module_script="$1"
    local quiet_mode="${2:-interactive}"
    local module_path="${MODULES_DIR}/${module_script}"

    if [[ ! -f "$module_path" ]]; then
        log_error "Required module not found: $module_path"
        return 1
    fi

    if [[ "$quiet_mode" == "logged" ]]; then
        run_logged "Running ${module_script}" bash "$module_path"
        return $?
    fi

    log_phase "Running module: ${module_script}"
    ui_is_interactive_tty && printf '\033[?25h' >/dev/tty 2>/dev/null || true
    local mod_rc=0
    bash "$module_path" || mod_rc=$?
    ui_is_interactive_tty && printf '\033[?25l' >/dev/tty 2>/dev/null || true
    if (( mod_rc != 0 )); then
        log_error "Module failed: ${module_script}"
        return "$mod_rc"
    fi
    log_success "Module completed: ${module_script}"
}

_plugin_meta_val() {
    local file="$1" key="$2"
    sed -nE "s/^[[:space:]]*${key}=\"([^\"]*)\".*$/\1/p" "$file" | head -n 1
}

manage_optional_plugins() {
    local plugins_dir="${HYPRVIBE_TARGET_DIR}/plugins"
    if [[ ! -d "$plugins_dir" ]]; then
        return 0
    fi

    if [[ "${HYPRVIBE_AUTO_YES:-false}" == "true" ]]; then
        log_info "Skipping optional plugins prompt under --yes."
        return 0
    fi

    local is_laptop=0
    [[ "$(detect_summary_field_chassis)" == Laptop* ]] && is_laptop=1

    shopt -s nullglob
    local -a plugin_scripts=("${plugins_dir}"/*/install.sh)
    shopt -u nullglob
    if (( ${#plugin_scripts[@]} == 0 )); then
        return 0
    fi

    local -a eligible_scripts=()
    local -a eligible_titles=()
    local -a eligible_descs=()
    local ps p_slug p_title p_desc p_req
    for ps in "${plugin_scripts[@]}"; do
        p_slug="$(basename "$(dirname "$ps")")"
        p_title="$(_plugin_meta_val "$ps" "PLUGIN_TITLE")"
        [[ -z "$p_title" ]] && p_title="$(_plugin_meta_val "$ps" "PLUGIN_NAME")"
        [[ -z "$p_title" ]] && p_title="$p_slug"
        p_desc="$(_plugin_meta_val "$ps" "PLUGIN_DESC")"
        [[ -z "$p_desc" ]] && p_desc="Hardware-dependent optional plugin (may not work on all hardware)"
        p_req="$(_plugin_meta_val "$ps" "PLUGIN_REQUIRES")"

        if [[ "$p_req" == "laptop" && $is_laptop -eq 0 ]]; then
            log_info "Skipping ${p_title} (no laptop battery detected on this machine)."
            continue
        fi

        eligible_scripts+=("$ps")
        eligible_titles+=("$p_title")
        eligible_descs+=("$p_desc")
    done

    if (( ${#eligible_scripts[@]} == 0 )); then
        log_info "No optional hardware plugins apply to this machine."
        return 0
    fi

    local pad
    pad="$(ui_content_pad)"
    log_phase "Optional Hardware Plugins"
    log_warn "These plugins are hardware-dependent and may not work on all machines."

    local i
    for (( i = 0; i < ${#eligible_scripts[@]}; i++ )); do
        printf '\n%s  %b%d)%b %b%s%b\n%s     %b%s%b\n\n' \
            "$pad" "${COLOR_CYAN}" $((i + 1)) "${COLOR_RESET}" \
            "${COLOR_BOLD}${COLOR_BRIGHT}" "${eligible_titles[$i]}" "${COLOR_RESET}" \
            "$pad" "${COLOR_MUTED}" "${eligible_descs[$i]}" "${COLOR_RESET}"

        if ui_gum_confirm "Install ${eligible_titles[$i]} plugin?" false; then
            bash "${eligible_scripts[$i]}" || log_warn "Plugin ${eligible_titles[$i]} reported a warning."
        else
            log_info "Skipped ${eligible_titles[$i]}."
        fi
    done
}

detect_summary_field_chassis() {
    local bat
    shopt -s nullglob
    local supplies=(/sys/class/power_supply/BAT* /sys/class/power_supply/CMB*)
    shopt -u nullglob
    for bat in "${supplies[@]}"; do
        [[ -d "$bat" ]] && { printf 'Laptop (battery detected)'; return 0; }
    done
    printf 'Desktop / AC-only'
}

detect_summary_field_bootloader() {
    if [[ -f /etc/default/limine || -f /boot/limine.conf || -f /boot/limine/limine.conf ]] || command -v limine-update >/dev/null 2>&1; then
        printf 'Limine'
    elif [[ -d /boot/loader/entries ]] || command -v bootctl >/dev/null 2>&1; then
        printf 'systemd-boot'
    elif [[ -f /etc/default/grub ]]; then
        printf 'GRUB'
    else
        printf 'Unknown'
    fi
}

print_preflight_summary() {
    local cpu_vendor="unknown"
    if command -v lscpu >/dev/null 2>&1; then
        cpu_vendor="$(lscpu 2>/dev/null | awk -F: '/Vendor ID/{gsub(/^[ \t]+/,"",$2); print $2; exit}' || echo "unknown")"
    fi

    local gpu_line="auto-detected"
    if command -v lspci >/dev/null 2>&1; then
        gpu_line="$(lspci 2>/dev/null | awk -F': ' '/VGA|3D|Display/{print $2}' | paste -sd ', ' - || echo "auto-detected")"
        [[ -z "$gpu_line" ]] && gpu_line="auto-detected"
    fi

    local chassis_str bootloader_str run_mode profile_label
    chassis_str="$(detect_summary_field_chassis)"
    bootloader_str="$(detect_summary_field_bootloader)"
    if [[ "${HYPRVIBE_PROFILE:-minimal}" == "full" ]]; then
        profile_label="Full (Author's Opinionated Setup)"
    else
        profile_label="Recommended (Unopinionated Core)"
    fi
    run_mode="Interactive"
    if [[ "$HYPRVIBE_DRY_RUN" == "true" ]]; then
        run_mode="Dry-run preview (no changes)"
    elif [[ "$HYPRVIBE_AUTO_YES" == "true" ]]; then
        run_mode="Non-interactive (--yes)"
    elif [[ "$HYPRVIBE_RESUME" == "true" ]]; then
        run_mode="Resume from checkpoint"
    fi

    print_tui_box "HYPRVIBE PRE-FLIGHT SUMMARY" \
        "Profile    : ${profile_label}" \
        "Distro     : ${DETECTED_DISTRO_NAME} [${DETECTED_DISTRO_ID}]" \
        "CPU Vendor : ${cpu_vendor}" \
        "GPU(s)     : ${gpu_line}" \
        "Chassis    : ${chassis_str}" \
        "Bootloader : ${bootloader_str}" \
        "Target     : ${HYPRVIBE_TARGET_DIR}" \
        "Log File   : ${INSTALL_LOG_FILE}" \
        "Mode       : ${run_mode}"
}

select_install_profile() {
    if [[ "$HYPRVIBE_PROFILE_SET" == "true" && ( "$HYPRVIBE_PROFILE" == "minimal" || "$HYPRVIBE_PROFILE" == "full" ) ]]; then
        export HYPRVIBE_PROFILE
        return 0
    fi

    # On --resume, restore previously chosen profile from install.state unless overridden
    if [[ "$HYPRVIBE_RESUME" == "true" && -r "$INSTALL_STATE_FILE" ]]; then
        local saved_profile=""
        saved_profile="$(sed -n 's/^profile=//p' "$INSTALL_STATE_FILE" | tail -n 1 || true)"
        if [[ "$saved_profile" == "minimal" || "$saved_profile" == "full" ]]; then
            HYPRVIBE_PROFILE="$saved_profile"
            HYPRVIBE_PROFILE_SET="true"
            export HYPRVIBE_PROFILE
            return 0
        fi
    fi

    if [[ "$HYPRVIBE_AUTO_YES" == "true" || "$HYPRVIBE_DRY_RUN" == "true" ]]; then
        HYPRVIBE_PROFILE="${HYPRVIBE_PROFILE:-minimal}"
        export HYPRVIBE_PROFILE
        return 0
    fi

    _build_profile_stage() {
        ui_draw_stage 20
        print_tui_box "CHOOSE INSTALLATION PROFILE" \
            "[1] Recommended — Unopinionated Core (Hyprland, Quickshell, themes & essentials)" \
            "[2] Full        — Author's Opinionated Setup (Core + Gaming, Dev & personal extras)"
        printf '\n'
    }
    ui_render_frame _build_profile_stage

    local choice=""
    if ! ui_gum_choose "Which HyprVibe setup do you want to install?" choice \
        "Recommended — Unopinionated Core (no gaming, dev toolchains, or personal apps)" \
        "Full — Author's Opinionated Setup (includes Steam/gaming, KeePassXC, dev & extras)"; then
        log_info "Installation cancelled before profile selection."
        return 1
    fi

    if [[ "$choice" == "2" ]]; then
        HYPRVIBE_PROFILE="full"
    else
        HYPRVIBE_PROFILE="minimal"
    fi
    HYPRVIBE_PROFILE_SET="true"
    export HYPRVIBE_PROFILE
}

confirm_installation_preflight() {
    if [[ "$HYPRVIBE_AUTO_YES" == "true" ]]; then
        log_info "Auto-confirm enabled (--yes). Starting installation..."
        return 0
    fi

    if ! ui_gum_confirm "Proceed with HyprVibe (${HYPRVIBE_PROFILE}) installation?" true; then
        log_info "Installation cancelled before changes were applied."
        return 1
    fi
    return 0
}

print_install_summary() {
    local elapsed="${1:-0}"
    local mins=$((elapsed / 60))
    local secs=$((elapsed % 60))
    local duration
    printf -v duration '%02dm %02ds' "$mins" "$secs"

    local lines=(
        "Profile   : ${HYPRVIBE_PROFILE}"
        "Distro    : ${DETECTED_DISTRO_NAME}"
        "Duration  : ${duration}"
        "Completed : ${#STEP_COMPLETED[@]} step(s)"
        "Warnings  : ${#STEP_WARNINGS[@]}"
        "Skipped   : ${#STEP_SKIPPED[@]}"
        "Log File  : ${INSTALL_LOG_FILE}"
        "Verify    : ${HYPRVIBE_TARGET_DIR}/bin/hyprvibe-doctor"
    )

    local item
    for item in ${STEP_WARNINGS[@]+"${STEP_WARNINGS[@]}"}; do
        lines+=("  [WARN] ${item}")
    done
    for item in ${STEP_SKIPPED[@]+"${STEP_SKIPPED[@]}"}; do
        lines+=("  [SKIP] ${item}")
    done

    print_tui_box "hyprvibe Installation Summary" "${lines[@]}"
}

prompt_reboot_if_requested() {
    if [[ "$HYPRVIBE_AUTO_YES" == "true" ]]; then
        log_info "Skipping automatic reboot under --yes. Reboot manually before logging into HyprVibe."
        return 0
    fi

    if ui_gum_confirm "Reboot now into SDDM / Hyprland?" false; then
        log_info "Rebooting system..."
        sudo systemctl reboot
    else
        log_info "Remember to reboot before starting your first HyprVibe session."
    fi
}

print_usage() {
    cat <<'EOF'
Usage: install.sh [OPTIONS]

HyprVibe OS Installer for Arch Linux & CachyOS (bare / no-desktop installs).

Options:
  -p, --profile minimal|full  Install profile: minimal (recommended unopinionated) or full (author opinionated)
  -y, --yes                   Non-interactive mode (skip confirmation and reboot prompts)
  -r, --resume                Resume from the last completed step checkpoint
  -n, --dry-run               Preview pre-flight UI and install plan without modifying the system
  -v, --verbose               Stream raw module output instead of compact spinners
  -h, --help                  Show this help message and exit
EOF
}

main() {
    local pos_args=()
    while (( $# > 0 )); do
        case "$1" in
            -p|--profile)
                if (( $# < 2 )); then
                    log_error "--profile requires an argument (minimal or full)"
                    exit 1
                fi
                HYPRVIBE_PROFILE="$2"
                HYPRVIBE_PROFILE_SET="true"
                shift
                ;;
            --profile=*)
                HYPRVIBE_PROFILE="${1#*=}"
                HYPRVIBE_PROFILE_SET="true"
                ;;
            -y|--yes)
                HYPRVIBE_AUTO_YES="true"
                ;;
            -r|--resume)
                HYPRVIBE_RESUME="true"
                ;;
            -n|--dry-run)
                HYPRVIBE_DRY_RUN="true"
                ;;
            -v|--verbose)
                HYPRVIBE_VERBOSE="1"
                ;;
            -h|--help)
                print_usage
                return 0
                ;;
            *)
                pos_args+=("$1")
                ;;
        esac
        shift
    done

    if [[ -n "$HYPRVIBE_PROFILE" && "$HYPRVIBE_PROFILE" != "minimal" && "$HYPRVIBE_PROFILE" != "full" ]]; then
        log_error "Invalid profile '${HYPRVIBE_PROFILE}'. Expected 'minimal' or 'full'."
        exit 1
    fi
    export HYPRVIBE_AUTO_YES HYPRVIBE_VERBOSE

    setup_colors
    ensure_terminal_environment

    if [[ "${EUID}" -eq 0 ]]; then
        log_error "Please run this script as a normal user with sudo privileges, not as root."
        exit 1
    fi

    enforce_repo_location || exit 1
    ensure_supported_distro
    run_preflight_checks

    if [[ "$HYPRVIBE_DRY_RUN" == "true" ]]; then
        HYPRVIBE_PROFILE="${HYPRVIBE_PROFILE:-minimal}"
        export HYPRVIBE_PROFILE
        ui_draw_stage 32
        print_preflight_summary
        print_tui_box "INSTALLATION PLAN (DRY RUN)" \
            "[1/7] GitHub Auth (Opt-In)         (github-auth.sh: SSH or HTTPS)" \
            "[2/7] System & AUR Packages        (install-packages.sh / ${DETECTED_DISTRO_ID} / ${HYPRVIBE_PROFILE})" \
            "[3/7] Themes, Icons & SDDM         (theme-assets-installer.sh)" \
            "[4/7] Display & Scaling Detection  (hardware-detect.sh)" \
            "[5/7] Stow Dotfiles & C++ Engine   (stow-dotfiles.sh / ${HYPRVIBE_PROFILE})" \
            "[6/7] Monochrome Theme & Setup     (hyprvibe-theme + misc / ${HYPRVIBE_PROFILE})" \
            "[7/7] Optional Hardware Plugins    (plugins/)"
        printf '\n'
        log_success "Dry run complete - zero system changes were made."
        ui_bottom_margin
        return 0
    fi

    setup_run_logging
    ui_enter_stage
    trap cleanup_install_session EXIT INT TERM

    refresh_hyprvibe_clone ${pos_args[@]+"${pos_args[@]}"}
    require_interactive_tty || exit 1
    select_install_profile || exit 0

    _build_preflight_stage() {
        ui_draw_stage 24
        print_preflight_summary
        printf '\n'
    }
    ui_render_frame _build_preflight_stage

    confirm_installation_preflight || exit 0

    start_sudo_keepalive || exit 1
    ensure_gum_bootstrap

    if [[ "$HYPRVIBE_RESUME" != "true" ]]; then
        clear_install_state
    fi
    mark_step_done "profile=${HYPRVIBE_PROFILE}"

    SECONDS=0
    local total_steps=7

    CURRENT_STEP_LABEL="GitHub Authentication (Opt-In)"
    render_install_stage 1 "$total_steps" "$CURRENT_STEP_LABEL"
    if step_is_done "step1_github_auth"; then
        log_info "Already completed (resume) — skipping."
        STEP_SKIPPED+=("github-auth.sh (resumed)")
        STEP_HISTORY+=("${COLOR_YELLOW}[•]${COLOR_RESET} ${COLOR_CYAN}[1/7]${COLOR_RESET} ${COLOR_MUTED}${CURRENT_STEP_LABEL} (resumed)${COLOR_RESET}")
    elif [[ "$HYPRVIBE_AUTO_YES" == "true" ]]; then
        log_info "Skipping optional GitHub auth under --yes."
        mark_step_done "step1_github_auth"
        STEP_SKIPPED+=("github-auth.sh (--yes)")
        STEP_HISTORY+=("${COLOR_YELLOW}[•]${COLOR_RESET} ${COLOR_CYAN}[1/7]${COLOR_RESET} ${COLOR_MUTED}${CURRENT_STEP_LABEL} (skipped)${COLOR_RESET}")
    elif ui_gum_confirm "Set up permanent GitHub authentication (SSH key or HTTPS login)?" false; then
        run_module "github-auth.sh" "interactive" || exit 1
        mark_step_done "step1_github_auth"
        STEP_COMPLETED+=("github-auth.sh")
        STEP_HISTORY+=("${COLOR_GREEN}[✓]${COLOR_RESET} ${COLOR_CYAN}[1/7]${COLOR_RESET} ${COLOR_FG}${CURRENT_STEP_LABEL}${COLOR_RESET}")
    else
        log_info "Skipped optional GitHub authentication."
        mark_step_done "step1_github_auth"
        STEP_SKIPPED+=("github-auth.sh (user skipped)")
        STEP_HISTORY+=("${COLOR_YELLOW}[•]${COLOR_RESET} ${COLOR_CYAN}[1/7]${COLOR_RESET} ${COLOR_MUTED}${CURRENT_STEP_LABEL} (skipped)${COLOR_RESET}")
    fi

    CURRENT_STEP_LABEL="System & AUR Package Installation"
    render_install_stage 2 "$total_steps" "$CURRENT_STEP_LABEL"
    if step_is_done "step2_packages"; then
        log_info "Already completed (resume) — skipping."
        STEP_SKIPPED+=("install-packages.sh (resumed)")
        STEP_HISTORY+=("${COLOR_YELLOW}[•]${COLOR_RESET} ${COLOR_CYAN}[2/7]${COLOR_RESET} ${COLOR_MUTED}${CURRENT_STEP_LABEL} (resumed)${COLOR_RESET}")
    else
        run_module "install-packages.sh" "interactive" || exit 1
        mark_step_done "step2_packages"
        STEP_COMPLETED+=("install-packages.sh")
        STEP_HISTORY+=("${COLOR_GREEN}[✓]${COLOR_RESET} ${COLOR_CYAN}[2/7]${COLOR_RESET} ${COLOR_FG}${CURRENT_STEP_LABEL}${COLOR_RESET}")
    fi

    CURRENT_STEP_LABEL="Themes, Icons & Hardened SDDM Setup"
    render_install_stage 3 "$total_steps" "$CURRENT_STEP_LABEL"
    if step_is_done "step3_theme_assets"; then
        log_info "Already completed (resume) — skipping."
        STEP_SKIPPED+=("theme-assets-installer.sh (resumed)")
        STEP_HISTORY+=("${COLOR_YELLOW}[•]${COLOR_RESET} ${COLOR_CYAN}[3/7]${COLOR_RESET} ${COLOR_MUTED}${CURRENT_STEP_LABEL} (resumed)${COLOR_RESET}")
    else
        run_module "theme-assets-installer.sh" "logged" || exit 1
        mark_step_done "step3_theme_assets"
        STEP_COMPLETED+=("theme-assets-installer.sh")
        STEP_HISTORY+=("${COLOR_GREEN}[✓]${COLOR_RESET} ${COLOR_CYAN}[3/7]${COLOR_RESET} ${COLOR_FG}${CURRENT_STEP_LABEL}${COLOR_RESET}")
    fi

    CURRENT_STEP_LABEL="Hardware Display & Scaling Detection"
    render_install_stage 4 "$total_steps" "$CURRENT_STEP_LABEL"
    if step_is_done "step4_hardware_detect"; then
        log_info "Already completed (resume) — skipping."
        STEP_SKIPPED+=("hardware-detect.sh (resumed)")
        STEP_HISTORY+=("${COLOR_YELLOW}[•]${COLOR_RESET} ${COLOR_CYAN}[4/7]${COLOR_RESET} ${COLOR_MUTED}${CURRENT_STEP_LABEL} (resumed)${COLOR_RESET}")
    elif [[ -f "${HYPRVIBE_TARGET_DIR}/bin/lib/hardware-detect.sh" ]]; then
        # shellcheck disable=SC1091
        source "${HYPRVIBE_TARGET_DIR}/bin/lib/hardware-detect.sh"
        ensure_monitors_config "${HYPRVIBE_TARGET_DIR}"
        log_success "Monitor and display scaling configuration verified."
        mark_step_done "step4_hardware_detect"
        STEP_COMPLETED+=("hardware-detect.sh")
        STEP_HISTORY+=("${COLOR_GREEN}[✓]${COLOR_RESET} ${COLOR_CYAN}[4/7]${COLOR_RESET} ${COLOR_FG}${CURRENT_STEP_LABEL}${COLOR_RESET}")
    else
        log_warn "hardware-detect.sh missing; skipped monitor auto-detection."
        STEP_SKIPPED+=("hardware-detect.sh")
        STEP_HISTORY+=("${COLOR_YELLOW}[•]${COLOR_RESET} ${COLOR_CYAN}[4/7]${COLOR_RESET} ${COLOR_MUTED}${CURRENT_STEP_LABEL} (skipped)${COLOR_RESET}")
    fi

    CURRENT_STEP_LABEL="Stow Dotfiles"
    render_install_stage 5 "$total_steps" "$CURRENT_STEP_LABEL"
    if step_is_done "step5_stow"; then
        log_info "Already completed (resume) — skipping."
        STEP_SKIPPED+=("stow-dotfiles.sh (resumed)")
        STEP_HISTORY+=("${COLOR_YELLOW}[•]${COLOR_RESET} ${COLOR_CYAN}[5/7]${COLOR_RESET} ${COLOR_MUTED}${CURRENT_STEP_LABEL} (resumed)${COLOR_RESET}")
    else
        run_module "stow-dotfiles.sh" "logged" || exit 1
        mark_step_done "step5_stow"
        STEP_COMPLETED+=("stow-dotfiles.sh")
        STEP_HISTORY+=("${COLOR_GREEN}[✓]${COLOR_RESET} ${COLOR_CYAN}[5/7]${COLOR_RESET} ${COLOR_FG}${CURRENT_STEP_LABEL}${COLOR_RESET}")
    fi

    CURRENT_STEP_LABEL="Default Theme & System Hardening"
    render_install_stage 6 "$total_steps" "$CURRENT_STEP_LABEL"
    if step_is_done "step6_theme_and_misc"; then
        log_info "Already completed (resume) — skipping."
        STEP_SKIPPED+=("miscellaneous.sh (resumed)")
        STEP_HISTORY+=("${COLOR_YELLOW}[•]${COLOR_RESET} ${COLOR_CYAN}[6/7]${COLOR_RESET} ${COLOR_MUTED}${CURRENT_STEP_LABEL} (resumed)${COLOR_RESET}")
    else
        if [[ -x "${HYPRVIBE_TARGET_DIR}/bin/hyprvibe-theme" ]]; then
            if run_logged "Applying default monochrome theme" "${HYPRVIBE_TARGET_DIR}/bin/hyprvibe-theme" set monochrome; then
                STEP_COMPLETED+=("hyprvibe-theme set monochrome")
            else
                log_warn "Failed to set default monochrome theme."
                STEP_WARNINGS+=("hyprvibe-theme set monochrome")
            fi
        else
            STEP_SKIPPED+=("hyprvibe-theme set monochrome")
        fi

        run_module "miscellaneous.sh" "logged" || exit 1
        mark_step_done "step6_theme_and_misc"
        STEP_COMPLETED+=("miscellaneous.sh")
        STEP_HISTORY+=("${COLOR_GREEN}[✓]${COLOR_RESET} ${COLOR_CYAN}[6/7]${COLOR_RESET} ${COLOR_FG}${CURRENT_STEP_LABEL}${COLOR_RESET}")
    fi

    CURRENT_STEP_LABEL="Optional Hardware Plugins"
    render_install_stage 7 "$total_steps" "$CURRENT_STEP_LABEL"
    manage_optional_plugins
    STEP_COMPLETED+=("optional-plugins")
    STEP_HISTORY+=("${COLOR_GREEN}[✓]${COLOR_RESET} ${COLOR_CYAN}[7/7]${COLOR_RESET} ${COLOR_FG}${CURRENT_STEP_LABEL}${COLOR_RESET}")

    clear_install_state

    # Post-install health check (informational, non-blocking)
    if [[ -x "${HYPRVIBE_TARGET_DIR}/bin/hyprvibe-doctor" ]]; then
        if ! "${HYPRVIBE_TARGET_DIR}/bin/hyprvibe-doctor" >/dev/null 2>&1; then
            STEP_WARNINGS+=("hyprvibe-doctor reported warnings (run ${HYPRVIBE_TARGET_DIR}/bin/hyprvibe-doctor)")
        fi
    fi

    _build_final_stage() {
        ui_draw_stage 24
        ui_progress_bar "$total_steps" "$total_steps"
        print_install_summary "$SECONDS"
        printf '\n'
    }
    ui_render_frame _build_final_stage
    prompt_reboot_if_requested
    ui_bottom_margin
    ui_leave_stage
}

if [[ -z "${BASH_SOURCE[0]:-}" || "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi

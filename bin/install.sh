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
POST_INSTALL_FILE="${STATE_DIR}/post-install.txt"

HYPRVIBE_AUTO_YES="false"
HYPRVIBE_RESUME="false"
HYPRVIBE_DRY_RUN="false"
HYPRVIBE_VERBOSE="${HYPRVIBE_VERBOSE:-0}"
DETECTED_DISTRO_ID=""
DETECTED_DISTRO_NAME=""

SUDO_KEEPALIVE_PID=""
CLONE_TMP_DIR=""
CURRENT_STEP_LABEL="initialization"

STEP_COMPLETED=()
STEP_WARNINGS=()
STEP_SKIPPED=()
STEP_HISTORY=()
POST_INSTALL_SKIPPED_PLUGINS=()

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
    if detect_distro_id; then
        return 0
    fi
    local os_release_file="${OS_RELEASE_FILE:-/etc/os-release}"
    if [[ ! -f "$os_release_file" ]]; then
        log_error "${os_release_file} not found. HyprVibe requires Arch Linux or CachyOS."
    else
        log_error "Unsupported distribution: ${DETECTED_DISTRO_NAME:-Linux}."
        log_error "HyprVibe supports Arch Linux and CachyOS (base / no-desktop installs)."
    fi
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

    trap 'cleanup_clone_temp; cleanup_install_session; exit 1' INT TERM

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
    trap cleanup_install_session EXIT INT TERM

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
                printf '[ERROR] Sudo session expired during install. Stopping installer.\n' >> "$INSTALL_LOG_FILE" 2>/dev/null || true
                [[ -w /dev/tty ]] && printf '\n[ERROR] Sudo session expired during install. Stopping installer.\n' >/dev/tty 2>/dev/null || true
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
        [[ -z "$p_desc" ]] && p_desc="Optional plugin (may not apply to all machines)"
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
        log_info "No optional plugins apply to this machine."
        STEP_SKIPPED+=("optional-plugins (none eligible)")
        return 0
    fi

    if [[ "${HYPRVIBE_AUTO_YES:-false}" == "true" ]]; then
        log_info "Skipping optional plugins prompt under --yes."
        STEP_SKIPPED+=("optional-plugins (--yes)")
        POST_INSTALL_SKIPPED_PLUGINS+=("${eligible_scripts[@]}")
        return 0
    fi

    local pad
    pad="$(ui_content_pad)"
    log_phase "Optional Plugins"
    log_warn "These plugins are opt-in and skipped unless confirmed."

    local i ran_any=0
    for (( i = 0; i < ${#eligible_scripts[@]}; i++ )); do
        printf '\n%s  %b%d)%b %b%s%b\n%s     %b%s%b\n\n' \
            "$pad" "${COLOR_CYAN}" $((i + 1)) "${COLOR_RESET}" \
            "${COLOR_BOLD}${COLOR_BRIGHT}" "${eligible_titles[$i]}" "${COLOR_RESET}" \
            "$pad" "${COLOR_MUTED}" "${eligible_descs[$i]}" "${COLOR_RESET}"

        if ui_gum_confirm "Install ${eligible_titles[$i]} plugin?" false; then
            ran_any=1
            ui_is_interactive_tty && printf '\033[?25h' >/dev/tty 2>/dev/null || true
            local p_rc=0
            bash "${eligible_scripts[$i]}" || p_rc=$?
            ui_is_interactive_tty && printf '\033[?25l' >/dev/tty 2>/dev/null || true
            if (( p_rc != 0 )); then
                log_warn "Plugin ${eligible_titles[$i]} failed (exit ${p_rc})."
                STEP_WARNINGS+=("plugin:${eligible_titles[$i]} (exit ${p_rc})")
            elif [[ "$(basename "$(dirname "${eligible_scripts[$i]}")")" == "extra-fonts" ]] \
                && [[ -f "${USER_HOME}/.local/share/fonts/hyprvibe-extra/DepartureMono-Regular.otf" ]] \
                && { [[ ! -f "/usr/local/share/fonts/hyprvibe-sddm/DepartureMono-Regular.otf" ]] || ! cmp -s "${USER_HOME}/.local/share/fonts/hyprvibe-extra/DepartureMono-Regular.otf" "/usr/local/share/fonts/hyprvibe-sddm/DepartureMono-Regular.otf"; } \
                && [[ -x "${HYPRVIBE_TARGET_DIR}/bin/theme-assets-installer.sh" ]]; then
                log_info "Syncing SDDM clock font (Departure Mono) from installed extra-fonts..."
                "${HYPRVIBE_TARGET_DIR}/bin/theme-assets-installer.sh" --sync || log_warn "SDDM clock font sync failed; run ./bin/theme-assets-installer.sh --sync manually."
            fi
        else
            log_info "Skipped ${eligible_titles[$i]}."
            STEP_SKIPPED+=("plugin:${eligible_titles[$i]}")
            POST_INSTALL_SKIPPED_PLUGINS+=("${eligible_scripts[$i]}")
        fi
    done
    if (( ran_any == 1 )); then
        STEP_COMPLETED+=("optional-plugins")
    fi
}

detect_summary_field_chassis() {
    if is_laptop_chassis; then
        printf 'Laptop (battery detected)'
    else
        printf 'Desktop / AC-only'
    fi
}

detect_summary_field_bootloader() {
    case "$(detect_bootloader_kind)" in
        limine)       printf 'Limine' ;;
        systemd-boot) printf 'systemd-boot' ;;
        grub)         printf 'GRUB' ;;
        *)            printf 'Unknown' ;;
    esac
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

    local chassis_str bootloader_str run_mode
    chassis_str="$(detect_summary_field_chassis)"
    bootloader_str="$(detect_summary_field_bootloader)"
    run_mode="Interactive"
    if [[ "$HYPRVIBE_DRY_RUN" == "true" ]]; then
        run_mode="Dry-run preview (no changes)"
    elif [[ "$HYPRVIBE_AUTO_YES" == "true" ]]; then
        run_mode="Non-interactive (--yes)"
    elif [[ "$HYPRVIBE_RESUME" == "true" ]]; then
        run_mode="Resume from checkpoint"
    fi

    print_tui_box "HYPRVIBE PRE-FLIGHT SUMMARY" \
        "Distro     : ${DETECTED_DISTRO_NAME} [${DETECTED_DISTRO_ID}]" \
        "CPU Vendor : ${cpu_vendor}" \
        "GPU(s)     : ${gpu_line}" \
        "Chassis    : ${chassis_str}" \
        "Bootloader : ${bootloader_str}" \
        "Target     : ${HYPRVIBE_TARGET_DIR}" \
        "Log File   : ${INSTALL_LOG_FILE}" \
        "Mode       : ${run_mode}"
}

confirm_installation_preflight() {
    if [[ "$HYPRVIBE_AUTO_YES" == "true" ]]; then
        log_info "Auto-confirm enabled (--yes). Starting installation..."
        return 0
    fi

    if ! ui_gum_confirm "Proceed with HyprVibe installation?" true; then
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

build_post_install_checklist() {
    local -a items=()
    local n=1
    local lw_root="${USER_HOME}/.config/librewolf/librewolf"
    local xdg_lw_root="${XDG_CONFIG_HOME:-${USER_HOME}/.config}/librewolf/librewolf"
    local lw_css_ready=0 lw_dir lw_pref lw_found_dir=0
    shopt -s nullglob
    for lw_dir in "$xdg_lw_root" "$lw_root" "${USER_HOME}/.librewolf"; do
        [[ -d "$lw_dir" ]] && lw_found_dir=1
        for lw_pref in "${lw_dir}"/*/prefs.js; do
            if grep -qE '^user_pref\("toolkit\.legacyUserProfileCustomizations\.stylesheets",[[:space:]]*true\);' "$lw_pref" 2>/dev/null; then
                lw_css_ready=1
                break 2
            fi
        done
    done
    shopt -u nullglob

    if (( lw_css_ready == 0 )); then
        items+=("${n}. LibreWolf CSS: open once -> about:config -> set")
        items+=("   toolkit.legacyUserProfileCustomizations.stylesheets=true")
        items+=("   then: hyprvibe-theme set monochrome && restart LibreWolf")
        n=$((n + 1))
    fi

    if command -v librewolf >/dev/null 2>&1 || (( lw_found_dir == 1 )); then
        items+=("${n}. LibreWolf media/canvas: if broken, relax")
        items+=("   privacy.resistFingerprinting in about:config")
        n=$((n + 1))
    fi

    if [[ -e "${USER_HOME}/.config/aria2/aria2.conf" || -L "${USER_HOME}/.config/aria2/aria2.conf" ]]; then
        items+=("${n}. Aria2 ext: install in LibreWolf")
        items+=("   URL: http://localhost:6800/jsonrpc")
        items+=("   Key: cat ~/.local/state/hyprvibe/aria2.token")
        n=$((n + 1))
    fi

    if command -v ufw >/dev/null 2>&1; then
        items+=("${n}. Firewall: sudo systemctl enable --now ufw")
        items+=("   then: sudo ufw enable")
        n=$((n + 1))
    fi

    if command -v nvim >/dev/null 2>&1; then
        items+=("${n}. Neovim: launch once (auto-installs plugins/LSPs)")
        n=$((n + 1))
    fi

    if command -v flatpak >/dev/null 2>&1; then
        local fp_apps fp_remotes fp_id
        local -a missing_fp=()
        fp_apps="$(flatpak list --app --columns=application 2>/dev/null || true)"
        for fp_id in com.spotify.Client com.github.marktext.marktext; do
            grep -Fxq "$fp_id" <<< "$fp_apps" || missing_fp+=("$fp_id")
        done
        if (( ${#missing_fp[@]} > 0 )); then
            fp_remotes="$(flatpak remotes --columns=name 2>/dev/null || true)"
            items+=("${n}. Flatpak apps (optional):")
            if ! grep -Fxq "flathub" <<< "$fp_remotes"; then
                items+=("   FP_URL=https://dl.flathub.org/repo/flathub.flatpakrepo")
                items+=('   flatpak remote-add --if-not-exists flathub "$FP_URL"')
            fi
            for fp_id in "${missing_fp[@]}"; do
                items+=("   flatpak install flathub ${fp_id}")
            done
            n=$((n + 1))
        fi
    fi

    local skip_item ps
    for skip_item in ${STEP_SKIPPED[@]+"${STEP_SKIPPED[@]}"}; do
        if [[ "$skip_item" == github-auth* && "$skip_item" != *"(resumed)"* ]]; then
            items+=("${n}. GitHub: ${HYPRVIBE_TARGET_DIR}/bin/github-auth.sh")
            n=$((n + 1))
            break
        fi
    done

    for ps in ${POST_INSTALL_SKIPPED_PLUGINS[@]+"${POST_INSTALL_SKIPPED_PLUGINS[@]}"}; do
        items+=("${n}. Optional: ${ps/#"$USER_HOME"/\~}")
        n=$((n + 1))
    done

    if (( ${#items[@]} == 0 )); then
        items+=("All detected post-install steps are already done.")
    fi

    mkdir -p "$STATE_DIR"
    printf '%s\n' "${items[@]}" > "$POST_INSTALL_FILE"
    items+=("")
    items+=("Saved: ${POST_INSTALL_FILE}")
    print_tui_box "After Reboot Checklist" "${items[@]}"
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
            --)
                shift
                pos_args+=("$@")
                break
                ;;
            -*)
                log_error "Unknown option: $1"
                print_usage >&2
                exit 1
                ;;
            *)
                pos_args+=("$1")
                ;;
        esac
        shift
    done

    export HYPRVIBE_AUTO_YES HYPRVIBE_VERBOSE USER_HOME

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
        ui_draw_stage 32
        print_preflight_summary
        print_tui_box "INSTALLATION PLAN (DRY RUN)" \
            "[1/7] GitHub Auth (Opt-In)         (github-auth.sh: SSH or HTTPS)" \
            "[2/7] System & AUR Packages        (install-packages.sh / ${DETECTED_DISTRO_ID})" \
            "[3/7] Themes, Icons & SDDM         (theme-assets-installer.sh)" \
            "[4/7] Display & Scaling Detection  (hardware-detect.sh)" \
            "[5/7] Stow Dotfiles & C++ Engine   (stow-dotfiles.sh)" \
            "[6/7] Monochrome Theme & Setup     (hyprvibe-theme + misc)" \
            "[7/7] Optional Plugins             (plugins/)"
        printf '\n'
        log_success "Dry run complete - zero system changes were made."
        ui_bottom_margin
        printf '%b' "${COLOR_RESET_RAW}"
        return 0
    fi

    setup_run_logging
    ui_enter_stage
    trap cleanup_install_session EXIT INT TERM

    refresh_hyprvibe_clone ${pos_args[@]+"${pos_args[@]}"}
    require_interactive_tty || exit 1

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
        run_module "theme-assets-installer.sh" "interactive" || exit 1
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
        # Step 3 (theme-assets-installer.sh) already rendered /usr/share/sddm/hyprland.lua
        HYPRVIBE_SKIP_SDDM_SYNC=1 ensure_monitors_config "${HYPRVIBE_TARGET_DIR}"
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

        run_module "miscellaneous.sh" "interactive" || exit 1
        mark_step_done "step6_theme_and_misc"
        STEP_COMPLETED+=("miscellaneous.sh")
        STEP_HISTORY+=("${COLOR_GREEN}[✓]${COLOR_RESET} ${COLOR_CYAN}[6/7]${COLOR_RESET} ${COLOR_FG}${CURRENT_STEP_LABEL}${COLOR_RESET}")
    fi

    CURRENT_STEP_LABEL="Optional Plugins"
    render_install_stage 7 "$total_steps" "$CURRENT_STEP_LABEL"
    manage_optional_plugins
    STEP_HISTORY+=("${COLOR_GREEN}[✓]${COLOR_RESET} ${COLOR_CYAN}[7/7]${COLOR_RESET} ${COLOR_FG}${CURRENT_STEP_LABEL}${COLOR_RESET}")

    clear_install_state

    # Post-install health check (informational, non-blocking)
    if [[ -x "${HYPRVIBE_TARGET_DIR}/bin/hyprvibe-doctor" ]]; then
        local doc_out="" doc_rc=0
        doc_out="$("${HYPRVIBE_TARGET_DIR}/bin/hyprvibe-doctor" 2>&1)" || doc_rc=$?
        if (( doc_rc != 0 )); then
            STEP_WARNINGS+=("hyprvibe-doctor reported failures (run ${HYPRVIBE_TARGET_DIR}/bin/hyprvibe-doctor)")
        elif [[ "$doc_out" =~ WARN=([1-9][0-9]*) ]]; then
            STEP_WARNINGS+=("hyprvibe-doctor reported ${BASH_REMATCH[1]} warning(s) (run ${HYPRVIBE_TARGET_DIR}/bin/hyprvibe-doctor)")
        fi
    fi

    _build_final_stage() {
        ui_draw_stage 24
        ui_progress_bar "$total_steps" "$total_steps"
        print_install_summary "$SECONDS"
        build_post_install_checklist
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

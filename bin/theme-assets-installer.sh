#!/usr/bin/env bash

set -eEuo pipefail

MIN_ATTEMPTS=3
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
COMMON_LIB="${SCRIPT_DIR}/lib/common.sh"

if [[ ! -r "$COMMON_LIB" ]]; then
    echo "Error: Missing common helper library: $COMMON_LIB" >&2
    exit 1
fi

# shellcheck disable=SC1090
source "$COMMON_LIB"

USER_HOME="${USER_HOME:-$(resolve_user_home)}"
SDDM_SYS_THEME_DIR="${SDDM_SYS_THEME_DIR:-/usr/share/sddm/themes/hyprvibe}"
SDDM_SYS_FONTS_DIR="${SDDM_SYS_FONTS_DIR:-/usr/local/share/fonts/hyprvibe-sddm}"
SDDM_SYS_HYPRLAND_LUA="${SDDM_SYS_HYPRLAND_LUA:-/usr/share/sddm/hyprland.lua}"
ETC_SDDM_CONF_DIR="${ETC_SDDM_CONF_DIR:-/etc/sddm.conf.d}"
SYNC_ONLY=0

seed_sddm_theme_conf() {
    local target_conf="$1"
    python3 -S -B "${SCRIPT_DIR}/lib/theme_compile.py" sddm-seed "$target_conf"
}

run_root() {
    if (( EUID == 0 )); then
        "$@"
    else
        sudo "$@"
    fi
}

resolve_target_user() {
    if [[ -n "${PKEXEC_UID:-}" ]]; then
        id -un "$PKEXEC_UID" 2>/dev/null || echo "${USER:-$(id -un)}"
    elif [[ -n "${SUDO_USER:-}" ]]; then
        echo "$SUDO_USER"
    else
        echo "${USER:-$(id -un)}"
    fi
}

sync_sddm_theme_code() {
    local source_theme_dir="$1"
    local dest_theme_dir="$2"

    run_root mkdir -p "$dest_theme_dir"

    if command -v rsync >/dev/null 2>&1; then
        # --no-links prevents copying symlinks into root-owned greeter code;
        # --chown/--chmod avoids any brief user-owned window during sync.
        run_root rsync -r -t --delete --no-links \
            --chown=root:root --chmod=D755,F644 \
            --exclude='/assets' \
            --exclude='/assets/**' \
            --exclude='/theme.conf' \
            "${source_theme_dir}/" "${dest_theme_dir}/"
    else
        # Fallback when rsync is unavailable: remove stale code files, preserve assets/ & theme.conf
        local existing rel
        while IFS= read -r -d '' existing; do
            rel="${existing#"${dest_theme_dir}/"}"
            case "$rel" in
                assets|assets/*|theme.conf) continue ;;
            esac
            if [[ ! -e "${source_theme_dir}/${rel}" || -L "${source_theme_dir}/${rel}" ]]; then
                run_root rm -rf "$existing"
            fi
        done < <(run_root find "$dest_theme_dir" -mindepth 1 -print0 2>/dev/null)

        local src_item rel_item dst_item
        while IFS= read -r -d '' src_item; do
            rel_item="${src_item#"${source_theme_dir}/"}"
            case "$rel_item" in
                assets|assets/*|theme.conf) continue ;;
            esac
            dst_item="${dest_theme_dir}/${rel_item}"
            if [[ -d "$src_item" ]]; then
                run_root install -d -o root -g root -m 755 "$dst_item"
            elif [[ -f "$src_item" ]]; then
                run_root install -o root -g root -m 644 "$src_item" "$dst_item"
            fi
        done < <(find "$source_theme_dir" -mindepth 1 ! -type l -print0 2>/dev/null)
    fi
}

install_sddm_dropin() {
    local src="$1"
    local dst="$2"
    [[ -f "$src" ]] || return 0
    if [[ -f "$dst" ]] && cmp -s "$src" "$dst"; then
        run_root chmod 644 "$dst"
        return 0
    fi
    run_root install -m 644 "$src" "$dst"
}

apply_sddm_permissions() {
    local dest_theme_dir="$1"
    local target_user target_group
    target_user="$(resolve_target_user)"
    target_group="$(id -gn "$target_user" 2>/dev/null || echo "$target_user")"

    # Keep SDDM greeter QML code root-owned (644 files / 755 dirs) so compromised user processes
    # cannot inject password-capturing UI into the root-run greeter; only theme.conf and assets/ stay user-writable
    # for dynamic hyprvibe-theme color and wallpaper sync.
    run_root chown root:root "$dest_theme_dir"
    run_root chmod 755 "$dest_theme_dir"
    run_root find "$dest_theme_dir" -mindepth 1 \
        \( -path "${dest_theme_dir}/assets" -o -path "${dest_theme_dir}/assets/*" -o -path "${dest_theme_dir}/theme.conf" \) -prune \
        -o -exec chown -h root:root {} +
    run_root find "$dest_theme_dir" -mindepth 1 -type d \
        \( -path "${dest_theme_dir}/assets" -o -path "${dest_theme_dir}/assets/*" \) -prune \
        -o -type d -exec chmod 755 {} +
    run_root find "$dest_theme_dir" -mindepth 1 -type f \
        \( -path "${dest_theme_dir}/assets/*" -o -path "${dest_theme_dir}/theme.conf" \) -prune \
        -o -type f -exec chmod 644 {} +

    run_root mkdir -p "${dest_theme_dir}/assets"
    run_root chown -hR "${target_user}:${target_group}" "${dest_theme_dir}/assets"
    run_root chmod 755 "${dest_theme_dir}/assets"
    run_root find "${dest_theme_dir}/assets" -type f -exec chmod 644 {} +

    if [[ -f "${dest_theme_dir}/theme.conf" && ! -L "${dest_theme_dir}/theme.conf" ]]; then
        run_root chown -h "${target_user}:${target_group}" "${dest_theme_dir}/theme.conf"
        run_root chmod 644 "${dest_theme_dir}/theme.conf"
    fi
}

sync_sddm_clock_font() {
    local target_user target_home src dst
    target_user="$(resolve_target_user)"
    target_home="$(getent passwd "$target_user" 2>/dev/null | cut -d: -f6 || true)"
    [[ -n "$target_home" ]] || target_home="$USER_HOME"
    src="${target_home}/.local/share/fonts/hyprvibe-extra/DepartureMono-Regular.otf"
    dst="${SDDM_SYS_FONTS_DIR}/DepartureMono-Regular.otf"

    if [[ ! -f "$src" || -L "$src" ]]; then
        return 0
    fi
    if [[ -f "$dst" ]] && cmp -s "$src" "$dst"; then
        return 0
    fi

    log_info "Syncing SDDM clock font (Departure Mono) to ${dst}..."
    run_root install -d -o root -g root -m 755 "$SDDM_SYS_FONTS_DIR"
    run_root install -o root -g root -m 644 "$src" "$dst"
    if command -v fc-cache >/dev/null 2>&1; then
        run_root fc-cache -f "$SDDM_SYS_FONTS_DIR" >/dev/null 2>&1 || true
    fi
}

install_hyprvibe_sddm_once() {
    local source_theme_dir="${ROOT_DIR}/dotfiles/sddm/themes/hyprvibe"
    local sddm_dir="${ROOT_DIR}/dotfiles/sddm"

    if [[ ! -d "$source_theme_dir" ]]; then
        log_error "hyprvibe SDDM theme source missing at ${source_theme_dir}"
        return 1
    fi

    # Ensure repo gitignored assets cache has seed wallpaper
    mkdir -p "${source_theme_dir}/assets" 2>/dev/null || true
    if ! compgen -G "${source_theme_dir}/assets/default-bg.*" >/dev/null 2>&1; then
        shopt -s nullglob
        local repo_seed_bgs=(
            "${ROOT_DIR}/themes/monochrome/backgrounds"/*.{jpg,jpeg,png,webp}
            "${ROOT_DIR}/themes/catppuccin/backgrounds"/*.{jpg,jpeg,png,webp}
        )
        shopt -u nullglob
        if (( ${#repo_seed_bgs[@]} > 0 )); then
            local seed_ext="${repo_seed_bgs[0]##*.}"
            seed_ext="${seed_ext,,}"
            [[ "$seed_ext" == "jpeg" || "$seed_ext" == "jpg" || "$seed_ext" == "png" || "$seed_ext" == "webp" ]] || seed_ext="jpg"
            cp -f "${repo_seed_bgs[0]}" "${source_theme_dir}/assets/default-bg.${seed_ext}" 2>/dev/null || true
        fi
    fi

    # Ensure repo theme.conf exists with seed defaults if missing
    if [[ ! -f "${source_theme_dir}/theme.conf" ]]; then
        seed_sddm_theme_conf "${source_theme_dir}/theme.conf"
    fi

    log_info "Syncing hyprvibe SDDM theme code to ${SDDM_SYS_THEME_DIR}..."
    sync_sddm_theme_code "$source_theme_dir" "$SDDM_SYS_THEME_DIR"

    # Preserve live dynamic theme.conf and assets/ if already present; seed only when missing
    run_root mkdir -p "${SDDM_SYS_THEME_DIR}/assets"
    if ! compgen -G "${SDDM_SYS_THEME_DIR}/assets/default-bg.*" >/dev/null 2>&1; then
        local seed_bg=""
        shopt -s nullglob
        local repo_cached_bgs=("${source_theme_dir}/assets"/default-bg.*)
        local seed_bgs=(
            "${ROOT_DIR}/themes/monochrome/backgrounds"/*.{jpg,jpeg,png,webp}
            "${ROOT_DIR}/themes/catppuccin/backgrounds"/*.{jpg,jpeg,png,webp}
        )
        shopt -u nullglob
        if (( ${#repo_cached_bgs[@]} > 0 )); then
            seed_bg="${repo_cached_bgs[0]}"
            run_root cp -f "$seed_bg" "${SDDM_SYS_THEME_DIR}/assets/$(basename "$seed_bg")"
        elif (( ${#seed_bgs[@]} > 0 )); then
            seed_bg="${seed_bgs[0]}"
            local seed_ext="${seed_bg##*.}"
            seed_ext="${seed_ext,,}"
            [[ "$seed_ext" == "jpeg" || "$seed_ext" == "jpg" || "$seed_ext" == "png" || "$seed_ext" == "webp" ]] || seed_ext="jpg"
            run_root cp -f "$seed_bg" "${SDDM_SYS_THEME_DIR}/assets/default-bg.${seed_ext}"
        fi
    fi

    if [[ ! -f "${SDDM_SYS_THEME_DIR}/theme.conf" ]]; then
        run_root cp -f "${source_theme_dir}/theme.conf" "${SDDM_SYS_THEME_DIR}/theme.conf"
    fi

    apply_sddm_permissions "$SDDM_SYS_THEME_DIR"
    sync_sddm_clock_font

    # Generate adaptive hardware scaling for SDDM Wayland greeter compositor directly from template
    if [[ -f "${ROOT_DIR}/bin/lib/hardware-detect.sh" ]]; then
        local tmp_sddm_lua
        tmp_sddm_lua="$(mktemp "${TMPDIR:-/tmp}/hyprvibe-sddm-hypr.XXXXXX")"
        # shellcheck disable=SC1091
        source "${ROOT_DIR}/bin/lib/hardware-detect.sh"
        sync_sddm_compositor_config "${ROOT_DIR}" "$tmp_sddm_lua"
        if [[ -s "$tmp_sddm_lua" ]] && ! { [[ -f "$SDDM_SYS_HYPRLAND_LUA" ]] && cmp -s "$tmp_sddm_lua" "$SDDM_SYS_HYPRLAND_LUA"; }; then
            log_info "Installing SDDM Wayland compositor config to ${SDDM_SYS_HYPRLAND_LUA}..."
            run_root mkdir -p "$(dirname -- "$SDDM_SYS_HYPRLAND_LUA")"
            run_root install -m 644 "$tmp_sddm_lua" "$SDDM_SYS_HYPRLAND_LUA"
        fi
        rm -f "$tmp_sddm_lua"
    fi

    # Install SDDM configuration drops (only when missing or changed)
    log_info "Configuring SDDM for Wayland and hyprvibe theme..."
    run_root mkdir -p "$ETC_SDDM_CONF_DIR"
    install_sddm_dropin "${sddm_dir}/10-wayland.conf" "${ETC_SDDM_CONF_DIR}/10-wayland.conf"
    install_sddm_dropin "${sddm_dir}/10-theme.conf" "${ETC_SDDM_CONF_DIR}/10-theme.conf"

    log_success "hyprvibe SDDM theme synced and activated."
    return 0
}

verify_hyprvibe_sddm() {
    [[ -d "$SDDM_SYS_THEME_DIR" && -f "${ETC_SDDM_CONF_DIR}/10-theme.conf" ]] && compgen -G "${SDDM_SYS_THEME_DIR}/assets/default-bg.*" >/dev/null 2>&1
}

usage() {
    cat <<'EOF'
Usage: theme-assets-installer.sh [OPTIONS]

Install or sync the HyprVibe SDDM theme while preserving root-owned QML
security and live theme.conf/assets/.

Options:
  --sync      Sync QML, metadata, and SDDM drop-in configs into an already
              installed system (uses a single pkexec Polkit password popup
              when non-interactive, or sudo in a terminal)
  -h, --help  Show this help message
EOF
}

main() {
    while (( $# > 0 )); do
        case "$1" in
            --sync)
                SYNC_ONLY=1
                shift
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            *)
                echo "Unknown option: $1" >&2
                usage >&2
                exit 2
                ;;
        esac
    done

    setup_colors

    if (( SYNC_ONLY == 1 )); then
        if (( EUID != 0 )); then
            local self_path
            self_path="$(readlink -f "${BASH_SOURCE[0]}")"
            if [[ ! -t 0 && ( -n "${WAYLAND_DISPLAY:-}" || -n "${DISPLAY:-}" ) ]] && command -v pkexec >/dev/null 2>&1; then
                exec pkexec "$self_path" --sync
            fi
            if command -v sudo >/dev/null 2>&1; then
                exec sudo "$self_path" --sync
            fi
        fi
        install_hyprvibe_sddm_once && verify_hyprvibe_sddm || exit 1
        return 0
    fi

    run_with_retries "Install hyprvibe SDDM theme" install_hyprvibe_sddm_once verify_hyprvibe_sddm || exit 1
    log_phase "Theme Assets Summary"
    log_success "Theme assets installation completed successfully."
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
COMMON_LIB="${SCRIPT_DIR}/lib/common.sh"

if [[ ! -r "$COMMON_LIB" ]]; then
    echo "Error: Missing common helper library: $COMMON_LIB" >&2
    exit 1
fi

# shellcheck disable=SC1090
source "$COMMON_LIB"

USER_HOME="${USER_HOME:-$(resolve_user_home)}"
MKINITCPIO_CONF="${MKINITCPIO_CONF:-/etc/mkinitcpio.conf}"
GRUB_DEFAULT_FILE="${GRUB_DEFAULT_FILE:-/etc/default/grub}"
BOOT_DIR="${BOOT_DIR:-/boot}"

mkdir -p "${USER_HOME}/Pictures/Screenshots" "${USER_HOME}/Pictures/Recordings"

MPV_DIR="${USER_HOME}/.config/mpv"
SCRIPTS_DIR="${MPV_DIR}/scripts"
SCRIPT_OPTS_DIR="${MPV_DIR}/script-opts"
TMP_DIR="$(mktemp -d)"

cleanup() {
    rm -rf "$TMP_DIR"
}
trap cleanup EXIT

ensure_command() {
    local cmd="$1"
    if ! command -v "$cmd" >/dev/null 2>&1; then
        log_error "Required command not found: $cmd"
        return 1
    fi
}

download_file() {
    local url="$1"
    local destination="$2"
    local tmp_file="${TMP_DIR}/$(basename "$destination").tmp"

    mkdir -p "$(dirname "$destination")" || return 1

    curl -fL --retry 5 --retry-delay 2 --retry-connrefused --connect-timeout 20 \
        "$url" -o "$tmp_file" || return 1

    mv -f "$tmp_file" "$destination"
}

enable_service_if_present() {
    local mode="$1"
    local service="$2"

    if [[ "$mode" == "system" ]]; then
        if ! systemctl list-unit-files "$service" >/dev/null 2>&1; then
            log_warn "Skipping missing system service: $service"
            return 0
        fi

        if [[ "$service" == "sddm.service" ]]; then
            sudo systemctl enable "$service" || sudo systemctl enable --force "$service" || log_warn "Failed to enable $service (chroot?)"
        else
            sudo systemctl enable "$service" || log_warn "Failed to enable $service (chroot?)"
        fi
        return 0
    fi

    if ! systemctl --user list-unit-files "$service" >/dev/null 2>&1; then
        log_warn "Skipping missing user service: $service"
        return 0
    fi

    systemctl --user enable "$service" || log_warn "Failed to enable user service $service (chroot?)"
}

prepare_mpd_environment() {
    local mpd_config_dir="${USER_HOME}/.config/mpd"
    local mpd_config_file="${mpd_config_dir}/mpd.conf"
    local mpd_playlists_dir="${mpd_config_dir}/playlists"
    local mpd_music_dir="${USER_HOME}/Music/music"

    log_info "Preparing MPD directories"
    mkdir -p "$mpd_config_dir" "$mpd_playlists_dir" "$mpd_music_dir"

    if [[ ! -f "$mpd_config_file" ]]; then
        log_warn "MPD config not found at ${mpd_config_file}; ensure dotfiles stow ran before this step."
    fi
}

configure_network_bbr() {
    local sysctl_file="${NETWORK_SYSCTL_FILE:-/etc/sysctl.d/99-hyprvibe-network.conf}"
    local mod_file="${BBR_MODULES_LOAD_FILE:-/etc/modules-load.d/tcp_bbr.conf}"

    log_info "Configuring TCP BBR + fq pacing"
    sudo mkdir -p "$(dirname "$mod_file")" "$(dirname "$sysctl_file")"
    printf '%s\n' "tcp_bbr" | sudo tee "$mod_file" > /dev/null
    cat <<'EOF' | sudo tee "$sysctl_file" > /dev/null
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
EOF
    sudo modprobe tcp_bbr || log_warn "Could not load tcp_bbr module (expected in chroot)"
    sudo sysctl -p "$sysctl_file" > /dev/null || log_warn "Could not apply $sysctl_file (expected in chroot)"
}

ensure_zsh_default_shell() {
    local target_user="${SUDO_USER:-${USER:-$(id -un)}}"
    local zsh_bin=""
    zsh_bin="$(command -v zsh 2>/dev/null || true)"
    [[ -n "$zsh_bin" && -x "$zsh_bin" ]] || return 0
    if ! grep -Fxq "$zsh_bin" /etc/shells 2>/dev/null; then
        return 0
    fi
    local current_shell=""
    current_shell="$(getent passwd "$target_user" 2>/dev/null | cut -d: -f7 || true)"
    if [[ "$current_shell" == "$zsh_bin" ]]; then
        return 0
    fi
    log_info "Setting default login shell for ${target_user} to ${zsh_bin}"
    sudo chsh -s "$zsh_bin" "$target_user" || log_warn "Could not set default shell to ${zsh_bin}"
}

enable_services() {
    local -a global_services=(
        "NetworkManager.service"
        "sddm.service"
        "bluetooth.service"
    )

    local -a user_services=(
        "mpd.service"
        "mpDris2.service"
        "wireplumber.service"
    )
    if [[ "${HYPRVIBE_PROFILE:-full}" != "minimal" ]]; then
        user_services=("aria2.service" "${user_services[@]}")
    fi

    log_phase "Service Enablement"
    log_info "Enabling global services"
    local service
    for service in "${global_services[@]}"; do
        enable_service_if_present "system" "$service"
    done

    log_info "Disabling Wi-Fi power save"
    sudo mkdir -p /etc/NetworkManager/conf.d
    echo -e "[connection]\nwifi.powersave = 2" | sudo tee /etc/NetworkManager/conf.d/99-disable-wifi-powersave.conf > /dev/null
    sudo systemctl restart NetworkManager || log_warn "Could not restart NetworkManager (expected in chroot)"

    configure_network_bbr

    log_info "Configuring UFW rules"
    if command -v ufw >/dev/null 2>&1; then
        sudo ufw allow 53317/tcp || log_warn "Could not add ufw 53317/tcp rule (chroot or kernel update pending?)"
        sudo ufw allow 53317/udp || log_warn "Could not add ufw 53317/udp rule (chroot or kernel update pending?)"
    else
        log_warn "ufw not found, skipping firewall rules"
    fi

    ensure_zsh_default_shell

    log_info "Enabling user services"
    prepare_mpd_environment
    for service in "${user_services[@]}"; do
        enable_service_if_present "user" "$service"
    done

    log_success "Service enablement completed"
}

install_uosc_stack() {
    ensure_command curl
    ensure_command unzip

    mkdir -p "$MPV_DIR" "$SCRIPTS_DIR" "$SCRIPT_OPTS_DIR"

    log_phase "uosc + thumbfast"
    log_info "Installing latest uosc"
    download_file "https://github.com/tomasklaen/uosc/releases/latest/download/uosc.zip" "$TMP_DIR/uosc.zip"
    unzip -oq "$TMP_DIR/uosc.zip" -d "$MPV_DIR"

    log_info "Installing latest uosc.conf"
    download_file "https://github.com/tomasklaen/uosc/releases/latest/download/uosc.conf" "$SCRIPT_OPTS_DIR/uosc.conf"

    log_info "Installing thumbfast"
    download_file "https://raw.githubusercontent.com/po5/thumbfast/master/thumbfast.lua" "$SCRIPTS_DIR/thumbfast.lua"
    download_file "https://raw.githubusercontent.com/po5/thumbfast/master/thumbfast.conf" "$SCRIPT_OPTS_DIR/thumbfast.conf"

    if [[ ! -f "$SCRIPTS_DIR/uosc/main.lua" ]]; then
        log_error "uosc main.lua was not found after extraction."
        return 1
    fi

    if [[ -n "${OPEN_SUBTITLES_KEY:-}" && "${OPEN_SUBTITLES_KEY}" != "YOUR_API_KEY_HERE" ]]; then
        log_info "Applying OpenSubtitles key"
        sed -i -E "s|open_subtitles_api_key = .*|open_subtitles_api_key = '${OPEN_SUBTITLES_KEY}',|" "$SCRIPTS_DIR/uosc/main.lua"
    fi

    log_success "uosc + thumbfast install complete"
}

detect_gpu_drivers() {
    local gpu_info=""
    if command -v lspci >/dev/null 2>&1; then
        gpu_info="$(lspci -nnk 2>/dev/null | grep -i -EA3 'VGA|3D|Display' || true)"
    fi

    local -A seen=()
    local -a drivers=()
    local mod
    for mod in amdgpu i915 xe; do
        if [[ -n "$gpu_info" ]]; then
            if printf '%s\n' "$gpu_info" | grep -iqE "Kernel driver in use:\s*${mod}\b"; then
                seen["$mod"]=1
                drivers+=("$mod")
            fi
        elif [[ -d "/sys/module/${mod}" ]]; then
            seen["$mod"]=1
            drivers+=("$mod")
        fi
    done

    if (( ${#drivers[@]} > 0 )); then
        printf '%s\n' "${drivers[@]}"
        return 0
    fi
    return 1
}

_elevate_cmd() {
    local target="$1"
    shift
    if [[ -w "$target" || -w "$(dirname "$target")" || "$EUID" -eq 0 ]]; then
        "$@"
    else
        sudo "$@"
    fi
}

configure_mkinitcpio_plymouth_and_kms() {
    [[ -f "$MKINITCPIO_CONF" ]] || return 0

    local -a gpu_mods=()
    mapfile -t gpu_mods < <(detect_gpu_drivers || true)

    local mods_csv="${gpu_mods[*]:-}"
    local tmp_mk
    tmp_mk="$(mktemp "${TMP_DIR}/mkinitcpio.conf.XXXXXX")"

    if [[ ! -f "${MKINITCPIO_CONF}.hyprvibe_bak" ]]; then
        _elevate_cmd "$MKINITCPIO_CONF" cp -p "$MKINITCPIO_CONF" "${MKINITCPIO_CONF}.hyprvibe_bak" 2>/dev/null || true
    fi

    awk -v mods_str="$mods_csv" '
    BEGIN {
        n_mods = split(mods_str, add_mods, /[[:space:]]+/)
        done_mods = 0
        done_hooks = 0
    }
    !done_mods && /^MODULES=\([^)]*\)/ {
        done_mods = 1
        open_p = index($0, "(")
        close_p = index($0, ")")
        prefix = substr($0, 1, open_p)
        body = substr($0, open_p + 1, close_p - open_p - 1)
        suffix = substr($0, close_p)
        n_cur = split(body, cur, /[[:space:]]+/)
        delete seen
        out = ""
        for (i = 1; i <= n_cur; i++) {
            if (cur[i] != "") {
                seen[cur[i]] = 1
                out = (out == "" ? cur[i] : out " " cur[i])
            }
        }
        for (i = 1; i <= n_mods; i++) {
            if (add_mods[i] != "" && !(add_mods[i] in seen)) {
                seen[add_mods[i]] = 1
                out = (out == "" ? add_mods[i] : out " " add_mods[i])
            }
        }
        print prefix out suffix
        next
    }
    !done_hooks && /^HOOKS=\([^)]*\)/ {
        done_hooks = 1
        open_p = index($0, "(")
        close_p = index($0, ")")
        prefix = substr($0, 1, open_p)
        body = substr($0, open_p + 1, close_p - open_p - 1)
        suffix = substr($0, close_p)
        n_cur = split(body, cur, /[[:space:]]+/)
        has_ply = 0
        for (i = 1; i <= n_cur; i++) {
            if (cur[i] == "plymouth") has_ply = 1
        }
        if (has_ply) {
            print $0
            next
        }
        inserted = 0
        out = ""
        for (i = 1; i <= n_cur; i++) {
            if (cur[i] == "") continue
            out = (out == "" ? cur[i] : out " " cur[i])
            if (!inserted && (cur[i] == "udev" || cur[i] == "systemd")) {
                out = out " plymouth"
                inserted = 1
            }
        }
        if (!inserted) {
            out = (out == "" ? "plymouth" : out " plymouth")
        }
        print prefix out suffix
        next
    }
    { print }
    ' "$MKINITCPIO_CONF" > "$tmp_mk"

    _elevate_cmd "$MKINITCPIO_CONF" install -m 644 "$tmp_mk" "$MKINITCPIO_CONF"
}

_inject_quiet_splash_file() {
    local target="$1"
    [[ -f "$target" ]] || return 0

    local tmp_out
    tmp_out="$(mktemp "${TMP_DIR}/bootcfg.XXXXXX")"

    if [[ ! -f "${target}.hyprvibe_bak" ]]; then
        _elevate_cmd "$target" cp -p "$target" "${target}.hyprvibe_bak" 2>/dev/null || true
    fi

    awk '
    function ensure_tokens(val,   n, arr, i, has_q, has_s, out) {
        n = split(val, arr, /[[:space:]]+/)
        has_q = 0; has_s = 0; out = ""
        for (i = 1; i <= n; i++) {
            if (arr[i] == "") continue
            if (arr[i] == "quiet") has_q = 1
            if (arr[i] == "splash") has_s = 1
            out = (out == "" ? arr[i] : out " " arr[i])
        }
        if (!has_q) out = (out == "" ? "quiet" : out " quiet")
        if (!has_s) out = (out == "" ? "splash" : out " splash")
        return out
    }
    BEGIN { done = 0 }
    {
        # Support both single-quoted (CachyOS default) and double-quoted (Arch default) GRUB_CMDLINE_LINUX_DEFAULT
        if (!done && /^GRUB_CMDLINE_LINUX_DEFAULT=".*"$/) {
            done = 1
            val = substr($0, 29, length($0) - 29)
            print "GRUB_CMDLINE_LINUX_DEFAULT=\"" ensure_tokens(val) "\""
            next
        }
        if (!done && /^GRUB_CMDLINE_LINUX_DEFAULT='\''.*'\''$/) {
            done = 1
            val = substr($0, 29, length($0) - 29)
            print "GRUB_CMDLINE_LINUX_DEFAULT='\''" ensure_tokens(val) "'\''"
            next
        }
        print
    }
    ' "$target" > "$tmp_out"

    _elevate_cmd "$target" install -m 644 "$tmp_out" "$target"
}

configure_bootloader_kernel_params() {
    # Only touch GRUB configs; leave systemd-boot, Limine, and all other bootloaders untouched.
    if [[ -f "$GRUB_DEFAULT_FILE" && -d "${BOOT_DIR}/grub" ]]; then
        log_info "Ensuring quiet splash in ${GRUB_DEFAULT_FILE}"
        _inject_quiet_splash_file "$GRUB_DEFAULT_FILE"
        if command -v grub-mkconfig >/dev/null 2>&1; then
            _elevate_cmd "${BOOT_DIR}/grub/grub.cfg" grub-mkconfig -o "${BOOT_DIR}/grub/grub.cfg" >/dev/null 2>&1 || true
        fi
    else
        log_info "Non-GRUB bootloader detected; leaving bootloader config untouched."
    fi
}

setup_grub_theme() {
    log_phase "GRUB Monochrome Theme"

    if [[ ! -f "$GRUB_DEFAULT_FILE" || ! -d "${BOOT_DIR}/grub" ]]; then
        log_info "GRUB not detected; leaving bootloader untouched."
        return 0
    fi

    local grub_local_dir="${SCRIPT_DIR}/../grub-theme/hyprvibe"
    local grub_sys_dir="${GRUB_SYS_THEME_DIR:-/usr/share/grub/themes/hyprvibe}"
    local grub_theme_txt="${grub_sys_dir}/theme.txt"

    if [[ ! -f "${grub_local_dir}/theme.txt" ]]; then
        log_info "No bundled HyprVibe GRUB theme found at ${grub_local_dir}; leaving current GRUB theme untouched."
        return 0
    fi

    # Install HyprVibe GRUB theme alongside any existing distro themes (never delete cachyos/starfield)
    log_info "Installing HyprVibe monochrome GRUB theme to ${grub_sys_dir} (preserving existing themes)"
    _elevate_cmd "$grub_sys_dir" mkdir -p "$grub_sys_dir"
    if command -v rsync >/dev/null 2>&1; then
        _elevate_cmd "$grub_sys_dir" rsync -r -t --delete --no-links \
            --chown=root:root --chmod=D755,F644 \
            "${grub_local_dir}/" "${grub_sys_dir}/"
    else
        _elevate_cmd "$grub_sys_dir" cp -r --no-preserve=ownership "${grub_local_dir}/." "${grub_sys_dir}/"
        _elevate_cmd "$grub_sys_dir" chown -R root:root "$grub_sys_dir" 2>/dev/null || true
    fi

    if [[ ! -f "${GRUB_DEFAULT_FILE}.hyprvibe_bak" ]]; then
        _elevate_cmd "$GRUB_DEFAULT_FILE" cp -p "$GRUB_DEFAULT_FILE" "${GRUB_DEFAULT_FILE}.hyprvibe_bak" 2>/dev/null || true
    fi

    local tmp_grub
    tmp_grub="$(mktemp "${TMP_DIR}/grub.default.XXXXXX")"
    awk -v theme_path="$grub_theme_txt" '
    BEGIN { set_theme = 0; set_gfx = 0; set_sub = 0; set_cn = 0; set_ch = 0 }
    {
        if (/^[[:space:]]*#?[[:space:]]*GRUB_THEME=/) {
            if (!set_theme) {
                print "GRUB_THEME=\"" theme_path "\""
                set_theme = 1
            }
            next
        }
        if (/^[[:space:]]*GRUB_TERMINAL_OUTPUT=.*console/) {
            print "#" $0
            next
        }
        if (/^[[:space:]]*#?[[:space:]]*GRUB_GFXMODE=/) {
            if (!set_gfx) {
                print "GRUB_GFXMODE=auto"
                set_gfx = 1
            }
            next
        }
        if (/^[[:space:]]*#?[[:space:]]*GRUB_DISABLE_SUBMENU=/) {
            if (!set_sub) {
                print "GRUB_DISABLE_SUBMENU=false"
                set_sub = 1
            }
            next
        }
        if (/^[[:space:]]*#?[[:space:]]*GRUB_COLOR_NORMAL=/) {
            if (!set_cn) {
                print "GRUB_COLOR_NORMAL=\"light-gray/black\""
                set_cn = 1
            }
            next
        }
        if (/^[[:space:]]*#?[[:space:]]*GRUB_COLOR_HIGHLIGHT=/) {
            if (!set_ch) {
                print "GRUB_COLOR_HIGHLIGHT=\"black/light-gray\""
                set_ch = 1
            }
            next
        }
        print
    }
    END {
        if (!set_theme) print "GRUB_THEME=\"" theme_path "\""
        if (!set_gfx) print "GRUB_GFXMODE=auto"
        if (!set_sub) print "GRUB_DISABLE_SUBMENU=false"
        if (!set_cn) print "GRUB_COLOR_NORMAL=\"light-gray/black\""
        if (!set_ch) print "GRUB_COLOR_HIGHLIGHT=\"black/light-gray\""
    }
    ' "$GRUB_DEFAULT_FILE" > "$tmp_grub"

    _elevate_cmd "$GRUB_DEFAULT_FILE" install -m 644 "$tmp_grub" "$GRUB_DEFAULT_FILE"

    # Silence "Booting '...' / Loading Linux ... / Loading initial ramdisk ..." text so
    # selecting an entry transitions smoothly over solid black straight into Plymouth
    # (while menu_color_normal/highlight above keep the E edit screen readable).
    local grub_d_dir="${GRUB_D_DIR:-/etc/grub.d}"
    if [[ -d "$grub_d_dir" ]]; then
        local silent_hook="${grub_d_dir}/01_hyprvibe_silent"
        local tmp_hook
        tmp_hook="$(mktemp "${TMP_DIR}/grub.silent.XXXXXX")"
        cat > "$tmp_hook" <<'EOF'
#!/bin/sh
# Keep boot-transition stdout ("Booting ...", "Loading Linux ...", "Loading initial ramdisk ...")
# invisible on black so GRUB hands off cleanly to Plymouth without flashing text.
cat <<'GRUBEOF'
set color_normal=black/black
set color_highlight=white/dark-gray
GRUBEOF
EOF
        _elevate_cmd "$silent_hook" install -m 755 "$tmp_hook" "$silent_hook"
    fi

    if command -v grub-mkconfig >/dev/null 2>&1; then
        log_info "Regenerating ${BOOT_DIR}/grub/grub.cfg..."
        _elevate_cmd "${BOOT_DIR}/grub/grub.cfg" grub-mkconfig -o "${BOOT_DIR}/grub/grub.cfg" >/dev/null 2>&1 || log_warn "grub-mkconfig reported a warning."
    fi
    log_success "HyprVibe monochrome GRUB theme activated."
}

setup_plymouth_glitch() {
    log_phase "Plymouth & Early KMS Setup"

    local plymouth_local_dir="${SCRIPT_DIR}/../plymouth-theme/glitch"

    if [[ -d "$plymouth_local_dir" ]]; then
        log_info "Installing Plymouth 'glitch' theme from repository (root:root 755/644)"
        sudo mkdir -p "/usr/share/plymouth/themes/glitch"
        if command -v rsync >/dev/null 2>&1; then
            sudo rsync -r -t --delete --no-links --chown=root:root --chmod=D755,F644 "${plymouth_local_dir}/" "/usr/share/plymouth/themes/glitch/"
        else
            sudo cp -r --no-preserve=ownership "${plymouth_local_dir}/." "/usr/share/plymouth/themes/glitch/"
            sudo chown -R root:root "/usr/share/plymouth/themes/glitch"
        fi
    else
        log_warn "Plymouth theme 'glitch' not found in $plymouth_local_dir. Assuming already installed or skipping default copy."
    fi

    configure_mkinitcpio_plymouth_and_kms
    configure_bootloader_kernel_params

    log_info "Applying theme and rebuilding initramfs (-R flag)..."
    if command -v plymouth-set-default-theme >/dev/null 2>&1; then
        sudo plymouth-set-default-theme -R glitch || {
            command -v mkinitcpio >/dev/null 2>&1 && sudo mkinitcpio -P || log_warn "Initramfs rebuild skipped (mkinitcpio unavailable)"
        }
        log_success "Plymouth early KMS glitch theme applied."
    elif command -v mkinitcpio >/dev/null 2>&1; then
        log_warn "Plymouth CLI missing! Falling back to raw mkinitcpio -P."
        sudo mkinitcpio -P || log_warn "mkinitcpio -P reported a warning."
    else
        log_warn "Neither plymouth-set-default-theme nor mkinitcpio found; skipping initramfs rebuild."
    fi
}


configure_flatpak_themes() {
    log_phase "Flatpak Themes"

    if ! command -v flatpak >/dev/null 2>&1; then
        log_warn "Flatpak missing. Skip."
        return 0
    fi

    log_info "Override flatpak to dark theme and hyprvibe state dir"
    flatpak override --user --filesystem="${USER_HOME}/.themes"
    flatpak override --user --filesystem="${USER_HOME}/.icons"
    flatpak override --user --filesystem="${USER_HOME}/.local/share/themes"
    flatpak override --user --filesystem="${USER_HOME}/.local/share/icons"
    flatpak override --user --filesystem="${USER_HOME}/.local/state/hyprvibe:ro"
    flatpak override --user --filesystem="${USER_HOME}/.config/gtk-3.0:ro"
    flatpak override --user --filesystem="${USER_HOME}/.config/gtk-4.0:ro"
    flatpak override --user --env=GTK_THEME=adw-gtk3-dark

    log_success "Flatpak dark theme done"
}

ensure_tmux_tpm() {
    log_phase "Tmux Plugin Manager (TPM)"

    local tpm_dir="${USER_HOME}/.tmux/plugins/tpm"
    if [[ -d "$tpm_dir" ]]; then
        log_success "TPM already present at ${tpm_dir}"
        return 0
    fi
    if ! command -v git >/dev/null 2>&1; then
        log_warn "git missing; cannot clone TPM."
        return 0
    fi
    mkdir -p "$(dirname "$tpm_dir")"
    git clone https://github.com/tmux-plugins/tpm "$tpm_dir"
    log_success "TPM installed to ${tpm_dir}"
}

ensure_yazi_plugins() {
    log_phase "Yazi Plugins"

    local yazi_cfg="${USER_HOME}/.config/yazi"
    local pkg_file="${yazi_cfg}/package.toml"
    if [[ ! -f "$pkg_file" ]]; then
        log_warn "Yazi package manifest missing at ${pkg_file}; ensure stow ran first."
        return 0
    fi
    if ! command -v ya >/dev/null 2>&1; then
        log_warn "ya CLI not found; skipping Yazi plugin install."
        return 0
    fi

    if [[ -d "${yazi_cfg}/plugins/full-border.yazi" && -d "${yazi_cfg}/plugins/mount.yazi" && -d "${yazi_cfg}/plugins/gvfs.yazi" ]]; then
        log_success "Yazi plugins already present at ${yazi_cfg}/plugins"
        return 0
    fi

    log_info "Installing Yazi plugins from package.toml"
    if GIT_TERMINAL_PROMPT=0 timeout 30 env HOME="$USER_HOME" YAZI_CONFIG_HOME="$yazi_cfg" ya pkg install; then
        log_success "Yazi plugins installed to ${yazi_cfg}/plugins"
    else
        log_warn "ya pkg install reported an error (offline?); plugins will auto-install on first terminal open."
    fi
}

install_comix_cursors() {
    log_phase "Comix Cursors"

    local icons_dir="${USER_HOME}/.local/share/icons"
    mkdir -p "$icons_dir"

    if [[ -d "${icons_dir}/ComixCursors-White/cursors" && -d "${icons_dir}/ComixCursors-Black/cursors" ]]; then
        log_success "Comix Cursors already installed in ${icons_dir}"
        return 0
    fi

    if ! command -v curl >/dev/null 2>&1 || ! command -v tar >/dev/null 2>&1; then
        log_warn "curl or tar missing; skipping Comix Cursors install."
        return 0
    fi

    local tmp_dir archive_url archive_file
    tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/hyprvibe-comixcursors.XXXXXX")"
    archive_url="https://limitland.gitlab.io/comixcursors/ComixCursors-0.10.1.tar.bz2"
    archive_file="${tmp_dir}/ComixCursors-0.10.1.tar.bz2"

    log_info "Downloading Comix Cursors 0.10.1 from GitLab Pages..."
    if ! curl -fsSL --retry 2 --connect-timeout 15 "$archive_url" -o "$archive_file"; then
        log_warn "Failed to download Comix Cursors (offline?); skipping."
        rm -rf "$tmp_dir"
        return 0
    fi

    if ! tar -xjf "$archive_file" -C "$tmp_dir"; then
        log_warn "Failed to extract Comix Cursors archive; skipping."
        rm -rf "$tmp_dir"
        return 0
    fi

    local installed=0 d base
    while IFS= read -r -d '' d; do
        base="$(basename "$d")"
        rm -rf "${icons_dir:?}/${base}"
        cp -a "$d" "${icons_dir}/${base}"
        installed=$((installed + 1))
    done < <(find "$tmp_dir" -maxdepth 2 -type d -name 'ComixCursors-*' -exec test -d '{}/cursors' \; -print0)

    rm -rf "$tmp_dir"

    if (( installed > 0 )); then
        log_success "Installed ${installed} Comix Cursors variants to ${icons_dir}"
    else
        log_warn "No cursor themes found inside Comix Cursors archive."
    fi
}

configure_gsettings() {
    log_phase "GSettings Configuration"

    if ! command -v gsettings >/dev/null 2>&1; then
        log_warn "gsettings missing. Skip."
        return 0
    fi

    log_info "Set prefer-dark and foot terminal"
    
    # Dark mode
    gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark' 2>/dev/null || true
    
    # Terminal for various DE schemas (silently fail if schema does not exist)
    gsettings set org.gnome.desktop.default-applications.terminal exec 'foot' 2>/dev/null || true
    gsettings set org.cinnamon.desktop.default-applications.terminal exec 'foot' 2>/dev/null || true
    gsettings set org.mate.applications-terminal exec 'foot' 2>/dev/null || true
    
    log_success "GSettings done"
}

show_usage() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Modular miscellaneous system setup tasks. If no options are specified,
all tasks are run (--all).

Options:
  --all                   Run all miscellaneous setup tasks (default for full profile)
  --profile minimal|full  Select minimal (no flatpak/aria2/comix) or full profile
  --uosc                  Install MPV uosc and thumbfast stack
  --plymouth              Install Plymouth glitch theme and rebuild initramfs
  --grub                  Install monochrome GRUB theme (GRUB only; skips other bootloaders)
  --flatpak               Configure Flatpak theme overrides
  --gsettings             Configure dark color-scheme and terminal in gsettings
  --services              Enable system and user services, Wi-Fi powersave, firewall
  --yazi                  Install declared Yazi plugins via ya pkg install
  --cursors               Install Comix Cursors from GitLab into ~/.local/share/icons
  -h, --help              Show this help message
EOF
}

main() {
    setup_colors

    local run_all=false
    local run_uosc=false
    local run_plymouth=false
    local run_grub=false
    local run_flatpak=false
    local run_gsettings=false
    local run_services=false
    local run_yazi=false
    local run_cursors=false
    local run_tpm=false
    local explicit_tasks=false
    local misc_profile="${HYPRVIBE_PROFILE:-full}"

    while (( $# > 0 )); do
        case "$1" in
            --profile)
                if (( $# < 2 )); then
                    log_error "--profile requires an argument (minimal or full)"
                    exit 1
                fi
                misc_profile="$2"
                shift 2
                ;;
            --profile=*)
                misc_profile="${1#*=}"
                shift
                ;;
            --all)
                run_all=true
                explicit_tasks=true
                shift
                ;;
            --uosc)
                run_uosc=true
                explicit_tasks=true
                shift
                ;;
            --plymouth)
                run_plymouth=true
                explicit_tasks=true
                shift
                ;;
            --grub)
                run_grub=true
                explicit_tasks=true
                shift
                ;;
            --flatpak)
                run_flatpak=true
                explicit_tasks=true
                shift
                ;;
            --gsettings)
                run_gsettings=true
                explicit_tasks=true
                shift
                ;;
            --services)
                run_services=true
                explicit_tasks=true
                shift
                ;;
            --yazi)
                run_yazi=true
                explicit_tasks=true
                shift
                ;;
            --cursors)
                run_cursors=true
                explicit_tasks=true
                shift
                ;;
            -h|--help)
                show_usage
                exit 0
                ;;
            *)
                log_error "Unknown option: $1"
                show_usage
                exit 1
                ;;
        esac
    done

    HYPRVIBE_PROFILE="$misc_profile"
    export HYPRVIBE_PROFILE

    if [[ "$explicit_tasks" != "true" ]]; then
        if [[ "$misc_profile" == "minimal" ]]; then
            run_uosc=true
            run_plymouth=true
            run_grub=true
            run_gsettings=true
            run_services=true
            run_yazi=true
            run_tpm=true
        else
            run_all=true
        fi
    fi

    if [[ "$run_all" == "true" ]]; then
        run_uosc=true
        run_plymouth=true
        run_grub=true
        run_flatpak=true
        run_gsettings=true
        run_services=true
        run_yazi=true
        run_cursors=true
        run_tpm=true
    fi

    # Non-destructively ensure ~/Pictures/Wallpapers/<theme> exists for every discovered theme
    if [[ -x "${SCRIPT_DIR}/hyprvibe-theme" ]]; then
        USER_HOME="$USER_HOME" "${SCRIPT_DIR}/hyprvibe-theme" sync-wallpapers 2>/dev/null || true
    fi

    if [[ "$run_plymouth" == "true" || "$run_grub" == "true" || "$run_services" == "true" ]]; then
        log_info "Validating sudo credentials for miscellaneous tasks..."
        if ! sudo -v; then
            log_error "Sudo authorization failed."
            exit 1
        fi
    fi

    if [[ "$run_uosc" == "true" ]]; then
        install_uosc_stack
    fi
    if [[ "$run_plymouth" == "true" ]]; then
        setup_plymouth_glitch
    fi
    if [[ "$run_grub" == "true" ]]; then
        setup_grub_theme
    fi
    if [[ "$run_flatpak" == "true" ]]; then
        configure_flatpak_themes
    fi
    if [[ "$run_gsettings" == "true" ]]; then
        configure_gsettings
    fi
    if [[ "$run_tpm" == "true" ]]; then
        ensure_tmux_tpm
    fi
    if [[ "$run_yazi" == "true" ]]; then
        ensure_yazi_plugins
    fi
    if [[ "$run_cursors" == "true" ]]; then
        install_comix_cursors
    fi
    if [[ "$run_services" == "true" ]]; then
        enable_services
    fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi

#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
COMMON_LIB="${SCRIPT_DIR}/lib/common.sh"
BOOT_SETUP_LIB="${SCRIPT_DIR}/lib/boot-setup.sh"

if [[ ! -r "$COMMON_LIB" ]]; then
    echo "Error: Missing common helper library: $COMMON_LIB" >&2
    exit 1
fi
if [[ ! -r "$BOOT_SETUP_LIB" ]]; then
    echo "Error: Missing boot setup library: $BOOT_SETUP_LIB" >&2
    exit 1
fi

# shellcheck disable=SC1090
source "$COMMON_LIB"
# shellcheck disable=SC1090
source "$BOOT_SETUP_LIB"

USER_HOME="${USER_HOME:-$(resolve_user_home)}"
MKINITCPIO_CONF="${MKINITCPIO_CONF:-/etc/mkinitcpio.conf}"
GRUB_DEFAULT_FILE="${GRUB_DEFAULT_FILE:-/etc/default/grub}"
BOOT_DIR="${BOOT_DIR:-/boot}"

MPV_DIR="${USER_HOME}/.config/mpv"
SCRIPTS_DIR="${MPV_DIR}/scripts"
SCRIPT_OPTS_DIR="${MPV_DIR}/script-opts"
TMP_DIR="$(mktemp -d)"
PREFETCH_PID=""
HYPRVIBE_MISC_DIRECT=0

# Pinned upstream versions & SHA-256 digests (update together when bumping)
THUMBFAST_COMMIT="330d25ff55c749046051370a2afe5cd045e8f9fe"
THUMBFAST_LUA_SHA256="ff7ce48f324044af84d3e351bdba3b26507260d0057368e532175db142b99d99"
THUMBFAST_CONF_SHA256="b4cfc2d8711e36067b0692e9215d5188e2f0f33717d5daca1bdd0f2d55360dd2"
COMIX_CURSORS_URL="https://limitland.gitlab.io/comixcursors/ComixCursors-0.10.1.tar.bz2"
COMIX_CURSORS_SHA256="51d81738698bb20063470cbd5e8b97bf12fedabf8dc27ffccc3f95e09c0159c2"

stop_prefetch() {
    if [[ -n "${PREFETCH_PID:-}" ]] && kill -0 "$PREFETCH_PID" 2>/dev/null; then
        # Kill the entire prefetch process group (nested subshells + curl children) immediately.
        kill -TERM -- "-${PREFETCH_PID}" 2>/dev/null || kill -TERM "$PREFETCH_PID" 2>/dev/null || true
        wait "$PREFETCH_PID" 2>/dev/null || true
    fi
    PREFETCH_PID=""
}

cleanup() {
    stop_prefetch
    rm -rf "$TMP_DIR"
}
trap cleanup EXIT

download_file() {
    local url="$1"
    local destination="$2"
    local tmp_file="${TMP_DIR}/$(basename "$destination").tmp"

    mkdir -p "$(dirname "$destination")" || return 1

    curl -fL --retry 5 --retry-delay 2 --retry-connrefused --connect-timeout 20 \
        "$url" -o "$tmp_file" || return 1

    mv -f "$tmp_file" "$destination"
}

prefetch_uosc_assets() {
    command -v curl >/dev/null 2>&1 || return 0
    trap 'kill $(jobs -p) 2>/dev/null || true; wait 2>/dev/null || true; exit 0' INT TERM
    local -a pids=()
    download_file "https://raw.githubusercontent.com/po5/thumbfast/${THUMBFAST_COMMIT}/thumbfast.lua" "$TMP_DIR/thumbfast.lua" >/dev/null 2>&1 &
    pids+=($!)
    if [[ ! -e "$SCRIPT_OPTS_DIR/thumbfast.conf" ]]; then
        download_file "https://raw.githubusercontent.com/po5/thumbfast/${THUMBFAST_COMMIT}/thumbfast.conf" "$TMP_DIR/thumbfast.conf" >/dev/null 2>&1 &
        pids+=($!)
    fi
    if command -v jq >/dev/null 2>&1; then
        (
            trap 'kill $(jobs -p) 2>/dev/null || true; wait 2>/dev/null || true; exit 0' INT TERM
            if download_file "https://api.github.com/repos/tomasklaen/uosc/releases/latest" "$TMP_DIR/uosc_release.json" >/dev/null 2>&1; then
                local uosc_zip_url uosc_conf_url
                uosc_zip_url="$(jq -r '.assets[]? | select(.name == "uosc.zip") | .browser_download_url // empty' "$TMP_DIR/uosc_release.json" 2>/dev/null || true)"
                uosc_conf_url="$(jq -r '.assets[]? | select(.name == "uosc.conf") | .browser_download_url // empty' "$TMP_DIR/uosc_release.json" 2>/dev/null || true)"
                local -a upids=()
                if [[ "$uosc_zip_url" == https://github.com/tomasklaen/uosc/releases/download/* ]]; then
                    download_file "$uosc_zip_url" "$TMP_DIR/uosc.zip" >/dev/null 2>&1 &
                    upids+=($!)
                fi
                if [[ ! -e "$SCRIPT_OPTS_DIR/uosc.conf" && "$uosc_conf_url" == https://github.com/tomasklaen/uosc/releases/download/* ]]; then
                    download_file "$uosc_conf_url" "$TMP_DIR/uosc.conf" >/dev/null 2>&1 &
                    upids+=($!)
                fi
                local p
                for p in "${upids[@]}"; do wait "$p" 2>/dev/null || true; done
            fi
        ) &
        pids+=($!)
    fi
    local p
    for p in "${pids[@]}"; do wait "$p" 2>/dev/null || true; done
}

start_misc_prefetch() {
    local want_uosc="$1"
    local want_cursors="$2"
    [[ "$want_uosc" == "true" || "$want_cursors" == "true" ]] || return 0
    command -v curl >/dev/null 2>&1 || return 0

    local had_monitor=0
    [[ $- == *m* ]] && had_monitor=1
    set -m
    (
        trap 'kill $(jobs -p) 2>/dev/null || true; wait 2>/dev/null || true; exit 0' INT TERM
        local -a bg_pids=()
        if [[ "$want_uosc" == "true" ]]; then
            prefetch_uosc_assets &
            bg_pids+=($!)
        fi
        local icons_dir="${USER_HOME}/.local/share/icons"
        if [[ "$want_cursors" == "true" ]] && ! { [[ -d "${icons_dir}/ComixCursors-White/cursors" && -d "${icons_dir}/ComixCursors-Black/cursors" ]]; }; then
            download_file "$COMIX_CURSORS_URL" "${TMP_DIR}/ComixCursors-0.10.1.tar.bz2" >/dev/null 2>&1 &
            bg_pids+=($!)
        fi
        local bp
        for bp in ${bg_pids[@]+"${bg_pids[@]}"}; do wait "$bp" 2>/dev/null || true; done
    ) </dev/null >/dev/null 2>&1 &
    PREFETCH_PID="$!"
    (( had_monitor == 0 )) && set +m
}

wait_misc_prefetch() {
    if [[ -n "${PREFETCH_PID:-}" ]]; then
        wait "$PREFETCH_PID" 2>/dev/null || true
        PREFETCH_PID=""
    fi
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
    local mpd_playlists_dir="${USER_HOME}/Music/playlists"
    local mpd_state_dir="${USER_HOME}/.local/state/mpd"
    local mpd_music_dir="${USER_HOME}/Music/music"

    log_info "Preparing MPD directories"
    mkdir -p "$mpd_config_dir" "$mpd_playlists_dir" "$mpd_state_dir" "$mpd_music_dir"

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
        "aria2.service"
        "mpd.service"
        "mpDris2.service"
        "wireplumber.service"
    )

    log_phase "Service Enablement"
    log_info "Enabling global services"
    local service
    for service in "${global_services[@]}"; do
        enable_service_if_present "system" "$service"
    done

    log_info "Disabling Wi-Fi power save"
    sudo mkdir -p /etc/NetworkManager/conf.d
    echo -e "[connection]\nwifi.powersave = 2" | sudo tee /etc/NetworkManager/conf.d/99-disable-wifi-powersave.conf > /dev/null
    if command -v iwctl >/dev/null 2>&1 || [[ -x /usr/lib/iwd/iwd ]]; then
        log_info "Configuring NetworkManager to use iwd Wi-Fi backend"
        printf '[device]\nwifi.backend=iwd\n' | sudo tee /etc/NetworkManager/conf.d/99-wifi-backend-iwd.conf > /dev/null
        # NetworkManager D-Bus-activates iwd on reboot; keep standalone iwd.service disabled to prevent boot races
        # Do not stop wpa_supplicant mid-install so active Wi-Fi stays up for remaining download steps
        sudo systemctl disable iwd.service 2>/dev/null || true
    fi
    if command -v nmcli >/dev/null 2>&1 && systemctl is-active --quiet NetworkManager 2>/dev/null; then
        sudo nmcli general reload conf || sudo systemctl reload NetworkManager || sudo systemctl restart NetworkManager || log_warn "Could not reload NetworkManager (expected in chroot)"
    else
        sudo systemctl restart NetworkManager || log_warn "Could not restart NetworkManager (expected in chroot)"
    fi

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
    require_command curl
    require_command jq
    require_command unzip
    require_command sha256sum

    mkdir -p "$MPV_DIR" "$MPV_DIR/fonts" "$SCRIPTS_DIR" "$SCRIPT_OPTS_DIR"

    log_phase "uosc + thumbfast"
    if [[ ! -s "$TMP_DIR/uosc_release.json" ]]; then
        log_info "Fetching latest uosc release metadata"
        download_file "https://api.github.com/repos/tomasklaen/uosc/releases/latest" "$TMP_DIR/uosc_release.json"
    fi
    local uosc_tag uosc_zip_url uosc_zip_sha uosc_conf_url uosc_conf_sha
    uosc_tag="$(jq -r '.tag_name // empty' "$TMP_DIR/uosc_release.json")"
    uosc_zip_url="$(jq -r '.assets[]? | select(.name == "uosc.zip") | .browser_download_url // empty' "$TMP_DIR/uosc_release.json")"
    uosc_zip_sha="$(jq -r '.assets[]? | select(.name == "uosc.zip") | .digest // empty' "$TMP_DIR/uosc_release.json")"
    uosc_conf_url="$(jq -r '.assets[]? | select(.name == "uosc.conf") | .browser_download_url // empty' "$TMP_DIR/uosc_release.json")"
    uosc_conf_sha="$(jq -r '.assets[]? | select(.name == "uosc.conf") | .digest // empty' "$TMP_DIR/uosc_release.json")"
    uosc_zip_sha="${uosc_zip_sha#sha256:}"
    uosc_conf_sha="${uosc_conf_sha#sha256:}"
    if [[ -z "$uosc_tag" || -z "$uosc_zip_url" ]]; then
        log_error "Failed to resolve latest uosc release assets from GitHub API."
        return 1
    fi
    if [[ "$uosc_zip_url" != https://github.com/tomasklaen/uosc/releases/download/* ]]; then
        log_error "Untrusted uosc.zip download URL: ${uosc_zip_url}"
        return 1
    fi
    if [[ ! "$uosc_zip_sha" =~ ^[0-9a-fA-F]{64}$ ]]; then
        log_error "Missing or invalid SHA-256 digest for uosc.zip."
        return 1
    fi

    log_info "Installing latest uosc ${uosc_tag}"
    if [[ ! -s "$TMP_DIR/uosc.zip" ]]; then
        download_file "$uosc_zip_url" "$TMP_DIR/uosc.zip"
    fi
    verify_sha256 "$TMP_DIR/uosc.zip" "$uosc_zip_sha" || return 1
    local uosc_stage="${TMP_DIR}/uosc_stage"
    mkdir -p "$uosc_stage"
    unzip -oq "$TMP_DIR/uosc.zip" -d "$uosc_stage"
    if [[ ! -f "$uosc_stage/scripts/uosc/main.lua" ]]; then
        log_error "uosc main.lua was not found in archive."
        return 1
    fi
    rm -f "$uosc_stage/scripts/uosc/bin/ziggy-darwin" "$uosc_stage/scripts/uosc/bin/ziggy-windows.exe"
    if [[ ! -x "$uosc_stage/scripts/uosc/bin/ziggy-linux" ]]; then
        log_error "uosc ziggy-linux binary missing or not executable."
        return 1
    fi

    if [[ -n "${OPEN_SUBTITLES_KEY:-}" && "${OPEN_SUBTITLES_KEY}" != "YOUR_API_KEY_HERE" ]]; then
        if [[ ! "$OPEN_SUBTITLES_KEY" =~ ^[A-Za-z0-9._-]+$ ]]; then
            log_error "Invalid characters in OPEN_SUBTITLES_KEY."
            return 1
        fi
        log_info "Applying OpenSubtitles key"
        sed -i -E "s|open_subtitles_api_key = .*|open_subtitles_api_key = '${OPEN_SUBTITLES_KEY}',|" "$uosc_stage/scripts/uosc/main.lua"
    fi

    # Stage inside $SCRIPTS_DIR and swap so removed files never linger and partial copies cannot break mpv.
    local uosc_new="${SCRIPTS_DIR}/.uosc.new.$$"
    local uosc_old="${SCRIPTS_DIR}/.uosc.old.$$"
    rm -rf "$uosc_new" "$uosc_old"
    if ! cp -a "$uosc_stage/scripts/uosc" "$uosc_new"; then
        rm -rf "$uosc_new"
        log_error "Failed to stage uosc into ${SCRIPTS_DIR}."
        return 1
    fi
    if [[ -e "$SCRIPTS_DIR/uosc" || -L "$SCRIPTS_DIR/uosc" ]]; then
        mv "$SCRIPTS_DIR/uosc" "$uosc_old"
    fi
    if ! mv "$uosc_new" "$SCRIPTS_DIR/uosc"; then
        rm -rf "$uosc_new"
        if [[ -e "$uosc_old" || -L "$uosc_old" ]]; then
            mv "$uosc_old" "$SCRIPTS_DIR/uosc" || true
        fi
        log_error "Failed to activate updated uosc directory."
        return 1
    fi
    rm -rf "$uosc_old"

    local font_file
    for font_file in "$uosc_stage"/fonts/*; do
        [[ -f "$font_file" ]] || continue
        mv -f "$font_file" "$MPV_DIR/fonts/$(basename "$font_file")"
    done

    if [[ -e "$SCRIPT_OPTS_DIR/uosc.conf" ]]; then
        log_info "Preserving existing uosc.conf"
    elif [[ -z "$uosc_conf_url" ]]; then
        log_error "uosc.conf asset missing from latest uosc release ${uosc_tag}."
        return 1
    elif [[ "$uosc_conf_url" != https://github.com/tomasklaen/uosc/releases/download/* ]]; then
        log_error "Untrusted uosc.conf download URL: ${uosc_conf_url}"
        return 1
    elif [[ ! "$uosc_conf_sha" =~ ^[0-9a-fA-F]{64}$ ]]; then
        log_error "Missing or invalid SHA-256 digest for uosc.conf."
        return 1
    else
        log_info "Installing uosc.conf (${uosc_tag})"
        if [[ ! -s "$TMP_DIR/uosc.conf" ]]; then
            download_file "$uosc_conf_url" "$TMP_DIR/uosc.conf"
        fi
        verify_sha256 "$TMP_DIR/uosc.conf" "$uosc_conf_sha" || return 1
        mv -f "$TMP_DIR/uosc.conf" "$SCRIPT_OPTS_DIR/uosc.conf"
    fi

    log_info "Installing pinned thumbfast (${THUMBFAST_COMMIT:0:12})"
    if [[ ! -s "$TMP_DIR/thumbfast.lua" ]]; then
        download_file "https://raw.githubusercontent.com/po5/thumbfast/${THUMBFAST_COMMIT}/thumbfast.lua" "$TMP_DIR/thumbfast.lua"
    fi
    verify_sha256 "$TMP_DIR/thumbfast.lua" "$THUMBFAST_LUA_SHA256" || return 1
    mv -f "$TMP_DIR/thumbfast.lua" "$SCRIPTS_DIR/thumbfast.lua"

    if [[ -e "$SCRIPT_OPTS_DIR/thumbfast.conf" ]]; then
        log_info "Preserving existing thumbfast.conf"
    else
        if [[ ! -s "$TMP_DIR/thumbfast.conf" ]]; then
            download_file "https://raw.githubusercontent.com/po5/thumbfast/${THUMBFAST_COMMIT}/thumbfast.conf" "$TMP_DIR/thumbfast.conf"
        fi
        verify_sha256 "$TMP_DIR/thumbfast.conf" "$THUMBFAST_CONF_SHA256" || return 1
        mv -f "$TMP_DIR/thumbfast.conf" "$SCRIPT_OPTS_DIR/thumbfast.conf"
    fi

    log_success "uosc + thumbfast install complete"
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

_yazi_plugins_ready() {
    local yazi_cfg="$1"
    local pkg_file="${yazi_cfg}/package.toml"
    [[ -r "$pkg_file" ]] || return 1
    local -a expected=()
    local line spec name
    while IFS= read -r line; do
        if [[ "$line" =~ ^[[:space:]]*use[[:space:]]*=[[:space:]]*\"([^\"]+)\" ]]; then
            spec="${BASH_REMATCH[1]}"
            if [[ "$spec" == *:* ]]; then
                name="${spec##*:}"
            else
                name="${spec##*/}"
            fi
            [[ -n "$name" ]] || continue
            [[ "$name" == *.yazi ]] || name="${name}.yazi"
            expected+=("$name")
        fi
    done < "$pkg_file"
    (( ${#expected[@]} > 0 )) || return 1
    for name in "${expected[@]}"; do
        [[ -d "${yazi_cfg}/plugins/${name}" ]] || return 1
    done
    return 0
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

    if _yazi_plugins_ready "$yazi_cfg"; then
        log_success "Yazi plugins already present at ${yazi_cfg}/plugins"
        return 0
    fi

    log_info "Installing Yazi plugins from package.toml"
    if GIT_TERMINAL_PROMPT=0 timeout 30 env HOME="$USER_HOME" YAZI_CONFIG_HOME="$yazi_cfg" ya pkg install; then
        log_success "Yazi plugins installed to ${yazi_cfg}/plugins"
    else
        log_warn "ya pkg install reported an error (offline?); run 'ya pkg install' once online."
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

    local tmp_dir archive_url archive_file prefetched_archive="${TMP_DIR}/ComixCursors-0.10.1.tar.bz2"
    tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/hyprvibe-comixcursors.XXXXXX")"
    archive_url="$COMIX_CURSORS_URL"
    archive_file="${tmp_dir}/ComixCursors-0.10.1.tar.bz2"

    if [[ -s "$prefetched_archive" ]]; then
        mv -f "$prefetched_archive" "$archive_file"
    else
        log_info "Downloading Comix Cursors 0.10.1 from GitLab Pages..."
        if ! curl -fsSL --retry 2 --connect-timeout 15 "$archive_url" -o "$archive_file"; then
            log_warn "Failed to download Comix Cursors (offline?); skipping."
            rm -rf "$tmp_dir"
            return 0
        fi
    fi

    if ! verify_sha256 "$archive_file" "$COMIX_CURSORS_SHA256"; then
        log_warn "Comix Cursors checksum verification failed; aborting install."
        rm -rf "$tmp_dir"
        return 1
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
    run_gsettings_batch \
        "org.gnome.desktop.interface" "color-scheme" "prefer-dark" \
        "org.gnome.desktop.default-applications.terminal" "exec" "foot" \
        "org.cinnamon.desktop.default-applications.terminal" "exec" "foot" \
        "org.mate.applications-terminal" "exec" "foot"

    log_success "GSettings done"
}

show_usage() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Modular miscellaneous system setup tasks. If no options are specified,
all tasks are run (--all).

Options:
  --all                   Run all miscellaneous setup tasks (default)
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
    local explicit_tasks=false

    while (( $# > 0 )); do
        case "$1" in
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

    mkdir -p "${USER_HOME}/Pictures/Screenshots" "${USER_HOME}/Pictures/Recordings"

    if [[ "$explicit_tasks" != "true" ]]; then
        run_all=true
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

    # Overlap independent HTTP downloads with initramfs/GRUB rebuilds only when run directly
    # (keeps sourced unit tests completely offline) and only when heavy foreground work will run.
    if (( HYPRVIBE_MISC_DIRECT == 1 )) && [[ "$run_plymouth" == "true" || "$run_grub" == "true" ]]; then
        start_misc_prefetch "$run_uosc" "$run_cursors"
    fi

    # Critical system tasks run before optional third-party downloads
    if [[ "$run_plymouth" == "true" ]]; then
        if [[ "$run_grub" == "true" ]]; then
            _DEFER_GRUB_MKCONFIG=1 run_logged "Plymouth & early KMS initramfs" setup_plymouth_glitch
        else
            run_logged "Plymouth & early KMS initramfs" setup_plymouth_glitch
        fi
    fi
    if [[ "$run_grub" == "true" ]]; then
        if (( HYPRVIBE_MISC_DIRECT == 1 )) && [[ "$run_plymouth" == "true" ]] && ! sudo -n true 2>/dev/null; then
            sudo -v || { log_error "Sudo authorization failed."; exit 1; }
        fi
        run_logged "GRUB monochrome theme" setup_grub_theme
    fi
    if [[ "$run_flatpak" == "true" ]]; then
        run_logged "Flatpak theme overrides" configure_flatpak_themes
    fi
    if [[ "$run_gsettings" == "true" ]]; then
        run_logged "GSettings defaults" configure_gsettings
    fi
    # Drain prefetched downloads before NetworkManager config reload/restart in enable_services
    wait_misc_prefetch
    if [[ "$run_services" == "true" ]]; then
        if (( HYPRVIBE_MISC_DIRECT == 1 )) && [[ "$run_plymouth" == "true" || "$run_grub" == "true" ]] && ! sudo -n true 2>/dev/null; then
            sudo -v || { log_error "Sudo authorization failed."; exit 1; }
        fi
        run_logged "System & user services" enable_services
    fi
    if [[ "$run_uosc" == "true" ]]; then
        if [[ "$run_all" == "true" ]]; then
            run_logged "uosc + thumbfast" install_uosc_stack || log_warn "uosc stack failed or rate-limited; continuing with remaining tasks"
        else
            run_logged "uosc + thumbfast" install_uosc_stack
        fi
    fi
    if [[ "$run_yazi" == "true" ]]; then
        run_logged "Yazi plugins" ensure_yazi_plugins
    fi
    if [[ "$run_cursors" == "true" ]]; then
        run_logged "Comix Cursors" install_comix_cursors
    fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    HYPRVIBE_MISC_DIRECT=1
    main "$@"
fi

#!/usr/bin/env bash

# HyprVibe Boot Setup Library (Root-privileged GRUB, Plymouth, and mkinitcpio helpers)
# Sourced by bin/miscellaneous.sh; expects common.sh (log_* helpers) and TMP_DIR.

MKINITCPIO_CONF="${MKINITCPIO_CONF:-/etc/mkinitcpio.conf}"
GRUB_DEFAULT_FILE="${GRUB_DEFAULT_FILE:-/etc/default/grub}"
BOOT_DIR="${BOOT_DIR:-/boot}"

if ! declare -F elevate_cmd >/dev/null 2>&1; then
    _HYPRVIBE_BOOT_LIB_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
    # shellcheck source=sys.sh
    [[ -r "${_HYPRVIBE_BOOT_LIB_DIR}/sys.sh" ]] && source "${_HYPRVIBE_BOOT_LIB_DIR}/sys.sh"
    unset _HYPRVIBE_BOOT_LIB_DIR
fi

detect_gpu_drivers() {
    local gpu_info=""
    if command -v lspci >/dev/null 2>&1; then
        gpu_info="$(lspci -nnk 2>/dev/null | grep -i -EA3 'VGA|3D|Display' || true)"
    fi

    local -A seen=()
    local -a drivers=()
    local mod
    local has_nvidia=0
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

    if [[ -n "$gpu_info" ]]; then
        if printf '%s\n' "$gpu_info" | grep -iqE "Kernel driver in use:\s*nvidia\b"; then
            has_nvidia=1
        elif printf '%s\n' "$gpu_info" | grep -iqE 'NVIDIA' && command -v pacman >/dev/null 2>&1; then
            local installed_pkgs=""
            installed_pkgs="$(pacman -Qq 2>/dev/null || true)"
            if grep -qE '^(nvidia|nvidia-dkms|nvidia-open|nvidia-open-dkms|nvidia-utils)$' <<< "$installed_pkgs"; then
                has_nvidia=1
            fi
        fi
    elif [[ -d "/sys/module/nvidia" ]]; then
        has_nvidia=1
    fi

    if (( has_nvidia == 1 )); then
        for mod in nvidia nvidia_modeset nvidia_uvm nvidia_drm; do
            if [[ -z "${seen[$mod]:-}" ]]; then
                seen["$mod"]=1
                drivers+=("$mod")
            fi
        done
    fi

    if (( ${#drivers[@]} > 0 )); then
        printf '%s\n' "${drivers[@]}"
        return 0
    fi
    return 1
}

configure_mkinitcpio_plymouth_and_kms() {
    [[ -f "$MKINITCPIO_CONF" ]] || return 0

    local -a gpu_mods=()
    mapfile -t gpu_mods < <(detect_gpu_drivers || true)

    local mods_csv="${gpu_mods[*]:-}"
    local tmp_mk
    tmp_mk="$(mktemp "${TMP_DIR}/mkinitcpio.conf.XXXXXX")"

    if [[ ! -f "${MKINITCPIO_CONF}.hyprvibe_bak" ]]; then
        elevate_cmd "$MKINITCPIO_CONF" cp -p "$MKINITCPIO_CONF" "${MKINITCPIO_CONF}.hyprvibe_bak" 2>/dev/null || true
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

    elevate_cmd "$MKINITCPIO_CONF" install -m 644 "$tmp_mk" "$MKINITCPIO_CONF"
}

_inject_quiet_splash_file() {
    local target="$1"
    [[ -f "$target" ]] || return 0

    local tmp_out
    tmp_out="$(mktemp "${TMP_DIR}/bootcfg.XXXXXX")"

    if [[ ! -f "${target}.hyprvibe_bak" ]]; then
        elevate_cmd "$target" cp -p "$target" "${target}.hyprvibe_bak" 2>/dev/null || true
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

    elevate_cmd "$target" install -m 644 "$tmp_out" "$target"
}

configure_bootloader_kernel_params() {
    # Only touch GRUB configs; leave systemd-boot, Limine, and all other bootloaders untouched.
    if [[ -f "$GRUB_DEFAULT_FILE" && -d "${BOOT_DIR}/grub" ]]; then
        log_info "Ensuring quiet splash in ${GRUB_DEFAULT_FILE}"
        _inject_quiet_splash_file "$GRUB_DEFAULT_FILE"
        if (( ${_DEFER_GRUB_MKCONFIG:-0} == 0 )) && command -v grub-mkconfig >/dev/null 2>&1; then
            elevate_cmd "${BOOT_DIR}/grub/grub.cfg" grub-mkconfig -o "${BOOT_DIR}/grub/grub.cfg" >/dev/null 2>&1 || true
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

    local _boot_repo_root
    _boot_repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
    local grub_local_dir="${_boot_repo_root}/grub-theme/hyprvibe"
    local grub_sys_dir="${GRUB_SYS_THEME_DIR:-/usr/share/grub/themes/hyprvibe}"
    local grub_theme_txt="${grub_sys_dir}/theme.txt"

    if [[ ! -f "${grub_local_dir}/theme.txt" ]]; then
        log_info "No bundled HyprVibe GRUB theme found at ${grub_local_dir}; leaving current GRUB theme untouched."
        return 0
    fi

    # Install HyprVibe GRUB theme alongside any existing distro themes (never delete cachyos/starfield)
    log_info "Installing HyprVibe monochrome GRUB theme to ${grub_sys_dir} (preserving existing themes)"
    elevate_cmd "$grub_sys_dir" mkdir -p "$grub_sys_dir"
    if command -v rsync >/dev/null 2>&1; then
        elevate_cmd "$grub_sys_dir" rsync -r -t --delete --no-links \
            --chown=root:root --chmod=D755,F644 \
            "${grub_local_dir}/" "${grub_sys_dir}/"
    else
        elevate_cmd "$grub_sys_dir" cp -r --no-preserve=ownership "${grub_local_dir}/." "${grub_sys_dir}/"
        elevate_cmd "$grub_sys_dir" chown -R root:root "$grub_sys_dir" 2>/dev/null || true
    fi

    if [[ ! -f "${GRUB_DEFAULT_FILE}.hyprvibe_bak" ]]; then
        elevate_cmd "$GRUB_DEFAULT_FILE" cp -p "$GRUB_DEFAULT_FILE" "${GRUB_DEFAULT_FILE}.hyprvibe_bak" 2>/dev/null || true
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

    elevate_cmd "$GRUB_DEFAULT_FILE" install -m 644 "$tmp_grub" "$GRUB_DEFAULT_FILE"

    # Remove legacy 01_hyprvibe_silent hook if previously installed (upstream GRUB prints boot stdout
    # via hardcoded GRUB_TERM_COLOR_STANDARD, so color_normal=black/black only hides the C shell).
    local grub_d_dir="${GRUB_D_DIR:-/etc/grub.d}"
    if [[ -e "${grub_d_dir}/01_hyprvibe_silent" ]]; then
        elevate_cmd "${grub_d_dir}/01_hyprvibe_silent" rm -f "${grub_d_dir}/01_hyprvibe_silent"
    fi

    if command -v grub-mkconfig >/dev/null 2>&1; then
        log_info "Regenerating ${BOOT_DIR}/grub/grub.cfg..."
        elevate_cmd "${BOOT_DIR}/grub/grub.cfg" grub-mkconfig -o "${BOOT_DIR}/grub/grub.cfg" >/dev/null 2>&1 || log_warn "grub-mkconfig reported a warning."
    fi
    log_success "HyprVibe monochrome GRUB theme activated."
}

setup_plymouth_glitch() {
    log_phase "Plymouth & Early KMS Setup"

    local _boot_repo_root
    _boot_repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
    local plymouth_local_dir="${_boot_repo_root}/plymouth-theme/glitch"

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

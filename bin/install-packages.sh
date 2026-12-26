#!/usr/bin/env bash

set -euE -o pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
COMMON_LIB="${SCRIPT_DIR}/lib/common.sh"

if [[ ! -r "$COMMON_LIB" ]]; then
    echo "Error: Missing common helper library: $COMMON_LIB" >&2
    exit 1
fi

# shellcheck disable=SC1090
source "$COMMON_LIB"

PACKAGES_DIR="${ROOT_DIR}/packages"
PACMAN_LIST=""
YAY_LIST=""
PACKAGE_PROFILE=""
MIN_ATTEMPTS=3
PACMAN_SYSUPGRADE_DONE=0

YAY_INSTALL_FLAGS=(
    --needed
    --sudoloop
    --useask
    --answerclean None
    --answerdiff None
    --answeredit None
    --answerupgrade None
    --noremovemake
)

run_with_tty_stdin() {
    if { : </dev/tty; } 2>/dev/null; then
        "$@" </dev/tty
    else
        "$@"
    fi
}

detect_package_profile() {
    local os_release_file="${OS_RELEASE_FILE:-/etc/os-release}"
    if [[ ! -f "$os_release_file" ]]; then
        log_error "${os_release_file} not found. HyprVibe requires Arch Linux or CachyOS."
        return 1
    fi

    local os_id="" os_id_like=""
    os_id="$(grep -E '^ID=' "$os_release_file" | cut -d= -f2 | tr -d '"' || true)"
    os_id_like="$(grep -E '^ID_LIKE=' "$os_release_file" | cut -d= -f2 | tr -d '"' || true)"

    if [[ "$os_id" == "cachyos" || "$os_id_like" == *"cachyos"* ]]; then
        PACKAGE_PROFILE="cachyos"
        return 0
    elif [[ "$os_id" == "arch" || "$os_id_like" == *"arch"* ]]; then
        PACKAGE_PROFILE="arch"
        return 0
    fi

    log_error "Unsupported distribution (${os_id:-unknown}). HyprVibe supports Arch Linux and CachyOS."
    return 1
}

is_cachyos_only_pkg() {
    local pkg="$1"
    case "$pkg" in
        cachyos-*|linux-cachyos|linux-cachyos-*|chwd|grub-hook)
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

ensure_arch_pacman_repos() {
    local pacman_conf="${PACMAN_CONF_FILE:-/etc/pacman.conf}"
    [[ -r "$pacman_conf" ]] || return 0

    local changed=0
    if grep -qE '^[[:space:]]*#Color\b' "$pacman_conf"; then
        sudo sed -i 's/^[[:space:]]*#Color\b/Color/' "$pacman_conf" 2>/dev/null && changed=1 || true
    fi
    if grep -qE '^[[:space:]]*#ParallelDownloads' "$pacman_conf"; then
        sudo sed -i 's/^[[:space:]]*#ParallelDownloads.*/ParallelDownloads = 10/' "$pacman_conf" 2>/dev/null && changed=1 || true
    fi
    # Enable [multilib] on vanilla Arch only in full profile (32-bit/Steam libraries)
    if [[ "$PACKAGE_PROFILE" == "arch" && "${HYPRVIBE_PROFILE:-full}" == "full" ]] && ! grep -qE '^[[:space:]]*\[multilib\]' "$pacman_conf"; then
        if grep -qE '^[[:space:]]*#\[multilib\]' "$pacman_conf"; then
            log_info "Enabling [multilib] repository in ${pacman_conf} for 32-bit/gaming packages"
            sudo sed -i '/^[[:space:]]*#\[multilib\]/,/^[[:space:]]*#Include = \/etc\/pacman\.d\/mirrorlist/ s/^[[:space:]]*#//' "$pacman_conf" 2>/dev/null && changed=1 || true
        fi
    fi
    if (( changed == 1 )); then
        log_success "Optimized ${pacman_conf} (Color, ParallelDownloads, multilib)"
    fi
}

route_non_repo_packages_to_aur() {
    # Query enabled pacman sync repos once; any non-CachyOS package absent from pacman repos
    # (e.g. CachyOS-prebuilt AUR packages on vanilla Arch: edid-decode, mpdris2-git, protonplus,
    # qogir-icon-theme, modprobed-db) is seamlessly routed to YAY_PKGS instead of failing pacman -S.
    local -A repo_pkgs=()
    local rpkg=""
    while IFS= read -r rpkg; do
        [[ -n "$rpkg" ]] && repo_pkgs["$rpkg"]=1
    done < <(pacman -Slq 2>/dev/null || true)

    # If sync DB is empty (e.g. sandbox/offline unit test), keep static lists unchanged
    if (( ${#repo_pkgs[@]} == 0 )); then
        return 0
    fi

    local -A seen_yay=()
    local yp
    for yp in "${YAY_PKGS[@]}"; do
        seen_yay["$yp"]=1
    done

    local -a kept_pacman=()
    local -a routed_aur=()
    local pkg
    for pkg in "${PACMAN_PKGS[@]}"; do
        if [[ -n "${repo_pkgs[$pkg]+x}" ]]; then
            kept_pacman+=("$pkg")
        elif [[ "$pkg" == "yay" ]]; then
            # Bootstrapped directly from AUR by bootstrap_yay_once
            continue
        elif is_cachyos_only_pkg "$pkg"; then
            continue
        else
            if [[ -z "${seen_yay[$pkg]+x}" ]]; then
                seen_yay["$pkg"]=1
                YAY_PKGS+=("$pkg")
                routed_aur+=("$pkg")
            fi
        fi
    done

    PACMAN_PKGS=("${kept_pacman[@]}")
    if (( ${#routed_aur[@]} > 0 )); then
        log_info "Routed ${#routed_aur[@]} non-repo package(s) to AUR (yay): ${routed_aur[*]}"
    fi
}

set_package_files() {
    if [[ "${HYPRVIBE_PROFILE:-full}" == "minimal" ]]; then
        PACMAN_LIST="${PACKAGES_DIR}/minimal-pacman.txt"
        YAY_LIST="${PACKAGES_DIR}/minimal-yay.txt"
    else
        PACMAN_LIST="${PACKAGES_DIR}/pacman.txt"
        YAY_LIST="${PACKAGES_DIR}/yay.txt"
    fi
}

trim() {
    local value="$1"
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    printf '%s' "$value"
}

require_file() {
    local file_path="$1"
    if [[ ! -f "$file_path" ]]; then
        log_error "Missing file: $file_path"
        exit 1
    fi
}

load_packages() {
    local file_path="$1"
    local -n out_array="$2"
    out_array=()

    while IFS= read -r raw_line || [[ -n "$raw_line" ]]; do
        local line
        line="${raw_line%%#*}"
        line="$(trim "$line")"
        if [[ -n "$line" ]]; then
            out_array+=("$line")
        fi
    done < "$file_path"
}

CPUINFO_FILE="${CPUINFO_FILE:-/proc/cpuinfo}"
SYSFS_POWER_SUPPLY_DIR="${SYSFS_POWER_SUPPLY_DIR:-/sys/class/power_supply}"
SYSFS_BACKLIGHT_DIR="${SYSFS_BACKLIGHT_DIR:-/sys/class/backlight}"
BOOT_DIR="${BOOT_DIR:-/boot}"

detect_cpu_vendor() {
    local vendor
    vendor="$(grep -m1 "vendor_id" "$CPUINFO_FILE" 2>/dev/null | cut -d: -f2 | tr -d '[:space:]' || true)"

    if [[ "$vendor" == "GenuineIntel" ]]; then
        printf '%s\n' "intel"
        return 0
    elif [[ "$vendor" == "AuthenticAMD" ]]; then
        printf '%s\n' "amd"
        return 0
    fi

    printf '%s\n' "unknown"
    return 1
}

detect_gpu_vendors_list() {
    local lspci_out="" vendors=()
    if command -v lspci >/dev/null 2>&1; then
        lspci_out="$(lspci -nn 2>/dev/null | grep -iE 'VGA|3D|Display' || true)"
    fi

    if [[ -n "$lspci_out" ]]; then
        [[ "$lspci_out" == *"[1002:"* ]] && vendors+=("amd")
        [[ "$lspci_out" == *"[8086:"* ]] && vendors+=("intel")
        [[ "$lspci_out" == *"[10de:"* ]] && vendors+=("nvidia")
    else
        [[ -d /sys/module/amdgpu ]] && vendors+=("amd")
        [[ -d /sys/module/i915 || -d /sys/module/xe ]] && vendors+=("intel")
        [[ -d /sys/module/nvidia || -d /sys/module/nouveau ]] && vendors+=("nvidia")
    fi

    if (( ${#vendors[@]} > 0 )); then
        printf '%s\n' "${vendors[@]}"
    fi
}

is_laptop_chassis() {
    local entry
    if [[ -d "$SYSFS_POWER_SUPPLY_DIR" ]]; then
        shopt -s nullglob
        for entry in "${SYSFS_POWER_SUPPLY_DIR}"/BAT* "${SYSFS_POWER_SUPPLY_DIR}"/CMB*; do
            if [[ -d "$entry" ]]; then
                shopt -u nullglob
                return 0
            fi
        done
        shopt -u nullglob
    fi
    if [[ -d "$SYSFS_BACKLIGHT_DIR" ]] && [[ -n "$(ls -A "$SYSFS_BACKLIGHT_DIR" 2>/dev/null || true)" ]]; then
        return 0
    fi
    return 1
}

detect_bootloader_kind() {
    if [[ -d "${BOOT_DIR}/grub" ]]; then
        echo "grub"
    elif [[ -d "${BOOT_DIR}/loader/entries" || -d "${BOOT_DIR}/efi/loader/entries" ]]; then
        echo "systemd-boot"
    elif [[ -d "${BOOT_DIR}/limine" || -f "${BOOT_DIR}/limine.conf" || -f "${BOOT_DIR}/limine/limine.conf" ]]; then
        echo "limine"
    else
        echo "unknown"
    fi
}

filter_packages_for_hardware() {
    local cpu_vendor
    cpu_vendor="$(detect_cpu_vendor || true)"

    local -a gpu_vendors=()
    mapfile -t gpu_vendors < <(detect_gpu_vendors_list)
    local has_amd=0 has_intel=0 has_nvidia=0 gv
    for gv in "${gpu_vendors[@]}"; do
        case "$gv" in
            amd) has_amd=1 ;;
            intel) has_intel=1 ;;
            nvidia) has_nvidia=1 ;;
        esac
    done

    local is_laptop=0
    is_laptop_chassis && is_laptop=1

    local bootloader
    bootloader="$(detect_bootloader_kind)"

    log_phase "Hardware Package Filtering"
    log_info "CPU=${cpu_vendor} | GPUs=${gpu_vendors[*]:-unknown} | Chassis=$([[ $is_laptop -eq 1 ]] && echo laptop || echo desktop) | Boot=${bootloader}"

    local -A drop_pkg=()
    # Avoid conflicting notification/polkit/plymouth agents (quickshell provides native Polkit)
    drop_pkg["mako"]=1
    drop_pkg["polkit-gnome"]=1
    drop_pkg["polkit-kde-agent"]=1
    drop_pkg["cachyos-plymouth-theme"]=1

    # On vanilla Arch Linux, drop strictly CachyOS-exclusive packages up front
    if [[ "${PACKAGE_PROFILE:-}" == "arch" ]]; then
        local cpkg
        for cpkg in "${PACMAN_PKGS[@]}"; do
            if is_cachyos_only_pkg "$cpkg"; then
                drop_pkg["$cpkg"]=1
            fi
        done
    fi

    # Also honor shared curated packages/exclude.txt
    if [[ -f "${PACKAGES_DIR}/exclude.txt" ]]; then
        local _ex_line
        while IFS= read -r _ex_line; do
            _ex_line="${_ex_line%%#*}"
            _ex_line="${_ex_line//[[:space:]]/}"
            [[ -n "$_ex_line" ]] && drop_pkg["$_ex_line"]=1
        done < "${PACKAGES_DIR}/exclude.txt"
    fi

    # Filter YAY_PKGS against packages/exclude.txt as well
    if (( ${#YAY_PKGS[@]} > 0 )); then
        local -a clean_yay=()
        local _yp
        for _yp in "${YAY_PKGS[@]}"; do
            [[ -n "${drop_pkg[$_yp]:-}" ]] && continue
            clean_yay+=("$_yp")
        done
        YAY_PKGS=("${clean_yay[@]}")
    fi

    # Drop unneeded grub packages on systemd-boot or limine hosts, and drop bootloader/plymouth in minimal
    if [[ "$bootloader" == "systemd-boot" || "$bootloader" == "limine" || "${HYPRVIBE_PROFILE:-full}" == "minimal" ]]; then
        drop_pkg["grub"]=1
        drop_pkg["grub-hook"]=1
        drop_pkg["cachyos-grub-theme"]=1
    fi
    if [[ "${HYPRVIBE_PROFILE:-full}" == "minimal" ]]; then
        drop_pkg["plymouth"]=1
    fi

    # Drop laptop-only utilities on desktops
    if (( is_laptop == 0 )); then
        drop_pkg["brightnessctl"]=1
        drop_pkg["iio-sensor-proxy"]=1
    fi

    # GPU driver adaptation when GPUs were positively identified
    if (( ${#gpu_vendors[@]} > 0 )); then
        if (( has_amd == 0 )); then
            drop_pkg["vulkan-radeon"]=1
            drop_pkg["lib32-vulkan-radeon"]=1
            drop_pkg["xf86-video-amdgpu"]=1
            drop_pkg["xf86-video-ati"]=1
        fi
        if (( has_intel == 0 )); then
            drop_pkg["vulkan-intel"]=1
            drop_pkg["intel-media-driver"]=1
            drop_pkg["intel-gmmlib"]=1
            drop_pkg["libva-intel-driver"]=1
        fi
        if (( has_nvidia == 0 )); then
            drop_pkg["xf86-video-nouveau"]=1
            drop_pkg["vulkan-nouveau"]=1
            drop_pkg["nvidia-utils"]=1
            drop_pkg["lib32-nvidia-utils"]=1
        else
            drop_pkg["xf86-video-nouveau"]=1
            drop_pkg["vulkan-nouveau"]=1
        fi
    fi

    # CPU microcode & Ryzen-only kernel modules
    if [[ "$cpu_vendor" == "intel" ]]; then
        drop_pkg["amd-ucode"]=1
        local -a filtered_yay=()
        local ypkg
        for ypkg in "${YAY_PKGS[@]}"; do
            [[ "$ypkg" == "ryzen_smu-dkms-git" ]] && continue
            filtered_yay+=("$ypkg")
        done
        YAY_PKGS=("${filtered_yay[@]}")
    elif [[ "$cpu_vendor" == "amd" ]]; then
        drop_pkg["intel-ucode"]=1
    fi

    local -a core_required=(inotify-tools iw zenity v4l-utils fd)
    if [[ -f "${PACKAGES_DIR}/required.txt" ]]; then
        local _req_line
        while IFS= read -r _req_line; do
            _req_line="${_req_line%%#*}"
            _req_line="${_req_line//[[:space:]]/}"
            [[ -n "$_req_line" ]] && core_required+=("$_req_line")
        done < "${PACKAGES_DIR}/required.txt"
    fi
    local -a filtered_pacman=()
    local -A seen_pac=()
    local pkg

    for pkg in "${PACMAN_PKGS[@]}"; do
        if [[ "$cpu_vendor" == "intel" && "$pkg" == "amd-ucode" ]]; then
            pkg="intel-ucode"
        elif [[ "$cpu_vendor" == "amd" && "$pkg" == "intel-ucode" ]]; then
            pkg="amd-ucode"
        fi
        [[ -n "${drop_pkg[$pkg]:-}" ]] && continue
        [[ -n "${seen_pac[$pkg]:-}" ]] && continue
        seen_pac["$pkg"]=1
        filtered_pacman+=("$pkg")
    done

    for pkg in "${core_required[@]}"; do
        if [[ -z "${seen_pac[$pkg]:-}" ]]; then
            seen_pac["$pkg"]=1
            filtered_pacman+=("$pkg")
        fi
    done

    local -a hw_injected=()
    if [[ "$cpu_vendor" == "intel" ]]; then
        hw_injected+=(intel-ucode)
    elif [[ "$cpu_vendor" == "amd" ]]; then
        hw_injected+=(amd-ucode)
    fi

    if (( has_amd == 1 )); then
        hw_injected+=(mesa vulkan-radeon)
        [[ "${HYPRVIBE_PROFILE:-full}" == "full" ]] && hw_injected+=(lib32-mesa lib32-vulkan-radeon)
    fi
    if (( has_intel == 1 )); then
        hw_injected+=(mesa vulkan-intel intel-media-driver libva-intel-driver)
        [[ "${HYPRVIBE_PROFILE:-full}" == "full" ]] && hw_injected+=(lib32-mesa lib32-vulkan-intel)
    fi
    if (( has_nvidia == 1 )); then
        # Avoid conflicting with an already-installed nvidia/nvidia-open/cachyos kernel module
        if ! pacman -Qq 2>/dev/null | grep -qE '^(nvidia|nvidia-dkms|nvidia-open|nvidia-open-dkms|linux-.*-nvidia.*)$'; then
            hw_injected+=(nvidia-open-dkms)
        fi
        hw_injected+=(nvidia-utils egl-wayland)
        [[ "${HYPRVIBE_PROFILE:-full}" == "full" ]] && hw_injected+=(lib32-nvidia-utils)
    fi

    for pkg in "${hw_injected[@]}"; do
        [[ -n "${drop_pkg[$pkg]:-}" ]] && continue
        if [[ -z "${seen_pac[$pkg]:-}" ]]; then
            seen_pac["$pkg"]=1
            filtered_pacman+=("$pkg")
        fi
    done

    PACMAN_PKGS=("${filtered_pacman[@]}")
}

declare -A INSTALLED_PKG_MAP=()
INSTALLED_CACHE_VALID=0

refresh_installed_pkg_cache() {
    INSTALLED_PKG_MAP=()

    local installed_pkg=""
    while IFS= read -r installed_pkg; do
        if [[ -n "$installed_pkg" ]]; then
            INSTALLED_PKG_MAP["$installed_pkg"]=1
        fi
    done < <(pacman -Qq)

    INSTALLED_CACHE_VALID=1
}

invalidate_installed_pkg_cache() {
    INSTALLED_CACHE_VALID=0
}

ensure_installed_pkg_cache() {
    if (( INSTALLED_CACHE_VALID == 0 )); then
        refresh_installed_pkg_cache
    fi
}

missing_packages() {
    local -n all_pkgs="$1"
    local -n missing_out="$2"
    missing_out=()

    ensure_installed_pkg_cache

    local pkg
    for pkg in "${all_pkgs[@]}"; do
        if [[ -z "${INSTALLED_PKG_MAP[$pkg]+x}" ]]; then
            missing_out+=("$pkg")
        fi
    done
}

missing_packages_with_providers() {
    local -n all_pkgs="$1"
    local -n missing_out="$2"
    missing_out=()

    ensure_installed_pkg_cache

    local candidates=()
    local pkg
    for pkg in "${all_pkgs[@]}"; do
        if [[ -z "${INSTALLED_PKG_MAP[$pkg]+x}" ]]; then
            candidates+=("$pkg")
        fi
    done

    if (( ${#candidates[@]} == 0 )); then
        return 0
    fi

    local unresolved=()
    mapfile -t unresolved < <(pacman -T "${candidates[@]}" 2>/dev/null || true)

    for pkg in "${unresolved[@]}"; do
        if [[ -n "$pkg" ]]; then
            missing_out+=("$pkg")
        fi
    done
}

should_run_mirror_ranking() {
    if [[ "${PACKAGE_PROFILE:-}" == "arch" ]] && ! command -v rate-mirrors >/dev/null 2>&1; then
        log_info "Vanilla Arch detected; using configured Arch mirrorlist."
        return 1
    fi
    if [[ "${HYPRVIBE_AUTO_YES:-false}" == "true" ]]; then
        return 0
    fi
    ui_gum_confirm "Run mirror ranking now?" true
}

should_run_post_pacman_recheck() {
    if [[ "${HYPRVIBE_AUTO_YES:-false}" == "true" ]]; then
        return 0
    fi
    ui_gum_confirm "Run post-pacman missing-package recheck pass?" true
}

should_run_slow_fallback() {
    local manager_name="$1"
    if [[ "${HYPRVIBE_AUTO_YES:-false}" == "true" ]]; then
        return 0
    fi
    ui_gum_confirm "Bulk ${manager_name} install failed. Run slower package-by-package fallback?" false
}

bootstrap_yay_once() {
    if command -v yay >/dev/null 2>&1; then
        return 0
    fi

    local -a pac_yes=()
    local -a mk_yes=()
    if [[ "${HYPRVIBE_AUTO_YES:-false}" == "true" ]]; then
        pac_yes=(--noconfirm)
        mk_yes=(--noconfirm)
    fi

    log_info "yay not found. Installing from AUR git repository"
    run_with_tty_stdin sudo pacman -S --needed "${pac_yes[@]}" base-devel git || return 1

    local tmp_dir
    tmp_dir="$(mktemp -d)" || return 1

    if ! git clone --depth 1 https://aur.archlinux.org/yay.git "$tmp_dir/yay"; then
        rm -rf "$tmp_dir"
        return 1
    fi

    pushd "$tmp_dir/yay" >/dev/null || {
        rm -rf "$tmp_dir"
        return 1
    }

    if ! run_with_tty_stdin makepkg -si "${mk_yes[@]}"; then
        popd >/dev/null
        rm -rf "$tmp_dir"
        return 1
    fi

    popd >/dev/null
    rm -rf "$tmp_dir"

    command -v yay >/dev/null 2>&1
}

bootstrap_yay_verify() {
    command -v yay >/dev/null 2>&1
}

setup_mirror_ranking_once() {
    local -a pac_yes=()
    [[ "${HYPRVIBE_AUTO_YES:-false}" == "true" ]] && pac_yes=(--noconfirm)

    if [[ "${PACKAGE_PROFILE:-}" == "cachyos" ]]; then
        if ! command -v cachyos-rate-mirrors >/dev/null 2>&1; then
            log_info "cachyos-rate-mirrors not found. Installing it first"
            run_with_tty_stdin sudo pacman -S --needed "${pac_yes[@]}" cachyos-rate-mirrors || return 1
        fi

        log_info "Running cachyos-rate-mirrors for CachyOS mirrorlists"
        sudo cachyos-rate-mirrors
        log_success "cachyos-rate-mirrors completed"
        return 0
    fi

    if command -v rate-mirrors >/dev/null 2>&1; then
        log_info "Ranking Arch Linux mirrors via rate-mirrors"
        local tmp_ml
        tmp_ml="$(mktemp)" || return 1
        if rate-mirrors --allow-root --protocol https arch > "$tmp_ml" 2>/dev/null && [[ -s "$tmp_ml" ]]; then
            sudo cp "$tmp_ml" /etc/pacman.d/mirrorlist
            log_success "Updated /etc/pacman.d/mirrorlist"
        else
            log_warn "rate-mirrors failed; keeping existing /etc/pacman.d/mirrorlist"
        fi
        rm -f "$tmp_ml"
    else
        log_info "Keeping existing Arch Linux mirrorlist"
    fi
    return 0
}

verify_mirror_ranking_setup() {
    if [[ "${PACKAGE_PROFILE:-}" == "cachyos" ]]; then
        command -v cachyos-rate-mirrors >/dev/null 2>&1
        return $?
    fi
    [[ -s /etc/pacman.d/mirrorlist ]]
}

PACMAN_PKGS=()
YAY_PKGS=()

sync_and_upgrade_system_once() {
    if (( PACMAN_SYSUPGRADE_DONE == 1 )); then
        return 0
    fi

    local -a pac_yes=()
    [[ "${HYPRVIBE_AUTO_YES:-false}" == "true" ]] && pac_yes=(--noconfirm)

    log_phase "System Sync"
    log_info "Syncing package databases and upgrading system packages first"
    log_info "This prevents dependency breakage during large package installs"
    run_with_tty_stdin sudo pacman -Syu "${pac_yes[@]}" || return 1
    invalidate_installed_pkg_cache

    PACMAN_SYSUPGRADE_DONE=1
    return 0
}

install_pacman_with_fallback() {
    local -a targets=("$@")
    local -a failed=()
    local -a pac_yes=()
    [[ "${HYPRVIBE_AUTO_YES:-false}" == "true" ]] && pac_yes=(--noconfirm)
    local pkg

    if (( ${#targets[@]} == 0 )); then
        return 0
    fi

    if run_with_tty_stdin sudo pacman -S --needed --ask=4 "${pac_yes[@]}" "${targets[@]}"; then
        invalidate_installed_pkg_cache
        return 0
    fi

    invalidate_installed_pkg_cache

    if ! should_run_slow_fallback "pacman"; then
        log_warn "Skipping package-by-package pacman fallback"
        return 1
    fi

    log_warn "Bulk pacman transaction failed; retrying package-by-package"

    for pkg in "${targets[@]}"; do
        if pacman -Q "$pkg" >/dev/null 2>&1; then
            continue
        fi

        log_info "Installing pacman package: ${pkg}"
        if ! run_with_tty_stdin sudo pacman -S --needed --ask=4 "${pac_yes[@]}" "$pkg"; then
            failed+=("$pkg")
        fi
    done

    if (( ${#failed[@]} > 0 )); then
        invalidate_installed_pkg_cache
        log_error "Pacman packages still failing: ${failed[*]}"
        return 1
    fi

    invalidate_installed_pkg_cache

    return 0
}

install_yay_with_fallback() {
    local -a targets=("$@")
    local -a failed=()
    local -a yay_flags=("${YAY_INSTALL_FLAGS[@]}")
    [[ "${HYPRVIBE_AUTO_YES:-false}" == "true" ]] && yay_flags+=(--noconfirm)
    local pkg
    local unresolved

    if (( ${#targets[@]} == 0 )); then
        return 0
    fi

    if run_with_tty_stdin yay -S "${yay_flags[@]}" "${targets[@]}"; then
        invalidate_installed_pkg_cache
        return 0
    fi

    invalidate_installed_pkg_cache

    if ! should_run_slow_fallback "yay"; then
        log_warn "Skipping package-by-package yay fallback"
        return 1
    fi

    log_warn "Bulk yay transaction failed; retrying package-by-package"

    for pkg in "${targets[@]}"; do
        unresolved="$(pacman -T "$pkg" 2>/dev/null || true)"
        if [[ -z "$unresolved" ]]; then
            continue
        fi

        log_info "Installing yay package: ${pkg}"
        if ! run_with_tty_stdin yay -S "${yay_flags[@]}" "$pkg"; then
            failed+=("$pkg")
        fi
    done

    if (( ${#failed[@]} > 0 )); then
        invalidate_installed_pkg_cache
        log_error "Yay packages still failing: ${failed[*]}"
        return 1
    fi

    invalidate_installed_pkg_cache

    return 0
}

install_pacman_once() {
    if (( ${#PACMAN_PKGS[@]} == 0 )); then
        return 0
    fi

    local missing=()
    missing_packages PACMAN_PKGS missing

    if (( ${#missing[@]} == 0 )); then
        log_success "All pacman packages are already installed; skipping pacman install"
        return 0
    fi

    sync_and_upgrade_system_once || return 1

    log_info "Installing ${#missing[@]} missing pacman package(s)"
    install_pacman_with_fallback "${missing[@]}"
}

verify_pacman_install() {
    local missing=()
    missing_packages PACMAN_PKGS missing

    if (( ${#missing[@]} > 0 )); then
        log_error "Missing pacman packages: ${missing[*]}"
        return 1
    fi

    return 0
}

install_yay_packages_once() {
    if (( ${#YAY_PKGS[@]} == 0 )); then
        return 0
    fi

    local missing=()
    missing_packages_with_providers YAY_PKGS missing

    if (( ${#missing[@]} == 0 )); then
        log_success "All yay packages are already installed; skipping yay install"
        return 0
    fi

    log_info "Installing ${#missing[@]} missing yay package(s)"
    install_yay_with_fallback "${missing[@]}"
}

verify_yay_install() {
    local missing=()
    missing_packages_with_providers YAY_PKGS missing

    if (( ${#missing[@]} > 0 )); then
        log_error "Missing yay packages: ${missing[*]}"
        return 1
    fi

    return 0
}

main() {
    setup_colors

    if [[ "${EUID}" -eq 0 ]]; then
        log_error "Please run this script as a normal user with sudo privileges, not as root."
        exit 1
    fi

    detect_package_profile || exit 1
    set_package_files || exit 1
    log_phase "Package Profile"
    log_info "Using package profile: ${PACKAGE_PROFILE}"

    ensure_arch_pacman_repos

    require_file "$PACMAN_LIST"
    require_file "$YAY_LIST"
    load_packages "$PACMAN_LIST" PACMAN_PKGS
    load_packages "$YAY_LIST" YAY_PKGS
    filter_packages_for_hardware

    if should_run_mirror_ranking; then
        run_with_retries "Mirror ranking" setup_mirror_ranking_once verify_mirror_ranking_setup || exit 1
    else
        log_warn "Skipping mirror ranking"
    fi

    sync_and_upgrade_system_once || exit 1
    route_non_repo_packages_to_aur

    run_with_retries "Install pacman packages" install_pacman_once verify_pacman_install || exit 1

    if should_run_post_pacman_recheck; then
        run_with_retries "Post-pacman missing package pass" install_pacman_once verify_pacman_install || exit 1
    else
        log_warn "Skipping post-pacman missing-package recheck by user choice"
    fi

    run_with_retries "Install yay helper" bootstrap_yay_once bootstrap_yay_verify || exit 1
    run_with_retries "Install yay packages" install_yay_packages_once verify_yay_install || exit 1

    log_phase "Package Installer Summary"
    log_success "All package installation steps completed successfully."
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
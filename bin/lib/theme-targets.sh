#!/usr/bin/env bash

# HyprVibe Theme Runtime Reloaders
# Handles imperative desktop/IPC process reloads after theme_compile.py writes target files.
# Sourced by bin/hyprvibe-theme (and unit tests); expects sys.sh and theme-engine.sh.

_restart_gtk_portal() {
    if (( ${IS_SANDBOX_HOME:-0} == 0 )) && command -v systemctl >/dev/null 2>&1; then
        if systemctl --user is-active --quiet xdg-desktop-portal-gtk.service 2>/dev/null; then
            systemctl --user restart --no-block xdg-desktop-portal-gtk.service >/dev/null 2>&1 || true
        fi
    fi
}

apply_gtk_and_cursor_runtime() {
    local color_scheme="$1" gtk_theme_name="$2" gtk_font_spec="$3"
    local icon_theme="$4" cursor_theme="$5" cursor_size="$6"

    if declare -F run_gsettings_batch >/dev/null 2>&1; then
        run_gsettings_batch \
            "org.gnome.desktop.interface" "color-scheme" "$color_scheme" \
            "org.gnome.desktop.interface" "gtk-theme" "$gtk_theme_name" \
            "org.gnome.desktop.interface" "font-name" "$gtk_font_spec" \
            "org.gnome.desktop.interface" "icon-theme" "$icon_theme" \
            "org.gnome.desktop.interface" "cursor-theme" "$cursor_theme" \
            "org.gnome.desktop.interface" "cursor-size" "$cursor_size"
    fi

    if command -v hyprctl >/dev/null 2>&1 && pgrep -x Hyprland >/dev/null 2>&1; then
        hyprctl setcursor "$cursor_theme" "$cursor_size" >/dev/null 2>&1 || true
    fi
}

_dunst_matching_pids() {
    local target_home="${USER_HOME:-$HOME}"
    local pid="" pid_home=""
    for pid in $(pgrep -x dunst 2>/dev/null || true); do
        [[ "$pid" =~ ^[0-9]+$ ]] || continue
        if [[ -r "/proc/${pid}/environ" ]]; then
            pid_home="$(tr '\0' '\n' < "/proc/${pid}/environ" 2>/dev/null | sed -n 's/^HOME=//p' | head -n 1 || true)"
            if [[ -n "$pid_home" && "$pid_home" != "$target_home" ]]; then
                continue
            fi
        fi
        printf '%s\n' "$pid"
    done
}

_dunst_needs_restart() {
    local pid="$1"
    local dunst_font="${2:-}"
    [[ -d "/proc/${pid}" ]] || return 1
    if [[ -r "/proc/${pid}/maps" ]] && grep -qE '/fontconfig/.*\(deleted\)' "/proc/${pid}/maps" 2>/dev/null; then
        return 0
    fi
    if [[ -n "$dunst_font" ]] && command -v fc-match >/dev/null 2>&1; then
        local font_file=""
        font_file="$(fc-match -f '%{file}' "$dunst_font" 2>/dev/null || true)"
        if [[ -n "$font_file" && -e "$font_file" && "$font_file" -nt "/proc/${pid}" ]]; then
            return 0
        fi
    fi
    return 1
}

_restart_dunst_daemon() {
    local pids=("$@")
    if command -v systemctl >/dev/null 2>&1 && systemctl --user is-active --quiet dunst 2>/dev/null; then
        systemctl --user restart dunst >/dev/null 2>&1 && return 0 || true
    fi
    local pid="" i=""
    for pid in "${pids[@]}"; do
        [[ -d "/proc/${pid}" ]] || continue
        kill -TERM "$pid" 2>/dev/null || true
    done
    for pid in "${pids[@]}"; do
        for ((i = 0; i < 20; i++)); do
            kill -0 "$pid" 2>/dev/null || break
            sleep 0.05
        done
    done
    local fresh_pids=""
    fresh_pids="$(_dunst_matching_pids)"
    if [[ -z "$fresh_pids" ]] && command -v dunst >/dev/null 2>&1; then
        if command -v setsid >/dev/null 2>&1; then
            HOME="${USER_HOME:-$HOME}" setsid -f dunst 9>&- </dev/null >/dev/null 2>&1 || true
        else
            HOME="${USER_HOME:-$HOME}" dunst 9>&- </dev/null >/dev/null 2>&1 &
        fi
    fi
}

reload_dunst_daemon() {
    local dunst_font="${1:-}"
    local force_reload="${2:-1}"
    [[ "${HYPRVIBE_NO_DAEMONS:-0}" == "1" ]] && return 0

    local pids=() pid=""
    while IFS= read -r pid; do
        [[ -n "$pid" ]] && pids+=("$pid")
    done < <(_dunst_matching_pids)
    (( ${#pids[@]} > 0 )) || return 0

    local stale=0
    for pid in "${pids[@]}"; do
        if _dunst_needs_restart "$pid" "$dunst_font"; then
            stale=1
            break
        fi
    done

    if (( stale == 1 )); then
        _restart_dunst_daemon "${pids[@]}"
        return 0
    fi

    if (( force_reload == 1 )) && command -v dunstctl >/dev/null 2>&1; then
        if ! timeout 2 dunstctl reload >/dev/null 2>&1; then
            _restart_dunst_daemon "${pids[@]}"
        fi
    fi
}

reload_wallpaper_and_apps() {
    local first_bg="${1:-}"
    local changer_script="${USER_HOME:-$HOME}/.config/hypr/scripts/wallpaper-changer.sh"
    local pid_file="${WALLPAPER_PID_FILE:-${XDG_RUNTIME_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/hyprvibe/run}/hyprvibe-wallpaper-changer.pid}"
    local wp_pid=""
    if [[ -r "$pid_file" ]]; then
        wp_pid="$(<"$pid_file")"
        if [[ -z "$wp_pid" || ! "$wp_pid" =~ ^[0-9]+$ ]] || ! kill -0 "$wp_pid" 2>/dev/null; then
            wp_pid=""
        fi
    fi
    if [[ -z "$wp_pid" ]]; then
        wp_pid="$(pgrep -f '(^|/)wallpaper-changer\.sh([[:space:]]|$)' 2>/dev/null | head -n 1 || true)"
    fi

    local need_start=0 signaled=0
    if [[ -n "$wp_pid" ]]; then
        if [[ -x "$changer_script" && -e "/proc/${wp_pid}" && "$changer_script" -nt "/proc/${wp_pid}" ]]; then
            kill -TERM "$wp_pid" 2>/dev/null || true
            local wait_i
            for ((wait_i = 0; wait_i < 20; wait_i++)); do
                kill -0 "$wp_pid" 2>/dev/null || break
                sleep 0.05
            done
            need_start=1
        else
            kill -SIGUSR1 "$wp_pid" 2>/dev/null || true
            signaled=1
        fi
    elif [[ -x "$changer_script" ]] && command -v awww >/dev/null 2>&1 && pgrep -x Hyprland >/dev/null 2>&1; then
        need_start=1
    fi

    if (( need_start == 1 )); then
        if command -v setsid >/dev/null 2>&1; then
            setsid -f "$changer_script" 9>&- </dev/null >/dev/null 2>&1
        else
            "$changer_script" 9>&- </dev/null >/dev/null 2>&1 &
        fi
    elif (( signaled == 0 )) && command -v awww >/dev/null 2>&1 && pgrep -x Hyprland >/dev/null 2>&1; then
        if ! pgrep -x awww-daemon >/dev/null 2>&1; then
            awww-daemon 9>&- </dev/null >/dev/null 2>&1 &
            sleep 0.1
        fi
        if [[ -n "$first_bg" ]]; then
            local rate="60"
            if command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
                rate=$(hyprctl monitors -j 2>/dev/null | jq -r '(([.[] | select(.focused == true)] | .[0]) // .[0] // empty) | .refreshRate // 60 | floor' 2>/dev/null || echo "60")
            fi
            awww img "$first_bg" --transition-type random --transition-duration 1.2 --transition-fps "${rate:-60}" --resize crop 9>&- </dev/null >/dev/null 2>&1 &
        else
            local clear_hex
            clear_hex="$(get_theme_color "background" "#000000")"
            awww clear "${clear_hex#\#}" 9>&- </dev/null >/dev/null 2>&1 &
        fi
    fi

    if command -v tmux >/dev/null 2>&1 && pgrep -x tmux >/dev/null 2>&1; then
        tmux source-file "${STATE_DIR}/tmux.conf" 2>/dev/null || true
    fi

    if command -v nvim >/dev/null 2>&1 && pgrep -x nvim >/dev/null 2>&1; then
        shopt -s nullglob
        local sock
        for sock in "${XDG_RUNTIME_DIR:-/tmp}"/nvim.*.0 "${XDG_RUNTIME_DIR:-/tmp}"/nvim* /tmp/nvim*/0; do
            if [[ -S "$sock" && -O "$sock" ]]; then
                timeout 1 nvim --server "$sock" --remote-send '<Cmd>doautocmd FocusGained<CR>' 2>/dev/null || true
            fi
        done
        shopt -u nullglob
    fi
}

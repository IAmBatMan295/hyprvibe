#!/usr/bin/env bash

# HyprVibe Theme Engine Compatibility Shim
# Delegates pure-data TOML/color/template compilation to bin/lib/theme_compile.py (python3 -S -B).
# Preserves public Bash API for bin/stow-dotfiles.sh, bin/theme-assets-installer.sh,
# bin/helpers/wallpaper-theming.sh, bin/lib/theme-targets.sh, and unit tests.

_THEME_ENGINE_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
_THEME_COMPILE_PY="${_THEME_ENGINE_DIR}/theme_compile.py"

declare -gA THEME_COLORS=()
DEFAULT_FONT_FAMILY="JetBrainsMono Nerd Font"
DEFAULT_FONT_HEADING_SIZE=18
DEFAULT_FONT_BODY_SIZE=15
DEFAULT_FONT_MONO_SIZE=15
DEFAULT_FONT_CLOCK_SIZE=16
DEFAULT_FONT_TERMINAL_SIZE=13
DEFAULT_FONT_GTK_SIZE=12
DEFAULT_ICON_PACK="Flat-Remix-Grey-Dark"
DEFAULT_ICON_FALLBACK="Adwaita"
DEFAULT_CURSOR_THEME="Simp1e"
DEFAULT_CURSOR_SIZE=26
DEFAULT_SCOPE_SURFACES_KEYS="bar.transparent,panels.background-alpha,launcher.background-alpha,polkit.background-alpha"
DEFAULT_SCOPE_HYPRLAND_KEYS="effects.enabled,effects.bar-glitch,hyprland.*"

_load_canonical_defaults() {
    local f="${HYPRVIBE_DEFAULTS_TOML:-${_THEME_ENGINE_DIR}/../../templates/defaults.toml}"
    [[ -r "$f" ]] || return 0
    local line sec="" key val
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line//$'\r'/}"
        line="${line#"${line%%[![:space:]]*}"}"
        [[ -z "$line" || "$line" == \#* ]] && continue
        if [[ "$line" =~ ^\[([A-Za-z0-9_.-]+)\] ]]; then
            sec="${BASH_REMATCH[1]}"
            continue
        fi
        [[ -n "$sec" && "$line" == *=* ]] || continue
        key="${line%%=*}"; key="${key//[[:space:]]/}"
        val="${line#*=}"
        val="${val#"${val%%[![:space:]]*}"}"
        if [[ "$val" =~ ^\"([^\"]*)\" ]]; then
            val="${BASH_REMATCH[1]}"
        else
            val="${val%%#*}"
            val="${val%"${val##*[![:space:]]}"}"
        fi
        case "${sec}.${key}" in
            fonts.family)          [[ -n "$val" ]] && DEFAULT_FONT_FAMILY="$val" ;;
            sizes.heading)         [[ "$val" =~ ^[0-9]+$ ]] && DEFAULT_FONT_HEADING_SIZE=$(( 10#$val )) ;;
            sizes.body)            [[ "$val" =~ ^[0-9]+$ ]] && DEFAULT_FONT_BODY_SIZE=$(( 10#$val )) ;;
            sizes.mono)            [[ "$val" =~ ^[0-9]+$ ]] && DEFAULT_FONT_MONO_SIZE=$(( 10#$val )) ;;
            sizes.clock)           [[ "$val" =~ ^[0-9]+$ ]] && DEFAULT_FONT_CLOCK_SIZE=$(( 10#$val )) ;;
            sizes.terminal)        [[ "$val" =~ ^[0-9]+$ ]] && DEFAULT_FONT_TERMINAL_SIZE=$(( 10#$val )) ;;
            sizes.gtk)             [[ "$val" =~ ^[0-9]+$ ]] && DEFAULT_FONT_GTK_SIZE=$(( 10#$val )) ;;
            desktop.icon-pack)     [[ -n "$val" ]] && DEFAULT_ICON_PACK="$val" ;;
            desktop.icon-fallback) [[ -n "$val" ]] && DEFAULT_ICON_FALLBACK="$val" ;;
            desktop.cursor-theme)  [[ -n "$val" ]] && DEFAULT_CURSOR_THEME="$val" ;;
            desktop.cursor-size)   [[ "$val" =~ ^[0-9]+$ ]] && DEFAULT_CURSOR_SIZE=$(( 10#$val )) ;;
            scope-keys.surfaces)   [[ -n "$val" ]] && DEFAULT_SCOPE_SURFACES_KEYS="$val" ;;
            scope-keys.hyprland)   [[ -n "$val" ]] && DEFAULT_SCOPE_HYPRLAND_KEYS="$val" ;;
        esac
    done < "$f"
}
_load_canonical_defaults

format_theme_title() {
    local spaced="${1//[-_]/ }" word out=""
    for word in $spaced; do
        word="${word,,}"
        out+="${out:+ }${word^}"
    done
    printf '%s' "$out"
}

get_theme_color() {
    local key="$1" fallback="${2:-}"
    if [[ -n "${THEME_COLORS[$key]:-}" ]]; then
        printf '%s\n' "${THEME_COLORS[$key]}"
    elif [[ -n "$fallback" ]]; then
        printf '%s\n' "$fallback"
    else
        return 1
    fi
}

_stream_theme_colors_nul() {
    local k
    for k in "${!THEME_COLORS[@]}"; do
        [[ "$k" =~ ^[A-Za-z0-9_]+$ ]] || continue
        printf '%s\0%s\0' "$k" "${THEME_COLORS[$k]}"
    done
}

load_colors_file() {
    local colors_file="$1"
    THEME_COLORS=()
    if [[ ! -f "$colors_file" ]]; then
        echo "Error: colors file not found: $colors_file" >&2
        return 1
    fi
    local _k _v
    while IFS= read -r -d '' _k && IFS= read -r -d '' _v; do
        THEME_COLORS["$_k"]="$_v"
    done < <(python3 -S -B "$_THEME_COMPILE_PY" dump-colors "$colors_file")
}

render_template() {
    local template_file="$1" output_file="$2"
    _stream_theme_colors_nul | python3 -S -B "$_THEME_COMPILE_PY" render-template "$template_file" "$output_file"
}

render_all_templates() {
    local templates_dir="$1" output_dir="$2"
    _stream_theme_colors_nul | python3 -S -B "$_THEME_COMPILE_PY" render-all "$templates_dir" "$output_dir"
}

link_librewolf_profile_files() {
    local templates_dir="$1" state_dir="$2" user_home="${3:-${USER_HOME:-$HOME}}"
    python3 -S -B "$_THEME_COMPILE_PY" link-librewolf "$templates_dir" "$state_dir" "$user_home"
}

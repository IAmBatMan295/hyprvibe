#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Title: Theme Manager
# Description: Create, edit, and delete user-defined HyprVibe themes
# ==============================================================================

HELPER_TITLE="Theme Manager"
HELPER_ICON="󰏘"
HELPER_ORDER=15

REAL_SCRIPT="$(readlink -f "${BASH_SOURCE[0]}")"
ROOT_DIR="$(cd -- "$(dirname -- "${REAL_SCRIPT}")/../.." && pwd)"
# shellcheck source=../lib/helper-ui.sh
source "${ROOT_DIR}/bin/lib/helper-ui.sh"

helper_maybe_spawn_window "$0" 0.40 0.40 600 380 "--inner --headless --list --create --delete" "$@"

BUILTIN_THEMES_DIR="${THEMES_DIR:-${ROOT_DIR}/themes}"
USER_THEMES_DIR="${USER_THEMES_DIR:-${HOME}/.config/hyprvibe/themes}"
THEME_OVERRIDES_DIR="${HYPRVIBE_THEME_OVERRIDES_DIR:-${HOME}/.config/hyprvibe/theme-overrides}"
STATE_DIR="${STATE_DIR:-${HOME}/.local/state/hyprvibe/current}"
WALL_ROOT="${WALL_ROOT:-${HOME}/Pictures/Wallpapers}"
THEME_CLI="${ROOT_DIR}/bin/hyprvibe-theme"

HEADLESS=false
ACTION=""
ACTION_ARG=""

while (( $# > 0 )); do
    case "$1" in
        --headless)
            HEADLESS=true
            HELPER_HEADLESS=true
            shift
            ;;
        --list)
            ACTION="list"
            HEADLESS=true
            HELPER_HEADLESS=true
            shift
            ;;
        --create)
            [[ $# -ge 2 ]] || helper_fail "Missing theme name after --create"
            ACTION="create"
            ACTION_ARG="$2"
            HEADLESS=true
            HELPER_HEADLESS=true
            shift 2
            ;;
        --delete)
            [[ $# -ge 2 ]] || helper_fail "Missing theme name after --delete"
            ACTION="delete"
            ACTION_ARG="$2"
            HEADLESS=true
            HELPER_HEADLESS=true
            shift 2
            ;;
        --inner)
            shift
            ;;
        *)
            shift
            ;;
    esac
done

get_active_theme() {
    if [[ -r "${STATE_DIR}/theme.name" ]]; then
        tr -d '[:space:]' < "${STATE_DIR}/theme.name"
    fi
}

list_builtin_themes() {
    [[ -d "$BUILTIN_THEMES_DIR" ]] || return 0
    local d
    for d in "$BUILTIN_THEMES_DIR"/*; do
        [[ -d "$d" && -f "$d/colors.toml" ]] || continue
        basename "$d"
    done | LC_ALL=C sort
}

list_user_themes() {
    [[ -d "$USER_THEMES_DIR" ]] || return 0
    local d name
    for d in "$USER_THEMES_DIR"/*; do
        [[ -d "$d" && -f "$d/colors.toml" ]] || continue
        name="$(basename "$d")"
        [[ -d "${BUILTIN_THEMES_DIR}/${name}" ]] && continue
        printf '%s\n' "$name"
    done | LC_ALL=C sort
}

count_images_in_dir() {
    local dir="$1"
    [[ -d "$dir" ]] || { echo 0; return 0; }
    find "$dir" -maxdepth 1 \( -type f -o -type l \) \( -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.png" -o -iname "*.webp" \) 2>/dev/null | wc -l
}

validate_theme_slug() {
    local slug="$1"
    if [[ ! "$slug" =~ ^[a-z0-9][a-z0-9_-]{0,47}$ ]]; then
        echo "  ${CLR_RED}Invalid theme name '${slug}'.${CLR_RESET} Use lowercase letters, digits, '-' or '_' (e.g. cyber-slate)."
        return 1
    fi
    if [[ -d "${BUILTIN_THEMES_DIR}/${slug}" ]]; then
        echo "  ${CLR_RED}'${slug}' is a protected built-in theme and cannot be overwritten.${CLR_RESET}"
        return 1
    fi
    if [[ -d "${USER_THEMES_DIR}/${slug}" ]]; then
        echo "  ${CLR_RED}User theme '${slug}' already exists.${CLR_RESET}"
        return 1
    fi
    return 0
}

create_user_theme() {
    local slug="$1"
    validate_theme_slug "$slug" || return 1

    local template_dir="${BUILTIN_THEMES_DIR}/monochrome"
    if [[ ! -f "${template_dir}/colors.toml" ]]; then
        echo "  ${CLR_RED}Built-in monochrome template missing at ${template_dir}/colors.toml.${CLR_RESET}" >&2
        return 1
    fi

    local dest_dir="${USER_THEMES_DIR}/${slug}"
    local wall_dir="${WALL_ROOT}/${slug}"
    mkdir -p "$dest_dir" "$wall_dir"

    cp "${template_dir}/colors.toml" "${dest_dir}/colors.toml"
    if [[ -f "${template_dir}/fonts.toml" ]]; then
        cp "${template_dir}/fonts.toml" "${dest_dir}/fonts.toml"
    fi

    printf '\n'
    printf '  %b[✓]%b Created user theme %b%s%b\n' "${CLR_GREEN}" "${CLR_RESET}" "${CLR_BOLD}" "$slug" "${CLR_RESET}"
    printf '      Theme files : %s\n' "$dest_dir"
    printf '      Wallpapers  : %s %b(empty — drop images here anytime)%b\n' "$wall_dir" "${CLR_GRAY}" "${CLR_RESET}"
    printf '      Template    : %bInitialized with monochrome colors so it works immediately.%b\n' "${CLR_CYAN}" "${CLR_RESET}"
    printf '                    Edit colors.toml to customize your palette.\n'
    return 0
}

delete_user_theme() {
    local slug="$1"
    local remove_walls="${2:-no}"

    if [[ -d "${BUILTIN_THEMES_DIR}/${slug}" ]]; then
        echo "  ${CLR_RED}Refusing to delete built-in theme '${slug}'.${CLR_RESET}" >&2
        return 1
    fi

    local target_dir="${USER_THEMES_DIR}/${slug}"
    if [[ ! -d "$target_dir" ]]; then
        echo "  ${CLR_RED}User theme '${slug}' not found.${CLR_RESET}" >&2
        return 1
    fi

    local active
    active="$(get_active_theme)"
    if [[ "$active" == "$slug" && -x "$THEME_CLI" ]]; then
        printf '  %bTheme '\''%s'\'' is currently active — switching safely to monochrome first...%b\n' "${CLR_YELLOW}" "$slug" "${CLR_RESET}"
        "$THEME_CLI" set monochrome >/dev/null 2>&1 || true
    fi

    rm -rf -- "$target_dir"
    if [[ -d "${THEME_OVERRIDES_DIR}/${slug}" ]]; then
        rm -rf -- "${THEME_OVERRIDES_DIR}/${slug}"
    fi

    if [[ "$remove_walls" == "yes" && -d "${WALL_ROOT}/${slug}" ]]; then
        rm -rf -- "${WALL_ROOT}/${slug}"
        printf '  %b[✓]%b Deleted user theme %b%s%b and its wallpaper folder.\n' "${CLR_GREEN}" "${CLR_RESET}" "${CLR_BOLD}" "$slug" "${CLR_RESET}"
    else
        printf '  %b[✓]%b Deleted user theme %b%s%b (kept %s).\n' "${CLR_GREEN}" "${CLR_RESET}" "${CLR_BOLD}" "$slug" "${CLR_RESET}" "${WALL_ROOT}/${slug}"
    fi
    return 0
}

print_theme_inventory() {
    local active
    active="$(get_active_theme)"

    printf '  %bBuilt-in Themes%b %b(protected, non-deletable)%b\n' "${CLR_BOLD}" "${CLR_RESET}" "${CLR_GRAY}" "${CLR_RESET}"
    local t def_cnt usr_cnt badge
    while IFS= read -r t; do
        [[ -n "$t" ]] || continue
        def_cnt="$(count_images_in_dir "${BUILTIN_THEMES_DIR}/${t}/backgrounds")"
        usr_cnt="$(count_images_in_dir "${WALL_ROOT}/${t}")"
        badge=""
        [[ "$t" == "$active" ]] && badge=" ${CLR_GREEN}[active]${CLR_RESET}"
        printf '    %-20s %b%d default + %d custom wall(s)%b%b\n' \
            "$t" "${CLR_GRAY}" "$def_cnt" "$usr_cnt" "${CLR_RESET}" "$badge"
    done < <(list_builtin_themes)

    printf '\n  %bUser-Defined Themes%b %b(%s)%b\n' "${CLR_BOLD}" "${CLR_RESET}" "${CLR_GRAY}" "$USER_THEMES_DIR" "${CLR_RESET}"
    local -a uthemes=()
    mapfile -t uthemes < <(list_user_themes)
    if (( ${#uthemes[@]} == 0 )); then
        printf '    %b(none yet — choose Create to add one)%b\n' "${CLR_GRAY}" "${CLR_RESET}"
    else
        for t in "${uthemes[@]}"; do
            usr_cnt="$(count_images_in_dir "${WALL_ROOT}/${t}")"
            badge=""
            [[ "$t" == "$active" ]] && badge=" ${CLR_GREEN}[active]${CLR_RESET}"
            printf '    %-20s %b%d wall(s)%b%b\n' \
                "$t" "${CLR_GRAY}" "$usr_cnt" "${CLR_RESET}" "$badge"
        done
    fi
    printf '\n'
}

# Non-interactive CLI dispatch (used by automation/tests)
if [[ -n "$ACTION" ]]; then
    case "$ACTION" in
        list)
            print_theme_inventory
            exit 0
            ;;
        create)
            create_user_theme "$ACTION_ARG"
            exit $?
            ;;
        delete)
            delete_user_theme "$ACTION_ARG" "no"
            exit $?
            ;;
    esac
fi

helper_enable_error_pause

while true; do
    clear 2>/dev/null || true
    helper_print_title
    print_theme_inventory

    printf '  %bActions:%b\n' "${CLR_BOLD}" "${CLR_RESET}"
    printf '    %b1)%b Create new user theme %b(initializes from monochrome palette, empty wallpapers)%b\n' "${CLR_CYAN}" "${CLR_RESET}" "${CLR_GRAY}" "${CLR_RESET}"
    printf '    %b2)%b Edit user theme %b(colors.toml / fonts.toml)%b\n' "${CLR_CYAN}" "${CLR_RESET}" "${CLR_GRAY}" "${CLR_RESET}"
    printf '    %b3)%b Delete user theme %b(user-defined themes only)%b\n' "${CLR_CYAN}" "${CLR_RESET}" "${CLR_GRAY}" "${CLR_RESET}"
    printf '    %b4)%b Sync ~/Pictures/Wallpapers folders for all themes\n' "${CLR_CYAN}" "${CLR_RESET}"
    printf '    %bq)%b Quit\n\n' "${CLR_GRAY}" "${CLR_RESET}"

    read -rp "  Choose an option: " choice
    case "${choice,,}" in
        1)
            printf '\n'
            read -rp "  New theme name (lowercase, e.g. cyber-slate): " new_name
            new_name="${new_name//[[:space:]]/}"
            if [[ -z "$new_name" ]]; then
                continue
            fi
            if create_user_theme "$new_name"; then
                printf '\n'
                read -rp "  Open colors.toml in editor now? [Y/n]: " open_ed
                open_ed="${open_ed:-Y}"
                if [[ "$open_ed" =~ ^[Yy]$ ]]; then
                    "${EDITOR:-nvim}" "${USER_THEMES_DIR}/${new_name}/colors.toml" || true
                fi
                read -rp "  Switch to '${new_name}' now? [y/N]: " apply_now
                if [[ "$apply_now" =~ ^[Yy]$ ]] && [[ -x "$THEME_CLI" ]]; then
                    "$THEME_CLI" set "$new_name" || true
                fi
            fi
            helper_wait_for_q "  Press 'q' to return to menu..."
            ;;
        2)
            mapfile -t edit_list < <(list_user_themes)
            if (( ${#edit_list[@]} == 0 )); then
                printf '\n  %bNo user-defined themes to edit yet.%b\n' "${CLR_YELLOW}" "${CLR_RESET}"
                helper_wait_for_q "  Press 'q' to return to menu..."
                continue
            fi
            printf '\n  Select user theme to edit:\n'
            for i in "${!edit_list[@]}"; do
                printf '    %b%d)%b %s\n' "${CLR_CYAN}" $((i + 1)) "${CLR_RESET}" "${edit_list[$i]}"
            done
            printf '\n'
            read -rp "  Number (or empty to cancel): " eidx
            if [[ "$eidx" =~ ^[0-9]+$ ]] && (( eidx >= 1 && eidx <= ${#edit_list[@]} )); then
                sel="${edit_list[$((eidx - 1))]}"
                "${EDITOR:-nvim}" "${USER_THEMES_DIR}/${sel}/colors.toml" || true
                if [[ "$(get_active_theme)" == "$sel" && -x "$THEME_CLI" ]]; then
                    "$THEME_CLI" set "$sel" || true
                fi
            fi
            ;;
        3)
            mapfile -t del_list < <(list_user_themes)
            if (( ${#del_list[@]} == 0 )); then
                printf '\n  %bNo user-defined themes to delete (built-in themes are protected).%b\n' "${CLR_YELLOW}" "${CLR_RESET}"
                helper_wait_for_q "  Press 'q' to return to menu..."
                continue
            fi
            printf '\n  Select user theme to delete:\n'
            for i in "${!del_list[@]}"; do
                printf '    %b%d)%b %s\n' "${CLR_CYAN}" $((i + 1)) "${CLR_RESET}" "${del_list[$i]}"
            done
            printf '\n'
            read -rp "  Number (or empty to cancel): " didx
            if [[ "$didx" =~ ^[0-9]+$ ]] && (( didx >= 1 && didx <= ${#del_list[@]} )); then
                sel="${del_list[$((didx - 1))]}"
                read -rp "  Permanently delete user theme '${sel}'? [y/N]: " confirm_del
                if [[ "$confirm_del" =~ ^[Yy]$ ]]; then
                    rm_walls="no"
                    if [[ -d "${WALL_ROOT}/${sel}" ]]; then
                        read -rp "  Also delete wallpaper folder ${WALL_ROOT}/${sel}? [y/N]: " del_w
                        [[ "$del_w" =~ ^[Yy]$ ]] && rm_walls="yes"
                    fi
                    delete_user_theme "$sel" "$rm_walls" || true
                    helper_wait_for_q "  Press 'q' to return to menu..."
                fi
            fi
            ;;
        4)
            if [[ -x "$THEME_CLI" ]]; then
                "$THEME_CLI" sync-wallpapers
                printf '\n  %b[✓]%b Synced wallpaper folders in %s\n' "${CLR_GREEN}" "${CLR_RESET}" "$WALL_ROOT"
            fi
            helper_wait_for_q "  Press 'q' to return to menu..."
            ;;
        q|quit|exit|"")
            exit 0
            ;;
    esac
done

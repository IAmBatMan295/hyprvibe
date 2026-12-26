#!/usr/bin/env bash

# HyprVibe Shared Installer UI & Helpers
# Monochrome shell aligned 1:1 with themes/monochrome/colors.toml:
#   bg=#000000  border=#383838  muted=#666666  accent=#b2b2b2  fg=#bdbdbd  bright=#f2f2f2
# Semantic text accents from themes/monochrome/colors.toml:
#   green=#b8bb26  yellow=#fabd2f  red=#fb4934  blue=#83a598  cyan=#8ec07c  magenta=#d3869b
# Automatically degrades cleanly to 16-color ANSI on bare Linux TTY (TERM=linux).

COLOR_RESET=""
COLOR_RESET_RAW=""
COLOR_BOLD=""
COLOR_BG=""
COLOR_FG=""
COLOR_BRIGHT=""
COLOR_MUTED=""
COLOR_BORDER=""
COLOR_ACCENT=""
COLOR_GREEN=""
COLOR_YELLOW=""
COLOR_RED=""
COLOR_BLUE=""
COLOR_CYAN=""
COLOR_MAGENTA=""

HYPRVIBE_UI_TRUECOLOR=0
HYPRVIBE_UI_INTERACTIVE=0
HYPRVIBE_UI_ALT_ACTIVE=0
HYPRVIBE_BOX_WIDTH=76

resolve_user_home() {
    if [[ -n "${USER_HOME:-}" ]]; then
        printf '%s\n' "${USER_HOME}"
        return 0
    fi

    local resolved_home
    resolved_home="$(getent passwd "$(id -u)" 2>/dev/null | cut -d: -f6 || true)"

    if [[ -n "$resolved_home" ]]; then
        printf '%s\n' "$resolved_home"
    else
        printf '%s\n' "${HOME}"
    fi
}

# Only two canonical install roots are allowed for HyprVibe:
#   1) $USER_HOME/hyprvibe
#   2) $USER_HOME/.local/share/hyprvibe
is_allowed_hyprvibe_dir() {
    local candidate="$1"
    local home_dir="${2:-$(resolve_user_home)}"
    local resolved_home resolved_candidate
    resolved_home="$(realpath -m "$home_dir")"
    resolved_candidate="$(realpath -m "$candidate")"
    [[ -n "$resolved_home" && "$resolved_home" != "/" ]] || return 1
    [[ "$resolved_candidate" == "${resolved_home}/hyprvibe" || "$resolved_candidate" == "${resolved_home}/.local/share/hyprvibe" ]]
}

resolve_hyprvibe_repo_dir() {
    local home_dir="${1:-$(resolve_user_home)}"
    local resolved_home
    resolved_home="$(realpath -m "$home_dir")"
    if [[ -n "${HYPRVIBE_TARGET_DIR:-}" ]] && is_allowed_hyprvibe_dir "$HYPRVIBE_TARGET_DIR" "$resolved_home"; then
        realpath -m "$HYPRVIBE_TARGET_DIR"
        return 0
    fi
    local repo_path_file="${XDG_STATE_HOME:-${resolved_home}/.local/state}/hyprvibe/repo.path"
    if [[ -r "$repo_path_file" ]]; then
        local recorded=""
        recorded="$(tr -d '[:space:]' < "$repo_path_file")"
        if [[ -n "$recorded" ]] && is_allowed_hyprvibe_dir "$recorded" "$resolved_home" && [[ -d "${recorded}/dotfiles" ]]; then
            printf '%s\n' "$recorded"
            return 0
        fi
    fi
    if [[ -d "${resolved_home}/.local/share/hyprvibe/dotfiles" && ! -d "${resolved_home}/hyprvibe/dotfiles" ]]; then
        printf '%s\n' "${resolved_home}/.local/share/hyprvibe"
        return 0
    fi
    printf '%s\n' "${resolved_home}/hyprvibe"
}

setup_colors() {
    HYPRVIBE_UI_TRUECOLOR=0
    if [[ "${HYPRVIBE_PLAIN_UI:-0}" != "1" ]] && [[ -t 1 || -t 0 ]] && [[ -r /dev/tty && -w /dev/tty ]]; then
        HYPRVIBE_UI_INTERACTIVE=1
    else
        HYPRVIBE_UI_INTERACTIVE=0
    fi
    export HYPRVIBE_UI_INTERACTIVE

    if [[ -n "${NO_COLOR:-}" ]]; then
        COLOR_RESET=""; COLOR_RESET_RAW=""; COLOR_BOLD=""; COLOR_BG=""
        COLOR_FG=""; COLOR_BRIGHT=""; COLOR_MUTED=""; COLOR_BORDER=""; COLOR_ACCENT=""
        COLOR_GREEN=""; COLOR_YELLOW=""; COLOR_RED=""
        COLOR_BLUE=""; COLOR_CYAN=""; COLOR_MAGENTA=""
        return 0
    fi

    COLOR_RESET_RAW=$'\033[0m'
    COLOR_RESET="${COLOR_RESET_RAW}"
    COLOR_BOLD=$'\033[1m'

    if [[ "${TERM:-}" != "linux" ]] && [[ "${COLORTERM:-}" == "truecolor" || "${COLORTERM:-}" == "24bit" ]]; then
        HYPRVIBE_UI_TRUECOLOR=1
        COLOR_BG=$'\033[48;2;0;0;0m'
        COLOR_FG=$'\033[38;2;189;189;189m'      # #bdbdbd foreground
        COLOR_BRIGHT=$'\033[38;2;242;242;242m'  # #f2f2f2 bright_foreground
        COLOR_MUTED=$'\033[38;2;102;102;102m'   # #666666 muted
        COLOR_BORDER=$'\033[38;2;56;56;56m'     # #383838 lighter_background
        COLOR_ACCENT=$'\033[38;2;178;178;178m'  # #b2b2b2 accent
        COLOR_GREEN=$'\033[38;2;184;187;38m'    # #b8bb26 bright_green
        COLOR_YELLOW=$'\033[38;2;250;189;47m'   # #fabd2f bright_yellow
        COLOR_RED=$'\033[38;2;251;73;52m'       # #fb4934 bright_red
        COLOR_BLUE=$'\033[38;2;131;165;152m'    # #83a598 bright_blue
        COLOR_CYAN=$'\033[38;2;142;192;124m'    # #8ec07c bright_cyan
        COLOR_MAGENTA=$'\033[38;2;211;134;155m' # #d3869b bright_magenta
    else
        # 16-color safe palette for bare Arch/CachyOS Linux console (TERM=linux)
        COLOR_BG=$'\033[40m'
        COLOR_FG=$'\033[0;37m'
        COLOR_BRIGHT=$'\033[0;97m'
        COLOR_MUTED=$'\033[0;90m'
        COLOR_BORDER=$'\033[0;90m'
        COLOR_ACCENT=$'\033[0;37m'
        COLOR_GREEN=$'\033[0;92m'
        COLOR_YELLOW=$'\033[0;93m'
        COLOR_RED=$'\033[0;91m'
        COLOR_BLUE=$'\033[0;94m'
        COLOR_CYAN=$'\033[0;96m'
        COLOR_MAGENTA=$'\033[0;95m'
    fi

    # Keep solid monochrome black background across SGR resets while inside interactive stage
    if (( HYPRVIBE_UI_INTERACTIVE == 1 )); then
        COLOR_RESET="${COLOR_RESET_RAW}${COLOR_BG}"
        if (( HYPRVIBE_UI_TRUECOLOR == 0 )); then
            COLOR_FG=$'\033[37m'
            COLOR_BRIGHT=$'\033[97m'
            COLOR_MUTED=$'\033[90m'
            COLOR_BORDER=$'\033[90m'
            COLOR_ACCENT=$'\033[37m'
            COLOR_GREEN=$'\033[92m'
            COLOR_YELLOW=$'\033[93m'
            COLOR_RED=$'\033[91m'
            COLOR_BLUE=$'\033[94m'
            COLOR_CYAN=$'\033[96m'
            COLOR_MAGENTA=$'\033[95m'
        fi
    fi
}

ensure_terminal_environment() {
    if ! infocmp "${TERM:-}" >/dev/null 2>&1; then
        export TERM="xterm-256color"
    fi
}

ui_is_interactive_tty() {
    [[ "${HYPRVIBE_PLAIN_UI:-0}" != "1" && "${HYPRVIBE_UI_INTERACTIVE:-0}" == "1" && -r /dev/tty && -w /dev/tty ]]
}

ui_term_size() {
    local rows="" cols=""
    if ui_is_interactive_tty && command -v stty >/dev/null 2>&1; then
        read -r rows cols < <(stty size </dev/tty 2>/dev/null || true)
    fi
    if [[ ! "$rows" =~ ^[0-9]+$ || "$rows" -lt 16 ]]; then
        rows="${LINES:-24}"
    fi
    if [[ ! "$cols" =~ ^[0-9]+$ || "$cols" -lt 40 ]]; then
        cols="${COLUMNS:-80}"
    fi
    printf '%s %s\n' "$rows" "$cols"
}

ui_term_cols() {
    local _r _c
    read -r _r _c < <(ui_term_size)
    printf '%s\n' "$_c"
}

ui_term_rows() {
    local _r _c
    read -r _r _c < <(ui_term_size)
    printf '%s\n' "$_r"
}

ui_box_width() {
    local cols width=$HYPRVIBE_BOX_WIDTH
    cols="$(ui_term_cols)"
    if (( cols < width + 4 )); then
        width=$((cols - 4))
        (( width < 36 )) && width=36
    fi
    printf '%s\n' "$width"
}

ui_left_pad() {
    local content_w="${1:-$HYPRVIBE_BOX_WIDTH}"
    if ! ui_is_interactive_tty; then
        printf ''
        return 0
    fi
    local cols pad
    cols="$(ui_term_cols)"
    pad=$(( (cols - content_w) / 2 ))
    (( pad < 0 )) && pad=0
    if (( pad > 0 )); then
        printf '%*s' "$pad" ''
    fi
}

ui_content_pad() {
    local bw
    bw="$(ui_box_width)"
    ui_left_pad $((bw + 2))
}

ui_enter_stage() {
    if ui_is_interactive_tty && (( HYPRVIBE_UI_ALT_ACTIVE == 0 )); then
        HYPRVIBE_UI_ALT_ACTIVE=1
        printf '\033[?1049h\033[?25l%b\033[2J\033[H' "${COLOR_BG}" >/dev/tty
    fi
}

ui_leave_stage() {
    if (( HYPRVIBE_UI_ALT_ACTIVE == 1 )); then
        HYPRVIBE_UI_ALT_ACTIVE=0
        printf '%b\033[?25h\033[?1049l' "${COLOR_RESET_RAW:-$'\033[0m'}" >/dev/tty 2>/dev/null || true
    fi
}

ui_clear_stage() {
    if ui_is_interactive_tty && [[ "${HYPRVIBE_UI_IN_FRAME:-0}" != "1" ]]; then
        printf '%b\033[2J\033[H' "${COLOR_BG}"
    fi
}

# Atomically render an entire stage frame in the alternate screen using DEC Mode 2026
# synchronized output and in-place overwrite (\033[H + \033[K per line + \033[J) — zero flicker.
ui_render_frame() {
    if ! ui_is_interactive_tty; then
        "$@"
        return $?
    fi

    ui_enter_stage

    local raw_frame painted_frame="" line
    raw_frame="$(HYPRVIBE_UI_IN_FRAME=1 "$@")"
    while IFS= read -r line; do
        painted_frame+="${COLOR_BG}${line}${COLOR_BG}"$'\033[K\n'
    done <<< "$raw_frame"

    printf '\033[?2026h\033[?25l%b\033[H%s%b\033[J\033[?2026l' \
        "${COLOR_BG}" "$painted_frame" "${COLOR_BG}" >/dev/tty
}

# Center an Omarchy-style screen vertically and horizontally with guaranteed bottom breathing space
ui_draw_stage() {
    local est_height="${1:-24}"
    ui_clear_stage
    if ui_is_interactive_tty; then
        local rows top_pad max_top
        rows="$(ui_term_rows)"
        top_pad=$(( (rows - est_height) / 2 ))
        max_top=$(( rows - est_height - 4 ))
        (( max_top < 1 )) && max_top=1
        (( top_pad > max_top )) && top_pad=$max_top
        (( top_pad < 2 )) && top_pad=2
        local i
        for (( i = 0; i < top_pad; i++ )); do
            printf '\n'
        done
    fi
    ui_show_logo
}

ui_show_logo() {
    local cols
    cols="$(ui_term_cols)"
    if (( cols >= 96 )); then
        local sp
        sp="$(ui_left_pad 95)"
        printf '%s%b\033[37m┌──┐\033[90m─┐\033[37m \033[97m┌─┬\033[90m─┐\033[37m ┌──┐\033[90m─┐\033[37m \033[97m┌─┬\033[90m─┐\033[37m ┌──\033[97m───┬\033[90m▄┐\033[37m   ┌──\033[97m───┬\033[90m▄┐\033[37m   ┌\033[97m─┬\033[90m▄┐\033[37m  ┌─\033[97m─┬\033[90m─┐\033[37m ┌─\033[97m─┬\033[90m─┐\033[37m ┌──\033[97m───┬\033[90m▄┐\033[37m     ┌───\033[97m───┬\033[90m─┐%b\n' "$sp" "${COLOR_BG}" "${COLOR_RESET}"
        printf '%s%b\033[37m│█┌┘\033[90m▀┘\033[37m \033[97m│\033[37m█\033[97m│\033[90m░│\033[37m │█┌┘\033[90m▀┘\033[37m \033[97m│\033[37m█\033[97m│\033[90m░│\033[37m │█┌─\033[97m┐\033[37m█\033[97m└┬\033[90m┴┐\033[37m  │█┌─\033[97m┐\033[37m█\033[97m└┬\033[90m┴┐\033[37m  │░\033[97m└┬\033[90m┴┐\033[37m │░░\033[97m│\033[90m▓│\033[37m │██\033[97m│\033[90m█│\033[37m │█┌─\033[97m┐\033[37m█\033[97m└┬\033[90m┴┐\033[37m   ┌┘ ┌\033[90m▄┬\033[97m┐\033[37m█\033[97m│\033[90m░│%b\n' "$sp" "${COLOR_BG}" "${COLOR_RESET}"
        printf '%s%b\033[37m│▓└\033[90m▀┴\033[37m──┘▓\033[97m│\033[90m▒│\033[37m └┐└\033[90m▀┴\033[37m──┘▓\033[97m│\033[90m▒│\033[37m │▓│\033[90m▓\033[97m├┐\033[37m▓│\033[90m▒│\033[37m  │▓│\033[90m▓\033[97m├┐\033[37m▓│\033[90m▒│\033[37m  │▒█│\033[90m▓│\033[37m \033[97m│\033[37m▒▒│\033[90m▒│\033[37m │▓▓\033[97m│\033[90m▓│\033[37m │▓│\033[90m▓\033[97m├┐\033[37m▓│\033[90m▒│\033[37m  ┌┘█ ┴─┤└─┴\033[90m─┘%b\n' "$sp" "${COLOR_BG}" "${COLOR_RESET}"
        printf '%s%b\033[37m│▒┌─\033[90m┬\033[97m──┐\033[37m▒\033[97m│\033[90m▓│\033[37m  └───\033[97m──┐\033[37m▒\033[97m│\033[90m▓│\033[37m │▒│\033[97m┌\033[37m┴┘▒\033[97m┴┬\033[90m┴┐\033[37m │▒│\033[97m┌\033[37m┴┘ \033[97m┴┬\033[90m┴┐\033[37m │▓█│\033[90m▒│\033[37m \033[97m│\033[37m▒▒│\033[90m▒│\033[37m │▓▓│\033[90m▒│\033[37m │▒│\033[97m┌\033[37m┴┘ \033[97m┴┬\033[90m┴┐\033[37m │▓█┌\033[90m▄┬\033[37m┘\033[90m─┘\033[37m   %b\n' "$sp" "${COLOR_BG}" "${COLOR_RESET}"
        printf '%s%b\033[37m│▒│\033[90m▒└┐\033[37m┌┘░│\033[90m▒│\033[37m ┌─┐\033[90m▄┐\033[37m ┌┘░│\033[90m▒│\033[37m │▒│└┬───┴\033[90m▀┘\033[37m │▒│└┬\033[97m─┐\033[37m▓\033[97m│\033[90m▓│\033[37m └┐█└┬\033[90m└┐\033[37m┘░┌┘\033[90m┬┘\033[37m │▒▒│\033[90m▒│\033[37m │▒│└┬\033[97m─┐\033[37m▓\033[97m│\033[90m▓│\033[37m └┐█└┐\033[90m└\033[37m┌──┬\033[90m─┐%b\n' "$sp" "${COLOR_BG}" "${COLOR_RESET}"
        printf '%s%b\033[37m│░└┐\033[90m░│\033[37m│ ░│\033[90m░│\033[37m │░└─\033[90m┴\033[37m─┘ ┌┘\033[90m┬┘\033[37m │░│\033[90m▓│\033[37m       │░│\033[90m▓│\033[37m │▒│\033[90m░│\033[37m  └┐░└\033[90m▀┘\033[37m░┌┘\033[90m┬┘\033[37m  │░░│\033[90m░│\033[37m │░└\033[90m▀\033[37m┴─┘▒│\033[90m░│\033[37m  └┐ └\033[90m▀\033[37m┘ ░│\033[90m░│%b\n' "$sp" "${COLOR_BG}" "${COLOR_RESET}"
        printf '%s%b\033[37m└──┘\033[90m─┘\033[37m└──┴\033[90m▀┘\033[37m └───────┘\033[90m▀┘\033[37m  └─┴\033[90m─┘\033[37m       └─┴\033[90m─┘\033[37m └─┴\033[90m─┘\033[37m    └────┘\033[90m▀┘\033[37m   └──┴\033[90m─┘\033[37m └───────┴\033[90m─┘\033[37m   └──────┴\033[90m▀┘%b\n' "$sp" "${COLOR_BG}" "${COLOR_RESET}"
    else
        local sp
        sp="$(ui_left_pad 54)"
        printf '%s%bH Y P R V I B E%b  %b// Arch & CachyOS Hyprland Installer%b\n' \
            "$sp" "${COLOR_BOLD}${COLOR_BRIGHT}" "${COLOR_RESET}" "${COLOR_MUTED}" "${COLOR_RESET}"
    fi
    printf '\n'
}

ui_gum_available() {
    command -v gum >/dev/null 2>&1 && ui_is_interactive_tty
}

ui_gum_confirm() {
    local prompt="$1"
    local default_yes="${2:-true}"
    local pad
    pad="$(ui_content_pad)"

    if ui_gum_available; then
        local fg_sel="#000000" bg_sel="#f2f2f2" fg_un="#bdbdbd" bg_un="#000000" fg_p="#f2f2f2"
        if (( HYPRVIBE_UI_TRUECOLOR == 0 )); then
            fg_sel="0"; bg_sel="15"; fg_un="7"; bg_un="0"; fg_p="15"
        fi
        local def_flag="--default=true"
        [[ "$default_yes" != "true" ]] && def_flag="--default=false"
        local left_cols=${#pad}
        local rc=0
        printf '\033[?25h' >/dev/tty
        gum confirm "$prompt" "$def_flag" \
            --padding="0 0 0 ${left_cols}" \
            --prompt.foreground="$fg_p" \
            --selected.foreground="$fg_sel" \
            --selected.background="$bg_sel" \
            --unselected.foreground="$fg_un" \
            --unselected.background="$bg_un" </dev/tty >/dev/tty || rc=$?
        printf '\033[?25l' >/dev/tty
        return "$rc"
    fi

    local suffix="[Y/n]"
    [[ "$default_yes" != "true" ]] && suffix="[y/N]"
    local answer=""
    if ! read_from_tty "${pad}${COLOR_BRIGHT}${prompt} ${COLOR_MUTED}${suffix}:${COLOR_RESET} " answer; then
        return 1
    fi
    case "${answer,,}" in
        y|yes) return 0 ;;
        n|no)  return 1 ;;
        "")    [[ "$default_yes" == "true" ]] && return 0 || return 1 ;;
        *)     return 1 ;;
    esac
}

# Centered single-selection menu (returns selected 1-based index into out_var).
# Uses monochrome `gum choose` when available, else clean numbered TTY prompt.
ui_gum_choose() {
    local prompt="$1"
    local out_var="$2"
    shift 2
    local -a options=("$@")
    local count=${#options[@]}
    (( count > 0 )) || return 1

    local pad
    pad="$(ui_content_pad)"

    if ui_gum_available; then
        local fg_sel="#000000" bg_sel="#f2f2f2" fg_un="#bdbdbd" fg_hdr="#f2f2f2"
        if (( HYPRVIBE_UI_TRUECOLOR == 0 )); then
            fg_sel="0"; bg_sel="15"; fg_un="7"; fg_hdr="15"
        fi
        local left_cols=${#pad}
        local picked=""
        printf '%b%s%b%s%b\033[K\n' "${COLOR_BG}" "$pad" "${COLOR_BOLD}${COLOR_BRIGHT}" "$prompt" "${COLOR_RESET}" >/dev/tty
        printf '\033[?25h' >/dev/tty
        picked="$(gum choose \
            --padding="0 0 0 ${left_cols}" \
            --cursor="▸ " \
            --cursor.foreground="$fg_hdr" \
            --selected.foreground="$fg_sel" \
            --selected.background="$bg_sel" \
            --item.foreground="$fg_un" \
            "${options[@]}" </dev/tty)" || {
            printf '\033[?25l' >/dev/tty
            return 1
        }
        printf '\033[?25l' >/dev/tty
        local idx
        for (( idx = 0; idx < count; idx++ )); do
            if [[ "${options[$idx]}" == "$picked" ]]; then
                printf -v "$out_var" '%d' $((idx + 1))
                return 0
            fi
        done
        return 1
    fi

    printf '%b%s%b%s%b\033[K\n' "${COLOR_BG}" "$pad" "${COLOR_BOLD}${COLOR_BRIGHT}" "$prompt" "${COLOR_RESET}" >/dev/tty 2>/dev/null || printf '%s%s\n' "$pad" "$prompt"
    local i
    for (( i = 0; i < count; i++ )); do
        printf '%b%s  %b%d)%b %b%s%b\033[K\n' \
            "${COLOR_BG}" "$pad" \
            "${COLOR_CYAN}" $((i + 1)) "${COLOR_RESET}" \
            "${COLOR_FG}" "${options[$i]}" "${COLOR_RESET}" >/dev/tty 2>/dev/null || printf '%s  %d) %s\n' "$pad" $((i + 1)) "${options[$i]}"
    done

    local choice=""
    while true; do
        if ! read_from_tty "${pad}${COLOR_BRIGHT}Select [1-${count}] ${COLOR_MUTED}(default 1):${COLOR_RESET} " choice; then
            return 1
        fi
        [[ -z "$choice" ]] && choice="1"
        if [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= count )); then
            printf -v "$out_var" '%d' "$choice"
            return 0
        fi
        log_warn "Please enter a number between 1 and ${count}."
    done
}

# Render a centered progress bar for the current step (monochrome track + accent fill)
ui_progress_bar() {
    local current="$1"
    local total="$2"
    local bw bar_w filled empty pct
    bw="$(ui_box_width)"
    bar_w=$((bw - 14))
    (( bar_w < 20 )) && bar_w=20
    (( total < 1 )) && total=1
    filled=$(( (current * bar_w) / total ))
    (( filled > bar_w )) && filled=$bar_w
    empty=$((bar_w - filled))
    pct=$(( (current * 100) / total ))

    local fill_str="" empty_str=""
    (( filled > 0 )) && printf -v fill_str '%*s' "$filled" ''
    (( empty > 0 )) && printf -v empty_str '%*s' "$empty" ''
    fill_str="${fill_str// /█}"
    empty_str="${empty_str// /░}"

    local pad
    pad="$(ui_content_pad)"
    printf '%s%b[%b%s%b%s%b]%b %b%3d%%%b  %b%d/%d%b\n' \
        "$pad" \
        "${COLOR_BORDER}" \
        "${COLOR_ACCENT}" "$fill_str" \
        "${COLOR_BORDER}" "$empty_str" \
        "${COLOR_BORDER}" "${COLOR_RESET}" \
        "${COLOR_BRIGHT}" "$pct" "${COLOR_RESET}" \
        "${COLOR_MUTED}" "$current" "$total" "${COLOR_RESET}"
}

# Execute a quiet command/function with a live centered spinner while logging full output.
# Progress text stays crisp white; spinner uses yellow, done uses green, error uses red.
run_logged() {
    local label="$1"
    shift
    local log_file="${HYPRVIBE_INSTALL_LOG_FILE:-/dev/null}"
    local start_ts=$SECONDS
    local pad
    pad="$(ui_content_pad)"

    printf '\n===== %s =====\n' "$label" >> "$log_file" 2>/dev/null || true

    if [[ "${HYPRVIBE_VERBOSE:-0}" == "1" ]] || ! ui_is_interactive_tty; then
        if "$@" 2>&1 | tee -a "$log_file"; then
            return 0
        fi
        return "${PIPESTATUS[0]:-1}"
    fi

    local rc=0
    local tmp_out
    tmp_out="$(mktemp)" || tmp_out=""
    local target_log="${tmp_out:-$log_file}"

    ("$@") >> "$target_log" 2>&1 &
    local pid=$!

    # shellcheck disable=SC1003
    local frames=('─' '\' '│' '/')
    local i=0
    while kill -0 "$pid" 2>/dev/null; do
        local elapsed=$((SECONDS - start_ts))
        printf '\r%b%s  %b%s%b %b%s%b %b(%ds)%b\033[K' \
            "${COLOR_BG}" "$pad" \
            "${COLOR_YELLOW}" "${frames[$((i % 4))]}" "${COLOR_RESET}" \
            "${COLOR_BRIGHT}" "$label" "${COLOR_RESET}" \
            "${COLOR_MUTED}" "$elapsed" "${COLOR_RESET}" >/dev/tty
        sleep 0.12
        i=$((i + 1))
    done

    wait "$pid" || rc=$?
    local total_s=$((SECONDS - start_ts))

    if [[ -n "$tmp_out" && -f "$tmp_out" ]]; then
        cat "$tmp_out" >> "$log_file" 2>/dev/null || true
    fi

    if (( rc == 0 )); then
        printf '\r%b%s  %b[✓]%b %b%s%b %b(%ds)%b\033[K\n' \
            "${COLOR_BG}" "$pad" \
            "${COLOR_GREEN}" "${COLOR_RESET}" \
            "${COLOR_FG}" "$label" "${COLOR_RESET}" \
            "${COLOR_MUTED}" "$total_s" "${COLOR_RESET}" >/dev/tty
    else
        printf '\r%b%s  %b[✗]%b %b%s%b %b(%ds, exit %d)%b\033[K\n' \
            "${COLOR_BG}" "$pad" \
            "${COLOR_RED}" "${COLOR_RESET}" \
            "${COLOR_BRIGHT}" "$label" "${COLOR_RESET}" \
            "${COLOR_RED}" "$total_s" "$rc" "${COLOR_RESET}" >/dev/tty
        if [[ -n "$tmp_out" && -s "$tmp_out" ]]; then
            printf '\n%b%s%b── Last 12 lines of output ──%b\033[K\n' "${COLOR_BG}" "$pad" "${COLOR_MUTED}" "${COLOR_RESET}" >/dev/tty
            while IFS= read -r _ln; do
                printf '%b%s  %b%s%b\033[K\n' "${COLOR_BG}" "$pad" "${COLOR_FG}" "$_ln" "${COLOR_RESET}" >/dev/tty
            done < <(tail -n 12 "$tmp_out")
            printf '%b%s%b─────────────────────────────%b\033[K\n' "${COLOR_BG}" "$pad" "${COLOR_MUTED}" "${COLOR_RESET}" >/dev/tty
        fi
    fi

    [[ -n "$tmp_out" ]] && rm -f "$tmp_out"
    return "$rc"
}

log_step() {
    local current="$1"
    local total="$2"
    local label="$3"
    local pad
    pad="$(ui_content_pad)"
    printf '\n%s%b[%s/%s]%b %b%s%b\n' \
        "$pad" \
        "${COLOR_CYAN}" "$current" "$total" "${COLOR_RESET}" \
        "${COLOR_BOLD}${COLOR_BRIGHT}" "$label" "${COLOR_RESET}"
}

print_tui_box() {
    local title="$1"
    shift
    local width pad
    width="$(ui_box_width)"
    pad="$(ui_left_pad $((width + 2)))"

    local border
    printf -v border '%*s' "$width" ''
    border="${border// /─}"

    printf '\n%s%b┌%s┐%b\n' "$pad" "${COLOR_BORDER}" "$border" "${COLOR_RESET}"
    printf '%s%b│%b %b%-*.*s%b %b│%b\n' \
        "$pad" \
        "${COLOR_BORDER}" "${COLOR_RESET}" \
        "${COLOR_BOLD}${COLOR_BRIGHT}" $((width - 2)) $((width - 2)) "$title" "${COLOR_RESET}" \
        "${COLOR_BORDER}" "${COLOR_RESET}"
    if (( $# > 0 )); then
        printf '%s%b├%s┤%b\n' "$pad" "${COLOR_BORDER}" "$border" "${COLOR_RESET}"
        local line inner_w=$((width - 2))
        for line in "$@"; do
            if [[ "$line" == *" : "* ]]; then
                local k="${line%% : *}"
                local v="${line#* : }"
                local klen=${#k}
                local v_max=$((inner_w - klen - 3))
                (( v_max < 1 )) && v_max=1
                printf '%s%b│%b %b%s%b %b:%b %b%-*.*s%b %b│%b\n' \
                    "$pad" \
                    "${COLOR_BORDER}" "${COLOR_RESET}" \
                    "${COLOR_BLUE}" "$k" "${COLOR_RESET}" \
                    "${COLOR_MUTED}" "${COLOR_RESET}" \
                    "${COLOR_BRIGHT}" "$v_max" "$v_max" "$v" "${COLOR_RESET}" \
                    "${COLOR_BORDER}" "${COLOR_RESET}"
            elif [[ "$line" == "["* ]]; then
                local badge="${line%%]*}]"
                local rest="${line#*] }"
                local b_len=${#badge}
                local r_max=$((inner_w - b_len - 1))
                (( r_max < 1 )) && r_max=1
                printf '%s%b│%b %b%s%b %b%-*.*s%b %b│%b\n' \
                    "$pad" \
                    "${COLOR_BORDER}" "${COLOR_RESET}" \
                    "${COLOR_CYAN}" "$badge" "${COLOR_RESET}" \
                    "${COLOR_FG}" "$r_max" "$r_max" "$rest" "${COLOR_RESET}" \
                    "${COLOR_BORDER}" "${COLOR_RESET}"
            else
                printf '%s%b│%b %b%-*.*s%b %b│%b\n' \
                    "$pad" \
                    "${COLOR_BORDER}" "${COLOR_RESET}" \
                    "${COLOR_FG}" "$inner_w" "$inner_w" "$line" "${COLOR_RESET}" \
                    "${COLOR_BORDER}" "${COLOR_RESET}"
            fi
        done
    fi
    printf '%s%b└%s┘%b\n' "$pad" "${COLOR_BORDER}" "$border" "${COLOR_RESET}"
}

ui_bottom_margin() {
    if ui_is_interactive_tty; then
        printf '\n\n'
    fi
}

log_phase() {
    local pad
    pad="$(ui_content_pad)"
    printf '\n%s%b==>%b %b%s%b\n' \
        "$pad" \
        "${COLOR_BLUE}" "${COLOR_RESET}" \
        "${COLOR_BOLD}${COLOR_BRIGHT}" "$1" "${COLOR_RESET}"
}

log_info() {
    local pad
    pad="$(ui_content_pad)"
    printf '%s%b[INFO]%b %b%s%b\n' "$pad" "${COLOR_BLUE}" "${COLOR_RESET}" "${COLOR_FG}" "$1" "${COLOR_RESET}"
}

log_success() {
    local pad
    pad="$(ui_content_pad)"
    printf '%s%b[OK]%b %b%s%b\n' "$pad" "${COLOR_GREEN}" "${COLOR_RESET}" "${COLOR_FG}" "$1" "${COLOR_RESET}"
}

log_warn() {
    local pad
    pad="$(ui_content_pad)"
    printf '%s%b[WARN]%b %b%s%b\n' "$pad" "${COLOR_YELLOW}" "${COLOR_RESET}" "${COLOR_FG}" "$1" "${COLOR_RESET}"
}

log_error() {
    local pad
    pad="$(ui_content_pad)"
    printf '%s%b[ERROR]%b %b%s%b\n' "$pad" "${COLOR_RED}" "${COLOR_RESET}" "${COLOR_BRIGHT}" "$1" "${COLOR_RESET}" >&2
}

read_from_tty() {
    local prompt="$1"
    local out_var="$2"
    local input=""

    if ui_is_interactive_tty; then
        printf '%b%s\033[K\033[?25h' "${COLOR_BG}" "$prompt" >/dev/tty
        if ! read -r input </dev/tty; then
            printf '\033[?25l' >/dev/tty
            return 1
        fi
        printf '\033[?25l' >/dev/tty
    elif [[ -r /dev/tty ]]; then
        if ! read -r -p "$prompt" input </dev/tty; then
            return 1
        fi
    else
        if ! read -r -p "$prompt" input; then
            return 1
        fi
    fi

    printf -v "$out_var" '%s' "$input"
    return 0
}

prompt_retry() {
    local attempt="$1"
    local step_name="$2"
    local next_attempt=$((attempt + 1))

    if ui_gum_confirm "${step_name} failed on attempt ${attempt}. Retry (attempt ${next_attempt})?" false; then
        return 0
    fi
    return 1
}

run_with_retries() {
    local step_name="$1"
    local command_fn="$2"
    local verify_fn="$3"
    local min_attempts="${MIN_ATTEMPTS:-3}"
    local attempt=1

    while true; do
        log_phase "${step_name}: attempt ${attempt}"

        if "$command_fn" && "$verify_fn"; then
            log_success "${step_name}: success"
            return 0
        fi

        if (( attempt < min_attempts )); then
            log_warn "${step_name}: failed (minimum target is ${min_attempts} attempts)"
        else
            log_warn "${step_name}: failed after ${attempt} attempt(s)"
        fi

        if ! prompt_retry "$attempt" "$step_name"; then
            log_error "Aborted by user during ${step_name}."
            return 1
        fi

        ((attempt++))
    done
}

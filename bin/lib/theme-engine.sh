#!/usr/bin/env bash

# HyprVibe Theme Engine Library
# Handles colors.toml parsing, color resolution, and template rendering

declare -gA THEME_COLORS=()

hex_to_rgb() {
    local hex="${1#\#}"
    if [[ ${#hex} -eq 6 ]]; then
        printf "%d,%d,%d" "0x${hex:0:2}" "0x${hex:2:2}" "0x${hex:4:2}"
    else
        printf "%s" "$1"
    fi
}

load_colors_file() {
    local colors_file="$1"
    THEME_COLORS=()

    if [[ ! -f "$colors_file" ]]; then
        echo "Error: colors file not found: $colors_file" >&2
        return 1
    fi

    local key value
    while IFS='=' read -r key value || [[ -n "$key" ]]; do
        # Strip spaces and quotes from key, ignore comments/sections/non-assignments
        key="${key//[\"\' ]/}"
        [[ -n "$key" && "$key" != \#* && "$key" =~ ^[A-Za-z0-9_]+$ ]] || continue

        if [[ "$value" == *[\"\']* ]]; then
            value="${value#*[\"\']}"
            value="${value%%[\"\']*}"
        else
            value="${value%%#*}"
            value="${value#"${value%%[![:space:]]*}"}"
            value="${value%"${value##*[![:space:]]}"}"
        fi
        # Strip control characters/newlines to prevent config/template injection
        value="${value//$'\r'/}"
        value="${value//$'\n'/}"

        THEME_COLORS["$key"]="$value"
    done < "$colors_file"

    # Semantic aliases & fallbacks
    [[ -n "${THEME_COLORS[mode]:-}" ]] || THEME_COLORS[mode]="dark"
    [[ -n "${THEME_COLORS[background]:-}" ]] || THEME_COLORS[background]="${THEME_COLORS[bg]:-#000000}"
    [[ -n "${THEME_COLORS[foreground]:-}" ]] || THEME_COLORS[foreground]="${THEME_COLORS[fg]:-#ffffff}"
    [[ -n "${THEME_COLORS[lighter_background]:-}" ]] || THEME_COLORS[lighter_background]="${THEME_COLORS[selection]:-${THEME_COLORS[background]}}"
    [[ -n "${THEME_COLORS[dark_foreground]:-}" ]] || THEME_COLORS[dark_foreground]="${THEME_COLORS[muted]:-${THEME_COLORS[foreground]}}"
    [[ -n "${THEME_COLORS[accent]:-}" ]] || THEME_COLORS[accent]="${THEME_COLORS[blue]:-${THEME_COLORS[foreground]}}"
    [[ -n "${THEME_COLORS[selection]:-}" ]] || THEME_COLORS[selection]="${THEME_COLORS[lighter_background]}"
    [[ -n "${THEME_COLORS[muted]:-}" ]] || THEME_COLORS[muted]="${THEME_COLORS[dark_foreground]}"
    [[ -n "${THEME_COLORS[black]:-}" ]] || THEME_COLORS[black]="#000000"
    [[ -n "${THEME_COLORS[white]:-}" ]] || THEME_COLORS[white]="#ffffff"
    [[ -n "${THEME_COLORS[red]:-}" ]] || THEME_COLORS[red]="#cc241d"
    [[ -n "${THEME_COLORS[green]:-}" ]] || THEME_COLORS[green]="#98971a"
    [[ -n "${THEME_COLORS[yellow]:-}" ]] || THEME_COLORS[yellow]="#d79921"
    [[ -n "${THEME_COLORS[blue]:-}" ]] || THEME_COLORS[blue]="${THEME_COLORS[accent]}"
    [[ -n "${THEME_COLORS[magenta]:-}" ]] || THEME_COLORS[magenta]="#b16286"
    [[ -n "${THEME_COLORS[cyan]:-}" ]] || THEME_COLORS[cyan]="#689d6a"
    [[ -n "${THEME_COLORS[orange]:-}" ]] || THEME_COLORS[orange]="${THEME_COLORS[yellow]}"
    [[ -n "${THEME_COLORS[bright_red]:-}" ]] || THEME_COLORS[bright_red]="${THEME_COLORS[red]}"
    [[ -n "${THEME_COLORS[bright_green]:-}" ]] || THEME_COLORS[bright_green]="${THEME_COLORS[green]}"
    [[ -n "${THEME_COLORS[bright_yellow]:-}" ]] || THEME_COLORS[bright_yellow]="${THEME_COLORS[yellow]}"
    [[ -n "${THEME_COLORS[bright_blue]:-}" ]] || THEME_COLORS[bright_blue]="${THEME_COLORS[blue]}"
    [[ -n "${THEME_COLORS[bright_magenta]:-}" ]] || THEME_COLORS[bright_magenta]="${THEME_COLORS[magenta]}"
    [[ -n "${THEME_COLORS[bright_cyan]:-}" ]] || THEME_COLORS[bright_cyan]="${THEME_COLORS[cyan]}"
    [[ -n "${THEME_COLORS[dark_background]:-}" ]] || THEME_COLORS[dark_background]="${THEME_COLORS[darker_background]:-${THEME_COLORS[background]}}"
    [[ -n "${THEME_COLORS[darker_background]:-}" ]] || THEME_COLORS[darker_background]="${THEME_COLORS[dark_background]}"
    [[ -n "${THEME_COLORS[light_foreground]:-}" ]] || THEME_COLORS[light_foreground]="${THEME_COLORS[foreground]}"
    [[ -n "${THEME_COLORS[bright_foreground]:-}" ]] || THEME_COLORS[bright_foreground]="${THEME_COLORS[foreground]}"

    # ANSI mappings
    [[ -n "${THEME_COLORS[color0]:-}" ]] || THEME_COLORS[color0]="${THEME_COLORS[black]}"
    [[ -n "${THEME_COLORS[color1]:-}" ]] || THEME_COLORS[color1]="${THEME_COLORS[red]:-#ff0000}"
    [[ -n "${THEME_COLORS[color2]:-}" ]] || THEME_COLORS[color2]="${THEME_COLORS[green]:-#00ff00}"
    [[ -n "${THEME_COLORS[color3]:-}" ]] || THEME_COLORS[color3]="${THEME_COLORS[yellow]:-#ffff00}"
    [[ -n "${THEME_COLORS[color4]:-}" ]] || THEME_COLORS[color4]="${THEME_COLORS[blue]:-#0000ff}"
    [[ -n "${THEME_COLORS[color5]:-}" ]] || THEME_COLORS[color5]="${THEME_COLORS[magenta]:-#ff00ff}"
    [[ -n "${THEME_COLORS[color6]:-}" ]] || THEME_COLORS[color6]="${THEME_COLORS[cyan]:-#00ffff}"
    [[ -n "${THEME_COLORS[color7]:-}" ]] || THEME_COLORS[color7]="${THEME_COLORS[white]}"

    [[ -n "${THEME_COLORS[color8]:-}" ]] || THEME_COLORS[color8]="${THEME_COLORS[dark_foreground]}"
    [[ -n "${THEME_COLORS[color9]:-}" ]] || THEME_COLORS[color9]="${THEME_COLORS[bright_red]:-${THEME_COLORS[color1]}}"
    [[ -n "${THEME_COLORS[color10]:-}" ]] || THEME_COLORS[color10]="${THEME_COLORS[bright_green]:-${THEME_COLORS[color2]}}"
    [[ -n "${THEME_COLORS[color11]:-}" ]] || THEME_COLORS[color11]="${THEME_COLORS[bright_yellow]:-${THEME_COLORS[color3]}}"
    [[ -n "${THEME_COLORS[color12]:-}" ]] || THEME_COLORS[color12]="${THEME_COLORS[bright_blue]:-${THEME_COLORS[color4]}}"
    [[ -n "${THEME_COLORS[color13]:-}" ]] || THEME_COLORS[color13]="${THEME_COLORS[bright_magenta]:-${THEME_COLORS[color5]}}"
    [[ -n "${THEME_COLORS[color14]:-}" ]] || THEME_COLORS[color14]="${THEME_COLORS[bright_cyan]:-${THEME_COLORS[color6]}}"
    [[ -n "${THEME_COLORS[color15]:-}" ]] || THEME_COLORS[color15]="${THEME_COLORS[white]}"

    # Default font roles/apps (overridden if load_fonts_file is called)
    [[ -n "${THEME_COLORS[font_heading]:-}" ]] || THEME_COLORS[font_heading]="JetBrainsMono Nerd Font"
    [[ -n "${THEME_COLORS[font_body]:-}" ]] || THEME_COLORS[font_body]="JetBrainsMono Nerd Font"
    [[ -n "${THEME_COLORS[font_mono]:-}" ]] || THEME_COLORS[font_mono]="JetBrainsMono Nerd Font"
    [[ -n "${THEME_COLORS[font_clock]:-}" ]] || THEME_COLORS[font_clock]="JetBrainsMono Nerd Font"
    [[ -n "${THEME_COLORS[font_terminal]:-}" ]] || THEME_COLORS[font_terminal]="JetBrainsMono Nerd Font"
    [[ -n "${THEME_COLORS[font_terminal_size]:-}" ]] || THEME_COLORS[font_terminal_size]="12"
    [[ -n "${THEME_COLORS[font_gtk]:-}" ]] || THEME_COLORS[font_gtk]="JetBrainsMono Nerd Font"

    # Compute high-contrast on_accent in pure Bash (BT.601 luminance, zero subshells)
    if [[ -z "${THEME_COLORS[on_accent]:-}" ]]; then
        local _acc="${THEME_COLORS[accent]#\#}"
        if [[ "$_acc" =~ ^[0-9A-Fa-f]{6}$ ]]; then
            local _ar=$(( 16#${_acc:0:2} )) _ag=$(( 16#${_acc:2:2} )) _ab=$(( 16#${_acc:4:2} ))
            local _lum=$(( (_ar * 299 + _ag * 587 + _ab * 114) / 1000 ))
            if (( _lum >= 145 )); then
                THEME_COLORS[on_accent]="${THEME_COLORS[darker_background]}"
            else
                THEME_COLORS[on_accent]="${THEME_COLORS[bright_foreground]}"
            fi
        else
            THEME_COLORS[on_accent]="${THEME_COLORS[background]}"
        fi
    fi

    # Compute 55% alpha blend of lighter_background over background for recessed prompt git block
    if [[ -z "${THEME_COLORS[prompt_git_bg]:-}" ]]; then
        local _p_fg="${THEME_COLORS[lighter_background]#\#}"
        local _p_bg="${THEME_COLORS[background]#\#}"
        if [[ "$_p_fg" =~ ^[0-9A-Fa-f]{6}$ && "$_p_bg" =~ ^[0-9A-Fa-f]{6}$ ]]; then
            local _fr=$(( 16#${_p_fg:0:2} )) _fg=$(( 16#${_p_fg:2:2} )) _fb=$(( 16#${_p_fg:4:2} ))
            local _br=$(( 16#${_p_bg:0:2} )) _bg=$(( 16#${_p_bg:2:2} )) _bb=$(( 16#${_p_bg:4:2} ))
            local _rr=$(( (_fr * 55 + _br * 45 + 50) / 100 ))
            local _rg=$(( (_fg * 55 + _bg * 45 + 50) / 100 ))
            local _rb=$(( (_fb * 55 + _bb * 45 + 50) / 100 ))
            printf -v 'THEME_COLORS[prompt_git_bg]' '#%02x%02x%02x' "$_rr" "$_rg" "$_rb"
        else
            THEME_COLORS[prompt_git_bg]="${THEME_COLORS[selection]}"
        fi
    fi

    # Generate _strip and _rgb versions in pure Bash (zero subshell forks)
    local k v _hex
    for k in "${!THEME_COLORS[@]}"; do
        [[ "$k" == font_* ]] && continue
        v="${THEME_COLORS[$k]}"
        _hex="${v#\#}"
        THEME_COLORS["${k}_strip"]="$_hex"
        if [[ "$v" =~ ^#[0-9A-Fa-f]{6}$ ]]; then
            printf -v "THEME_COLORS[${k}_rgb]" '%d,%d,%d' "0x${_hex:0:2}" "0x${_hex:2:2}" "0x${_hex:4:2}"
        fi
    done

    return 0
}

_parse_ini_toml_pairs() {
    awk '
        function trim(s) {
            sub(/^[[:space:]]+/, "", s)
            sub(/[[:space:]]+$/, "", s)
            return s
        }
        function strip_comment(line,    i, ch, in_dq, in_sq, esc, out) {
            in_dq = 0; in_sq = 0; esc = 0; out = ""
            for (i = 1; i <= length(line); i++) {
                ch = substr(line, i, 1)
                if (esc) { out = out ch; esc = 0; continue }
                if (ch == "\\" && in_dq) { out = out ch; esc = 1; continue }
                if (ch == "\"" && !in_sq) { in_dq = !in_dq; out = out ch; continue }
                if (ch == "\047" && !in_dq) { in_sq = !in_sq; out = out ch; continue }
                if (ch == "#" && !in_dq && !in_sq) break
                out = out ch
            }
            return out
        }
        function unquote(v,    first, last, body, i, ch, out) {
            v = trim(v)
            if (length(v) >= 2) {
                first = substr(v, 1, 1)
                last = substr(v, length(v), 1)
                if (first == "\"" && last == "\"") {
                    body = substr(v, 2, length(v) - 2)
                    out = ""
                    for (i = 1; i <= length(body); i++) {
                        ch = substr(body, i, 1)
                        if (ch == "\\" && i < length(body)) {
                            i++
                            out = out substr(body, i, 1)
                        } else {
                            out = out ch
                        }
                    }
                    return out
                }
                if (first == "\047" && last == "\047") {
                    return substr(v, 2, length(v) - 2)
                }
            }
            return v
        }
        FNR == 1 { sec = "" }
        {
            line = trim(strip_comment($0))
            if (line == "") next
            if (line ~ /^\[[A-Za-z0-9_.-]+\]$/) {
                sec = substr(line, 2, length(line) - 2)
                next
            }
            if (sec == "") next
            eq = index(line, "=")
            if (eq > 0) {
                k = trim(substr(line, 1, eq - 1))
                val = unquote(substr(line, eq + 1))
                if (k != "" && val != "") {
                    printf "%s\t%s\t%s\n", sec, k, val
                }
            }
        }
    ' "$@"
}

load_fonts_file() {
    local files=() f
    for f in "$@"; do
        [[ -r "$f" ]] && files+=("$f")
    done

    local heading="JetBrainsMono Nerd Font"
    local body="JetBrainsMono Nerd Font"
    local mono="JetBrainsMono Nerd Font"
    local clock="JetBrainsMono Nerd Font"
    local terminal="JetBrainsMono Nerd Font"
    local gtk="JetBrainsMono Nerd Font"

    if (( ${#files[@]} > 0 )); then
        local sec key val
        while IFS=$'\t' read -r sec key val; do
            case "${sec}.${key}" in
                roles.heading)  [[ -n "$val" ]] && heading="$val" ;;
                roles.body)     [[ -n "$val" ]] && body="$val" ;;
                roles.mono)     [[ -n "$val" ]] && mono="$val" ;;
                roles.clock)    [[ -n "$val" ]] && clock="$val" ;;
                apps.terminal)  [[ -n "$val" ]] && terminal="$val" ;;
                apps.gtk)       [[ -n "$val" ]] && gtk="$val" ;;
            esac
        done < <(_parse_ini_toml_pairs "${files[@]}")
    fi

    THEME_COLORS[font_heading]="$heading"
    THEME_COLORS[font_body]="$body"
    THEME_COLORS[font_mono]="$mono"
    THEME_COLORS[font_clock]="$clock"
    THEME_COLORS[font_terminal]="$terminal"
    THEME_COLORS[font_gtk]="$gtk"
    return 0
}

write_effective_fonts_toml() {
    local out_path="$1"
    local out_dir out_base tmp_out
    out_dir="$(dirname "$out_path")"
    out_base="$(basename "$out_path")"
    mkdir -p "$out_dir"
    tmp_out="$(mktemp "${out_dir}/.${out_base}.XXXXXX")"

    local h="${THEME_COLORS[font_heading]:-JetBrainsMono Nerd Font}"
    local b="${THEME_COLORS[font_body]:-JetBrainsMono Nerd Font}"
    local m="${THEME_COLORS[font_mono]:-JetBrainsMono Nerd Font}"
    local c="${THEME_COLORS[font_clock]:-JetBrainsMono Nerd Font}"
    local t="${THEME_COLORS[font_terminal]:-JetBrainsMono Nerd Font}"
    local g="${THEME_COLORS[font_gtk]:-JetBrainsMono Nerd Font}"
    local eh="${h//\\/\\\\}"; eh="${eh//\"/\\\"}"
    local eb="${b//\\/\\\\}"; eb="${eb//\"/\\\"}"
    local em="${m//\\/\\\\}"; em="${em//\"/\\\"}"
    local ec="${c//\\/\\\\}"; ec="${ec//\"/\\\"}"
    local et="${t//\\/\\\\}"; et="${et//\"/\\\"}"
    local eg="${g//\\/\\\\}"; eg="${eg//\"/\\\"}"

    printf '[roles]\nheading = "%s"\nbody = "%s"\nmono = "%s"\nclock = "%s"\n\n[apps]\nterminal = "%s"\ngtk = "%s"\n' \
        "$eh" "$eb" "$em" "$ec" "$et" "$eg" > "$tmp_out"
    chmod 644 "$tmp_out" 2>/dev/null || true
    mv -f "$tmp_out" "$out_path"
}

merge_theme_toml_to_shell() {
    local out_path="$1"
    shift
    local files=() f
    for f in "$@"; do
        [[ -r "$f" ]] && files+=("$f")
    done
    (( ${#files[@]} > 0 )) || return 0

    local out_dir out_base tmp_out
    out_dir="$(dirname "$out_path")"
    out_base="$(basename "$out_path")"
    mkdir -p "$out_dir"
    tmp_out="$(mktemp "${out_dir}/.${out_base}.XXXXXX")"

    awk '
        function trim(s) {
            sub(/^[[:space:]]+/, "", s)
            sub(/[[:space:]]+$/, "", s)
            return s
        }
        function strip_comment(line,    i, ch, in_dq, in_sq, esc, out) {
            in_dq = 0; in_sq = 0; esc = 0; out = ""
            for (i = 1; i <= length(line); i++) {
                ch = substr(line, i, 1)
                if (esc) { out = out ch; esc = 0; continue }
                if (ch == "\\" && in_dq) { out = out ch; esc = 1; continue }
                if (ch == "\"" && !in_sq) { in_dq = !in_dq; out = out ch; continue }
                if (ch == "\047" && !in_dq) { in_sq = !in_sq; out = out ch; continue }
                if (ch == "#" && !in_dq && !in_sq) break
                out = out ch
            }
            return out
        }
        function is_excluded(sec, key) {
            if (sec == "hyprland" && (key == "gaps_in" || key == "gaps_out" || key == "border_size" || key == "rounding" || key == "active_opacity" || key == "inactive_opacity" || key == "blur_enabled" || key == "blur_size" || key == "blur_passes" || key == "shadow_enabled")) return 1
            if (sec == "roles" || sec == "apps") return 1
            return 0
        }
        FNR == 1 { sec = "" }
        {
            line = trim(strip_comment($0))
            if (line == "") next
            if (line ~ /^\[[A-Za-z0-9_.-]+\]$/) {
                sec = substr(line, 2, length(line) - 2)
                if (!(sec in sec_seen) && sec != "roles" && sec != "apps") {
                    sec_seen[sec] = 1
                    sec_order[++sec_count] = sec
                }
                next
            }
            if (sec == "") next
            eq = index(line, "=")
            if (eq > 0) {
                k = trim(substr(line, 1, eq - 1))
                v = trim(substr(line, eq + 1))
                if (k == "" || is_excluded(sec, k)) next
                pk = sec SUBSEP k
                if (!(pk in key_seen)) {
                    key_seen[pk] = 1
                    sec_kcount[sec]++
                    sec_keys[sec, sec_kcount[sec]] = k
                }
                vals[pk] = v
            }
        }
        END {
            for (si = 1; si <= sec_count; si++) {
                s = sec_order[si]
                cnt = sec_kcount[s] + 0
                if (cnt == 0) continue
                if (si > 1) printf "\n"
                printf "[%s]\n", s
                for (ki = 1; ki <= cnt; ki++) {
                    k = sec_keys[s, ki]
                    printf "%s = %s\n", k, vals[s, k]
                }
            }
        }
    ' "${files[@]}" > "$tmp_out"
    chmod 644 "$tmp_out" 2>/dev/null || true
    mv -f "$tmp_out" "$out_path"
}

render_hypr_theme_lua() {
    local out_path="$1"
    shift
    local files=() f
    for f in "$@"; do
        [[ -r "$f" ]] && files+=("$f")
    done

    local out_dir out_base tmp_out
    out_dir="$(dirname "$out_path")"
    out_base="$(basename "$out_path")"
    mkdir -p "$out_dir"
    tmp_out="$(mktemp "${out_dir}/.${out_base}.XXXXXX")"

    if (( ${#files[@]} == 0 )); then
        printf '%s\n' '-- No per-theme Hyprland appearance overrides' > "$tmp_out"
        chmod 644 "$tmp_out" 2>/dev/null || true
        mv -f "$tmp_out" "$out_path"
        return 0
    fi

    local sec key val
    local -A hv=()
    while IFS=$'\t' read -r sec key val; do
        [[ "$sec" == "hyprland" ]] || continue
        case "$key" in
            active_opacity|inactive_opacity|blur_enabled|blur_size|blur_passes|shadow_enabled)
                hv["$key"]="$val"
                ;;
        esac
    done < <(_parse_ini_toml_pairs "${files[@]}")

    if (( ${#hv[@]} == 0 )); then
        printf '%s\n' '-- No per-theme Hyprland appearance overrides' > "$tmp_out"
        chmod 644 "$tmp_out" 2>/dev/null || true
        mv -f "$tmp_out" "$out_path"
        return 0
    fi

    local json_parts=() k v
    for k in active_opacity inactive_opacity blur_enabled blur_size blur_passes shadow_enabled; do
        [[ -n "${hv[$k]:-}" ]] || continue
        v="${hv[$k]}"
        json_parts+=("\"${k}\":${v}")
    done
    local IFS=,
    local json_meta="{${json_parts[*]}}"

    {
        printf -- '-- Auto-generated per-theme Hyprland appearance overrides\n'
        printf -- '-- hyprvibe-settings: %s\n' "$json_meta"
        printf 'hl.config({\n'
        if [[ -n "${hv[active_opacity]:-}" || -n "${hv[inactive_opacity]:-}" || -n "${hv[blur_enabled]:-}" || -n "${hv[blur_size]:-}" || -n "${hv[blur_passes]:-}" || -n "${hv[shadow_enabled]:-}" ]]; then
            printf '\tdecoration = {\n'
            [[ -n "${hv[active_opacity]:-}" ]] && printf '\t\tactive_opacity = %s,\n' "${hv[active_opacity]}"
            [[ -n "${hv[inactive_opacity]:-}" ]] && printf '\t\tinactive_opacity = %s,\n' "${hv[inactive_opacity]}"
            if [[ -n "${hv[blur_enabled]:-}" || -n "${hv[blur_size]:-}" || -n "${hv[blur_passes]:-}" ]]; then
                printf '\t\tblur = {\n'
                [[ -n "${hv[blur_enabled]:-}" ]] && printf '\t\t\tenabled = %s,\n' "${hv[blur_enabled]}"
                [[ -n "${hv[blur_size]:-}" ]] && printf '\t\t\tsize = %s,\n' "${hv[blur_size]}"
                [[ -n "${hv[blur_passes]:-}" ]] && printf '\t\t\tpasses = %s,\n' "${hv[blur_passes]}"
                printf '\t\t},\n'
            fi
            if [[ -n "${hv[shadow_enabled]:-}" ]]; then
                printf '\t\tshadow = {\n\t\t\tenabled = %s,\n\t\t},\n' "${hv[shadow_enabled]}"
            fi
            printf '\t},\n'
        fi
        printf '})\n'
    } > "$tmp_out"

    chmod 644 "$tmp_out" 2>/dev/null || true
    mv -f "$tmp_out" "$out_path"
}

get_theme_color() {
    local key="$1"
    local fallback="${2:-}"
    if [[ -n "${THEME_COLORS[$key]:-}" ]]; then
        printf "%s\n" "${THEME_COLORS[$key]}"
    elif [[ -n "$fallback" ]]; then
        printf "%s\n" "$fallback"
    else
        return 1
    fi
}

_write_theme_map() {
    local target_map="$1"
    local key val
    for key in "${!THEME_COLORS[@]}"; do
        [[ "$key" =~ ^[A-Za-z0-9_]+$ ]] || continue
        val="${THEME_COLORS[$key]}"
        val="${val//$'\r'/}"
        val="${val//$'\n'/}"
        printf '%s\t%s\n' "$key" "$val"
    done > "$target_map"
}

_render_template_awk() {
    local map_file="$1"
    local tpl_file="$2"
    local out_file="$3"
    # Literal hash-table token replacement for `{{ key }}`: zero sed/regex injection, zero Python overhead.
    awk -v mapfile="$map_file" '
        BEGIN {
            while ((getline line < mapfile) > 0) {
                t = index(line, "\t")
                if (t > 1) {
                    vals[substr(line, 1, t - 1)] = substr(line, t + 1)
                }
            }
            close(mapfile)
        }
        {
            s = $0
            out = ""
            while ((p = index(s, "{{ ")) > 0) {
                out = out substr(s, 1, p - 1)
                rest = substr(s, p + 3)
                q = index(rest, " }}")
                if (q > 1) {
                    k = substr(rest, 1, q - 1)
                    if (k in vals) {
                        out = out vals[k]
                    } else {
                        out = out "{{ " k " }}"
                    }
                    s = substr(rest, q + 3)
                } else {
                    out = out "{{ "
                    s = rest
                }
            }
            print out s
        }
    ' "$tpl_file" > "$out_file"
}

render_template() {
    local template_file="$1"
    local output_file="$2"
    local map_file="${3:-}"

    if [[ ! -f "$template_file" ]]; then
        echo "Error: Template not found: $template_file" >&2
        return 1
    fi

    local out_dir out_base tmp_out cleanup_map=0
    out_dir="$(dirname "$output_file")"
    out_base="$(basename "$output_file")"
    mkdir -p "$out_dir"

    if [[ -z "$map_file" || ! -f "$map_file" ]]; then
        map_file="$(mktemp)"
        cleanup_map=1
        _write_theme_map "$map_file"
    fi

    tmp_out="$(mktemp "${out_dir}/.${out_base}.XXXXXX")"
    if _render_template_awk "$map_file" "$template_file" "$tmp_out"; then
        chmod 644 "$tmp_out" 2>/dev/null || true
        mv -f "$tmp_out" "$output_file"
    else
        rm -f "$tmp_out"
        (( cleanup_map == 1 )) && rm -f "$map_file"
        return 1
    fi

    if (( cleanup_map == 1 )); then
        rm -f "$map_file"
    fi
    return 0
}

render_all_templates() {
    local templates_dir="$1"
    local output_dir="$2"

    if [[ ! -d "$templates_dir" ]]; then
        echo "Error: Templates directory not found: $templates_dir" >&2
        return 1
    fi

    mkdir -p "$output_dir"

    # Run inside a subshell so temp cleanup never clobbers the caller's EXIT/RETURN traps.
    (
        set -euo pipefail
        local map_file stage_dir
        map_file="$(mktemp)"
        stage_dir="$(mktemp -d "${output_dir}/.render.XXXXXX")"
        trap 'rm -rf "$map_file" "$stage_dir"' EXIT

        _write_theme_map "$map_file"

        shopt -s nullglob
        local tpls=("$templates_dir"/*.tpl)
        shopt -u nullglob

        if (( ${#tpls[@]} > 0 )); then
            # Render ALL templates in ONE single awk process (~3ms total, zero per-file forks)
            awk -v mapfile="$map_file" -v stagedir="$stage_dir" '
                BEGIN {
                    while ((getline line < mapfile) > 0) {
                        t = index(line, "\t")
                        if (t > 1) {
                            vals[substr(line, 1, t - 1)] = substr(line, t + 1)
                        }
                    }
                    close(mapfile)
                    cur_out = ""
                }
                FNR == 1 {
                    if (cur_out != "") close(cur_out)
                    fname = FILENAME
                    sub(/^.*\//, "", fname)
                    sub(/\.tpl$/, "", fname)
                    cur_out = stagedir "/" fname
                }
                {
                    s = $0
                    out = ""
                    while ((p = index(s, "{{ ")) > 0) {
                        out = out substr(s, 1, p - 1)
                        rest = substr(s, p + 3)
                        q = index(rest, " }}")
                        if (q > 1) {
                            k = substr(rest, 1, q - 1)
                            if (k in vals) {
                                out = out vals[k]
                            } else {
                                out = out "{{ " k " }}"
                            }
                            s = substr(rest, q + 3)
                        } else {
                            out = out "{{ "
                            s = rest
                        }
                    }
                    print out s > cur_out
                }
                END {
                    if (cur_out != "") close(cur_out)
                }
            ' "${tpls[@]}"
        fi

        local tpl filename out_name
        for tpl in "${tpls[@]}"; do
            filename="$(basename "$tpl")"
            out_name="${filename%.tpl}"
            chmod 644 "${stage_dir}/${out_name}" 2>/dev/null || true
        done

        for tpl in "${tpls[@]}"; do
            filename="$(basename "$tpl")"
            out_name="${filename%.tpl}"
            mv -f "${stage_dir}/${out_name}" "${output_dir}/${out_name}"
        done
    )
    return $?
}

contrast_text_on_hex() {
    local hex="${1#\#}"
    local dark_fg="${2:-#11111b}"
    local light_fg="${3:-#ffffff}"
    if [[ "$hex" =~ ^[0-9a-fA-F]{6}$ ]]; then
        local r=$(( 16#${hex:0:2} ))
        local g=$(( 16#${hex:2:2} ))
        local b=$(( 16#${hex:4:2} ))
        if (( 299 * r + 587 * g + 114 * b >= 145000 )); then
            printf '%s\n' "$dark_fg"
            return 0
        fi
    fi
    printf '%s\n' "$light_fg"
}

discover_librewolf_profiles() {
    local user_home="${1:-${USER_HOME:-$HOME}}"
    local cfg_home="${user_home}/.config"
    if [[ -n "${XDG_CONFIG_HOME:-}" && "${XDG_CONFIG_HOME%/}" == "${user_home%/}/"* ]]; then
        cfg_home="${XDG_CONFIG_HOME%/}"
    fi

    local -a roots=("${cfg_home}/librewolf/librewolf" "${user_home}/.config/librewolf/librewolf" "${user_home}/.librewolf")
    local -A seen_roots=() seen_profiles=()
    local root cand rel resolved

    for root in "${roots[@]}"; do
        [[ -d "$root" && -z "${seen_roots[$root]:-}" ]] || continue
        seen_roots["$root"]=1

        if [[ -r "${root}/installs.ini" ]]; then
            while IFS= read -r rel; do
                rel="${rel%$'\r'}"
                [[ -n "$rel" ]] || continue
                cand="${rel}"
                [[ "$cand" == /* ]] || cand="${root}/${rel}"
                if [[ -d "$cand" ]]; then
                    resolved="$(realpath -m "$cand" 2>/dev/null || printf '%s' "$cand")"
                    if [[ -z "${seen_profiles[$resolved]:-}" ]]; then
                        seen_profiles["$resolved"]=1
                        printf '%s\n' "$cand"
                    fi
                fi
            done < <(awk -F= '/^[[:space:]]*Default[[:space:]]*=/{ gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2); print $2 }' "${root}/installs.ini")
        fi

        if [[ -r "${root}/profiles.ini" ]]; then
            while IFS=$'\t' read -r is_rel ppath; do
                ppath="${ppath%$'\r'}"
                [[ -n "$ppath" ]] || continue
                if [[ "$is_rel" == "0" || "$ppath" == /* ]]; then
                    cand="$ppath"
                else
                    cand="${root}/${ppath}"
                fi
                if [[ -d "$cand" ]]; then
                    resolved="$(realpath -m "$cand" 2>/dev/null || printf '%s' "$cand")"
                    if [[ -z "${seen_profiles[$resolved]:-}" ]]; then
                        seen_profiles["$resolved"]=1
                        printf '%s\n' "$cand"
                    fi
                fi
            done < <(
                awk '
                    function flush_sec() {
                        if (in_prof && path_v != "") {
                            printf "%s\t%s\n", (rel_v == "" ? "1" : rel_v), path_v
                        }
                        in_prof = 0; rel_v = "1"; path_v = ""
                    }
                    /^[[:space:]]*\[/ {
                        flush_sec()
                        in_prof = ($0 ~ /^[[:space:]]*\[Profile/)
                        next
                    }
                    in_prof && /^[[:space:]]*IsRelative[[:space:]]*=/ {
                        v = $0; sub(/^[^=]*=/, "", v); gsub(/^[[:space:]]+|[[:space:]]+$/, "", v); rel_v = v
                    }
                    in_prof && /^[[:space:]]*Path[[:space:]]*=/ {
                        v = $0; sub(/^[^=]*=/, "", v); gsub(/^[[:space:]]+|[[:space:]]+$/, "", v); path_v = v
                    }
                    END { flush_sec() }
                ' "${root}/profiles.ini"
            )
        fi
    done
}

_fallback_librewolf_tokens_css() {
    cat << 'EOF'
/* Auto-generated fallback by HyprVibe theme engine. */
:root {
    --hv-bg: #000000;
    --hv-dark-bg: #0d0d0d;
    --hv-darker-bg: #080808;
    --hv-light-bg: #1e1e1e;
    --hv-fg: #b0b0b0;
    --hv-dark-fg: #737373;
    --hv-bright-fg: #f5f5f5;
    --hv-accent: #8f8f8f;
    --hv-on-accent: #f5f5f5;
    --hv-selection: #2e2e2e;
    --hv-muted: #6e6e6e;
    --hv-red: #cc241d;
    --hv-yellow: #d79921;
    --hv-green: #98971a;
    --hv-cyan: #689d6a;
    --hv-blue: #458588;
    --hv-magenta: #b16286;

    --hv-font-ui: "JetBrainsMono Nerd Font", sans-serif;
    --hv-font-mono: "JetBrainsMono Nerd Font", monospace;
    --hv-radius: 0px;
    --hv-ctrl-radius: 0px;
    --hv-small-radius: 0px;
    --hv-pill-radius: 0px;
    --hv-scheme: dark;
    color-scheme: dark;
}
EOF
}

_install_managed_librewolf_css() {
    local tpl_file="$1"
    local tokens_file="$2"
    local dst_file="$3"

    [[ -r "$tpl_file" ]] || return 0
    local dst_dir dst_base tmp_out
    dst_dir="$(dirname "$dst_file")"
    dst_base="$(basename "$dst_file")"

    if [[ -L "$dst_file" ]]; then
        rm -f "$dst_file"
    elif [[ -e "$dst_file" ]]; then
        if ! grep -qE 'Managed by HyprVibe|@import "hyprvibe-tokens\.css";' "$dst_file" 2>/dev/null; then
            mv -f "$dst_file" "${dst_file}.hyprvibe_bak_$(date +%Y%m%d_%H%M%S)"
        fi
    fi

    tmp_out="$(mktemp "${dst_dir}/.${dst_base}.XXXXXX")"
    {
        printf '/* Managed by HyprVibe theme engine. Do not edit directly. */\n'
        if [[ -r "$tokens_file" ]]; then
            cat "$tokens_file"
        else
            _fallback_librewolf_tokens_css
        fi
        printf '\n'
        sed '/^@import "hyprvibe-tokens\.css";/d' "$tpl_file"
    } > "$tmp_out"
    chmod 644 "$tmp_out" 2>/dev/null || true
    mv -f "$tmp_out" "$dst_file"
}

link_librewolf_profile_files() {
    local templates_dir="$1"
    local state_dir="$2"
    local user_home="${3:-${USER_HOME:-$HOME}}"

    [[ -d "$templates_dir" ]] || return 0

    local tokens_file="${state_dir}/librewolf-tokens.css"
    local prof_dir chrome_dir name src dst tmp_tok
    while IFS= read -r prof_dir; do
        [[ -d "$prof_dir" ]] || continue
        chrome_dir="${prof_dir}/chrome"
        mkdir -p "$chrome_dir"

        for name in userChrome.css userContent.css; do
            src="${templates_dir}/${name}"
            dst="${chrome_dir}/${name}"
            _install_managed_librewolf_css "$src" "$tokens_file" "$dst"
        done

        dst="${chrome_dir}/hyprvibe-tokens.css"
        if [[ -L "$dst" ]]; then
            rm -f "$dst"
        fi
        tmp_tok="$(mktemp "${chrome_dir}/.hyprvibe-tokens.css.XXXXXX")"
        if [[ -r "$tokens_file" ]]; then
            cp -f "$tokens_file" "$tmp_tok"
        else
            _fallback_librewolf_tokens_css > "$tmp_tok"
        fi
        chmod 644 "$tmp_tok" 2>/dev/null || true
        mv -f "$tmp_tok" "$dst"
    done < <(discover_librewolf_profiles "$user_home")
}

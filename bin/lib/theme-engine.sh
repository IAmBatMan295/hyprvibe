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
    while IFS='=' read -r key value; do
        # Strip spaces and quotes from key
        key="${key//[\"\' ]/}"
        [[ -n "$key" && "$key" != \#* ]] || continue

        if [[ "$value" == *[\"\']* ]]; then
            value="${value#*[\"\']}"
            value="${value%%[\"\']*}"
        else
            value="${value#"${value%%[![:space:]]*}"}"
            value="${value%"${value##*[![:space:]]}"}"
        fi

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

    # Generate _strip and _rgb versions for every color
    local k v
    for k in "${!THEME_COLORS[@]}"; do
        [[ "$k" == font_* ]] && continue
        v="${THEME_COLORS[$k]}"
        THEME_COLORS["${k}_strip"]="${v#\#}"
        if [[ "$v" =~ ^#[0-9A-Fa-f]{6}$ ]]; then
            THEME_COLORS["${k}_rgb"]="$(hex_to_rgb "$v")"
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
            gaps_in|gaps_out|border_size|rounding|active_opacity|inactive_opacity|blur_enabled|blur_size|blur_passes|shadow_enabled)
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
    for k in gaps_in gaps_out border_size rounding active_opacity inactive_opacity blur_enabled blur_size blur_passes shadow_enabled; do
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
        if [[ -n "${hv[gaps_in]:-}" || -n "${hv[gaps_out]:-}" || -n "${hv[border_size]:-}" ]]; then
            printf '\tgeneral = {\n'
            [[ -n "${hv[gaps_in]:-}" ]] && printf '\t\tgaps_in = %s,\n' "${hv[gaps_in]}"
            [[ -n "${hv[gaps_out]:-}" ]] && printf '\t\tgaps_out = %s,\n' "${hv[gaps_out]}"
            [[ -n "${hv[border_size]:-}" ]] && printf '\t\tborder_size = %s,\n' "${hv[border_size]}"
            printf '\t},\n'
        fi
        if [[ -n "${hv[rounding]:-}" || -n "${hv[active_opacity]:-}" || -n "${hv[inactive_opacity]:-}" || -n "${hv[blur_enabled]:-}" || -n "${hv[blur_size]:-}" || -n "${hv[blur_passes]:-}" || -n "${hv[shadow_enabled]:-}" ]]; then
            printf '\tdecoration = {\n'
            [[ -n "${hv[rounding]:-}" ]] && printf '\t\trounding = %s,\n' "${hv[rounding]}"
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

escape_sed_repl() {
    local s="$1"
    s="${s//\\/\\\\}"
    s="${s//&/\\&}"
    s="${s//|/\\|}"
    printf '%s' "$s"
}

_write_sed_script() {
    local target_script="$1"
    local key escaped
    : > "$target_script"
    for key in "${!THEME_COLORS[@]}"; do
        escaped="$(escape_sed_repl "${THEME_COLORS[$key]}")"
        printf 's|{{ %s }}|%s|g\n' "$key" "$escaped" >> "$target_script"
    done
}

render_template() {
    local template_file="$1"
    local output_file="$2"
    local sed_script="${3:-}"

    if [[ ! -f "$template_file" ]]; then
        echo "Error: Template not found: $template_file" >&2
        return 1
    fi

    local out_dir out_base tmp_out cleanup_script=0
    out_dir="$(dirname "$output_file")"
    out_base="$(basename "$output_file")"
    mkdir -p "$out_dir"

    if [[ -z "$sed_script" || ! -f "$sed_script" ]]; then
        sed_script="$(mktemp)"
        cleanup_script=1
        _write_sed_script "$sed_script"
    fi

    tmp_out="$(mktemp "${out_dir}/.${out_base}.XXXXXX")"
    if sed -f "$sed_script" "$template_file" > "$tmp_out"; then
        chmod 644 "$tmp_out" 2>/dev/null || true
        mv -f "$tmp_out" "$output_file"
    else
        rm -f "$tmp_out"
        (( cleanup_script == 1 )) && rm -f "$sed_script"
        return 1
    fi

    if (( cleanup_script == 1 )); then
        rm -f "$sed_script"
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
        local sed_script stage_dir
        sed_script="$(mktemp)"
        stage_dir="$(mktemp -d "${output_dir}/.render.XXXXXX")"
        trap 'rm -rf "$sed_script" "$stage_dir"' EXIT

        _write_sed_script "$sed_script"

        local tpl filename out_name
        shopt -s nullglob
        local tpls=("$templates_dir"/*.tpl)
        shopt -u nullglob

        for tpl in "${tpls[@]}"; do
            filename="$(basename "$tpl")"
            out_name="${filename%.tpl}"
            sed -f "$sed_script" "$tpl" > "${stage_dir}/${out_name}"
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

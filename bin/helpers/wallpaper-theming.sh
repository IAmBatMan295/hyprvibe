#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Title: Wallpaper Theming
# Description: Interactive wallpaper color recoloring using lutgen and Hyprland
# ==============================================================================

HELPER_TITLE="Wallpaper Theming"
HELPER_ICON=""
HELPER_ORDER=10

REAL_SCRIPT="$(readlink -f "${BASH_SOURCE[0]}")"
ROOT_DIR="$(cd -- "$(dirname -- "${REAL_SCRIPT}")/../.." && pwd)"
# shellcheck source=../lib/helper-ui.sh
source "${ROOT_DIR}/bin/lib/helper-ui.sh"

helper_maybe_spawn_window "$0" "--inner --headless" "$@"

# Dynamically discover all themes from repo and user config directories.
# Every theme supplies its own wallpaper.palette (no lutgen built-in presets).
THEMES_DIR="${THEMES_DIR:-${ROOT_DIR}/themes}"
USER_THEMES_DIR="${USER_THEMES_DIR:-${HOME}/.config/hyprvibe/themes}"
STATE_DIR="${STATE_DIR:-${HOME}/.local/state/hyprvibe/current}"
WORK_TMP="$(mktemp -d "${TMPDIR:-/tmp}/hyprvibe-theming.XXXXXX")"
trap 'rm -rf "$WORK_TMP"' EXIT

_THEME_ENGINE_LIB="${ROOT_DIR}/bin/lib/theme-engine.sh"
if [[ -r "$_THEME_ENGINE_LIB" ]]; then
    # shellcheck disable=SC1090
    source "$_THEME_ENGINE_LIB"
fi

format_title() {
    if declare -F format_theme_title >/dev/null 2>&1; then
        format_theme_title "$1"
        return 0
    fi
    local name="$1"
    local spaced="${name//[-_]/ }"
    local word out=""
    for word in $spaced; do
        word="${word,,}"
        out+="${out:+ }${word^}"
    done
    printf '%s' "$out"
}

extract_palette_hexes() {
    local pfile="$1"
    [[ -r "$pfile" ]] || return 1
    local raw stripped hex
    local -A seen=()
    while IFS= read -r raw || [[ -n "$raw" ]]; do
        raw="${raw#"${raw%%[![:space:]]*}"}"
        [[ -z "$raw" || "${raw:0:1}" == "#" && ! "$raw" =~ ^#[0-9a-fA-F]{6}([[:space:]]|$) ]] && continue
        if [[ "$raw" =~ ^(#[0-9a-fA-F]{6})([[:space:]]|$) ]]; then
            hex="${BASH_REMATCH[1],,}"
            if [[ -z "${seen[$hex]:-}" ]]; then
                seen["$hex"]=1
                printf '%s\n' "$hex"
            fi
        fi
    done < "$pfile"
}

ACTIVE_THEME=""
if [[ -r "${STATE_DIR}/theme.name" ]]; then
    ACTIVE_THEME="$(tr -d '[:space:]' < "${STATE_DIR}/theme.name")"
fi

PALETTES=()
PALETTE_COLORS=()
PALETTE_SLUGS=()
PALETTE_NAMES=()
PALETTE_FILES=()
declare -A SEEN_THEMES=()

for tdir in "$THEMES_DIR" "$USER_THEMES_DIR"; do
    [[ -d "$tdir" ]] || continue
    for tpath in "$tdir"/*; do
        [[ -d "$tpath" && -f "$tpath/colors.toml" ]] || continue
        tname="$(basename "$tpath")"
        [[ -n "${SEEN_THEMES[$tname]:-}" ]] && continue
        SEEN_THEMES["$tname"]=1

        title="$(format_title "$tname")"
        pfile="$tpath/wallpaper.palette"
        hex_colors=()
        if [[ -r "$pfile" ]]; then
            mapfile -t hex_colors < <(extract_palette_hexes "$pfile")
        fi

        PALETTES+=("${tname}|${title}")
        PALETTE_SLUGS+=("$tname")
        PALETTE_NAMES+=("$tname")
        PALETTE_FILES+=("$pfile")
        PALETTE_COLORS+=("${hex_colors[*]}")
    done
done

generate_hald_clut() {
    local slug="$1"
    local idx="$2"
    local lut_out="$3"

    local pfile="${PALETTE_FILES[$idx]:-}"
    read -r -a custom_cols <<< "${PALETTE_COLORS[$idx]:-}"
    if (( ${#custom_cols[@]} == 0 )); then
        printf 'Missing or empty wallpaper.palette for theme '\''%s'\'' (%s)\n' "$slug" "${pfile:-unknown}" >&2
        return 1
    fi

    # Pure 1-to-1 RGB Hald CLUT (zero spatial sharpening, blurring, or resizing).
    # -R: Gaussian RBF color-space interpolation
    # -s=192 -n=12: Tighter palette fidelity with smooth transitions (p99 adj jump <= 3)
    # -l=16: Full 256^3 8-bit sRGB lookup table (zero LUT quantization), built once per batch
    # -P: Preserve original pixel luminosity (faithful brightness and contrast)
    lutgen generate -R -s=192 -n=12 -l=16 -P -o "$lut_out" -- "${custom_cols[@]}" && [[ -s "$lut_out" ]]
}

apply_lutgen_atomic() {
    local lut_file="$1"
    local infile="$2"
    local outfile="$3"
    local worker_id="${4:-0}"

    # Always write lossless PNG so JPEG/WebP inputs are never degraded by re-compression
    local tmp_out="${WORK_TMP}/render_${worker_id}_${RANDOM}.png"
    local rc=1
    lutgen apply --hald-clut "$lut_file" "$infile" -o "$tmp_out" && rc=0 || rc=$?

    if (( rc == 0 )) && [[ -s "$tmp_out" ]]; then
        mv -f "$tmp_out" "$outfile"
        return 0
    fi
    rm -f "$tmp_out"
    return 1
}

# ------------------------------------------------------------------------------
# Safe Filename Generator (Non-destructive, always lossless .png output)
# Automatically adds theme suffix and (copy) / (copy N) if file already exists
# ------------------------------------------------------------------------------
declare -A RESERVED_TARGETS=()

get_safe_target_path() {
    local dest_dir="$1"
    local orig_file="$2"
    local palette="$3"

    local base
    base=$(basename "$orig_file")
    local name="${base%.*}"
    local ext="png"

    local target="${dest_dir}/${name}_${palette}.${ext}"
    local count=1

    while [[ -e "$target" || -n "${RESERVED_TARGETS[$target]:-}" ]]; do
        if [[ $count -eq 1 ]]; then
            target="${dest_dir}/${name}_${palette} (copy).${ext}"
        else
            target="${dest_dir}/${name}_${palette} (copy ${count}).${ext}"
        fi
        ((count++)) || true
    done
    printf '%s\n' "$target"
}

# ------------------------------------------------------------------------------
# Headless / Batch processing support (for tests & scripting)
# ------------------------------------------------------------------------------
if [[ "${1:-}" == "--headless" ]]; then
    HELPER_HEADLESS=true
    shift
    HEADLESS_PALETTE_INDEX=""
    HEADLESS_FILES=()
    HEADLESS_OUT_DIR=""

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --palette)
                [[ $# -ge 2 && "$2" != --* ]] || helper_fail "Missing value for --palette"
                HEADLESS_PALETTE_INDEX="$2"
                shift 2
                ;;
            --files)
                shift
                while [[ $# -gt 0 && "$1" != --* ]]; do
                    HEADLESS_FILES+=("$1")
                    shift
                done
                ;;
            --out-dir)
                [[ $# -ge 2 && "$2" != --* ]] || helper_fail "Missing value for --out-dir"
                HEADLESS_OUT_DIR="$2"
                shift 2
                ;;
            *)
                helper_fail "Unknown option: $1"
                ;;
        esac
    done

    [[ -n "$HEADLESS_PALETTE_INDEX" ]] || helper_fail "--palette is required in --headless mode"
    [[ -n "$HEADLESS_OUT_DIR" ]] || helper_fail "--out-dir is required in --headless mode"
    (( ${#HEADLESS_FILES[@]} > 0 )) || helper_fail "--files requires at least one image path"
    (( ${#PALETTES[@]} > 0 )) || helper_fail "No theme palettes discovered under $THEMES_DIR"
    command -v lutgen >/dev/null 2>&1 || helper_fail "'lutgen' is not installed or not in PATH."

    IDX=-1
    if [[ "$HEADLESS_PALETTE_INDEX" =~ ^[0-9]+$ ]]; then
        if (( HEADLESS_PALETTE_INDEX >= 1 && HEADLESS_PALETTE_INDEX <= ${#PALETTES[@]} )); then
            IDX=$((HEADLESS_PALETTE_INDEX - 1))
        fi
    else
        for i in "${!PALETTES[@]}"; do
            if [[ "${PALETTE_SLUGS[$i]}" == "$HEADLESS_PALETTE_INDEX" || "${PALETTE_NAMES[$i]}" == "$HEADLESS_PALETTE_INDEX" || "${PALETTES[$i]%%|*}" == "$HEADLESS_PALETTE_INDEX" ]]; then
                IDX=$i
                break
            fi
        done
    fi

    if (( IDX < 0 || IDX >= ${#PALETTES[@]} )); then
        helper_fail "Unknown palette '${HEADLESS_PALETTE_INDEX}'"
    fi

    PALETTE_DATA="${PALETTES[$IDX]}"
    PALETTE_SLUG="${PALETTE_DATA%%|*}"
    PALETTE_NAME="${PALETTE_DATA##*|}"
    if [[ -z "${PALETTE_COLORS[$IDX]:-}" ]]; then
        helper_fail "Missing or empty wallpaper.palette for '${PALETTE_SLUG}' (${PALETTE_FILES[$IDX]:-unknown})"
    fi

    LUT_FILE="${WORK_TMP}/hald_clut.png"
    if ! generate_hald_clut "$PALETTE_SLUG" "$IDX" "$LUT_FILE" >/dev/null 2>&1; then
        helper_fail "Failed to generate Hald CLUT for '${PALETTE_SLUG}'"
    fi

    MAX_JOBS=$(nproc 2>/dev/null || echo 4)
    STATUS_FILE="${WORK_TMP}/status.log"
    : > "$STATUS_FILE"
    mkdir -p "$HEADLESS_OUT_DIR"
    running=0
    job_seq=0
    RESERVED_TARGETS=()

    for f in "${HEADLESS_FILES[@]}"; do
        if [[ -f "$f" ]]; then
            target_path=$(get_safe_target_path "$HEADLESS_OUT_DIR" "$f" "$PALETTE_SLUG")
            RESERVED_TARGETS["$target_path"]=1
            ((job_seq++)) || true
            (
                if apply_lutgen_atomic "$LUT_FILE" "$f" "$target_path" "$job_seq" >/dev/null 2>&1; then
                    echo 0 >> "$STATUS_FILE"
                else
                    echo 1 >> "$STATUS_FILE"
                fi
            ) &
            ((running++)) || true

            if (( running >= MAX_JOBS )); then
                wait -n 2>/dev/null || true
                ((running--)) || true
            fi
        else
            echo 1 >> "$STATUS_FILE"
        fi
    done

    while (( running > 0 )); do
        wait -n 2>/dev/null || true
        ((running--)) || true
    done

    COUNT=$(grep -c "^0$" "$STATUS_FILE" 2>/dev/null || true)
    FAIL_COUNT=$(grep -c "^1$" "$STATUS_FILE" 2>/dev/null || true)
    if (( COUNT == 0 || FAIL_COUNT > 0 )); then
        helper_fail "Themed ${COUNT} wallpaper(s) (${FAIL_COUNT} failed) ($PALETTE_NAME)"
    fi
    helper_notify normal "Successfully themed $COUNT wallpaper(s) ($PALETTE_NAME)"
    exit 0
fi

# ------------------------------------------------------------------------------
# Interactive Menu
# ------------------------------------------------------------------------------
clear 2>/dev/null || true
helper_print_title
helper_enable_error_pause

if (( ${#PALETTES[@]} == 0 )); then
    helper_fail "No theme palettes discovered in ${THEMES_DIR}."
fi

echo "  Select Palette:"
for i in "${!PALETTES[@]}"; do
    num=$((i + 1))
    name="${PALETTES[$i]##*|}"
    tag=""
    [[ "${PALETTE_SLUGS[$i]}" == "$ACTIVE_THEME" ]] && tag=" (active)"
    [[ -z "${PALETTE_COLORS[$i]:-}" ]] && tag+=" [missing wallpaper.palette]"
    echo "    $num) ${name}${tag}"
done
echo "    q) Quit"
echo ""

read -rp "  Choice [1-${#PALETTES[@]}]: " choice || exit 0

if [[ "$choice" =~ ^[qQ]$ ]]; then
    echo "  Exiting."
    exit 0
fi

if ! [[ "$choice" =~ ^[0-9]+$ ]] || (( choice < 1 || choice > ${#PALETTES[@]} )); then
    helper_fail "Invalid choice '${choice}'."
fi

SELECTED_IDX=$((choice - 1))
SELECTED_PALETTE="${PALETTES[$SELECTED_IDX]%%|*}"
SELECTED_NAME="${PALETTES[$SELECTED_IDX]##*|}"
SELECTED_SLUG="${PALETTE_NAMES[$SELECTED_IDX]}"
if [[ -z "${PALETTE_COLORS[$SELECTED_IDX]:-}" ]]; then
    helper_fail "Missing or empty wallpaper.palette for '${SELECTED_SLUG}' (${PALETTE_FILES[$SELECTED_IDX]:-unknown})."
fi

echo ""
echo "  Selected: $SELECTED_NAME ($SELECTED_PALETTE)"
echo "  Opening file picker for input wallpapers..."

# ------------------------------------------------------------------------------
# File Picker (Zenity Multi-file)
# ------------------------------------------------------------------------------
if ! command -v zenity >/dev/null 2>&1; then
    helper_fail "'zenity' is required for interactive file selection."
fi
if ! command -v lutgen >/dev/null 2>&1; then
    helper_fail "'lutgen' is not installed or not in PATH."
fi

RAW_FILES=$(zenity --file-selection --multiple --separator="|" \
    --title="Wallpaper Theming - Select Wallpapers" \
    --filename="$HOME/Pictures/" \
    --file-filter="Images (*.png, *.jpg, *.jpeg, *.webp, *.avif) | *.png *.jpg *.jpeg *.webp *.avif *.PNG *.JPG *.JPEG *.WEBP *.AVIF" \
    2>/dev/null || true)

if [[ -z "$RAW_FILES" ]]; then
    echo "  No files selected. Cancelled."
    helper_wait_for_q "  Press 'q' to close..."
    exit 0
fi

IFS="|" read -r -a INPUT_FILES <<< "$RAW_FILES"
echo "  Selected ${#INPUT_FILES[@]} file(s)."
echo ""
echo "  Opening directory picker for destination..."

# ------------------------------------------------------------------------------
# Destination Directory Picker (Zenity Directory)
# ------------------------------------------------------------------------------
DEFAULT_DEST="$HOME/Pictures/Wallpapers/"
if [[ -n "${SELECTED_SLUG:-}" ]]; then
    mkdir -p "$HOME/Pictures/Wallpapers/${SELECTED_SLUG}" 2>/dev/null || true
    DEFAULT_DEST="$HOME/Pictures/Wallpapers/${SELECTED_SLUG}/"
fi
DEST_DIR=$(zenity --file-selection --directory \
    --title="Wallpaper Theming - Select Target Directory" \
    --filename="$DEFAULT_DEST" \
    2>/dev/null || true)

if [[ -z "$DEST_DIR" ]]; then
    echo "  No destination directory selected. Cancelled."
    helper_wait_for_q "  Press 'q' to close..."
    exit 0
fi

mkdir -p "$DEST_DIR"

# ------------------------------------------------------------------------------
# Process with lutgen (Zenity GUI progress bar, parallel workers)
# ------------------------------------------------------------------------------
TOTAL_FILES=${#INPUT_FILES[@]}
MAX_JOBS=$(nproc 2>/dev/null || echo 4)
STATUS_FILE="${WORK_TMP}/status.log"
: > "$STATUS_FILE"

clear 2>/dev/null || true
helper_print_title
echo "  Theming $TOTAL_FILES wallpaper(s) ($SELECTED_NAME, lossless PNG, ${MAX_JOBS}x)..."
echo "  Generating full 24-bit sRGB Hald CLUT..."
echo ""

LUT_FILE="${WORK_TMP}/hald_clut.png"
if ! generate_hald_clut "$SELECTED_PALETTE" "$SELECTED_IDX" "$LUT_FILE" >/dev/null 2>&1; then
    helper_fail "Failed to generate Hald CLUT for '${SELECTED_PALETTE}'."
fi

(
    running=0
    completed=0
    job_seq=0
    RESERVED_TARGETS=()
    for img in "${INPUT_FILES[@]}"; do
        if [[ ! -f "$img" ]]; then
            ((completed++)) || true
            continue
        fi

        target_file=$(get_safe_target_path "$DEST_DIR" "$img" "$SELECTED_PALETTE")
        RESERVED_TARGETS["$target_file"]=1
        ((job_seq++)) || true
        (
            if apply_lutgen_atomic "$LUT_FILE" "$img" "$target_file" "$job_seq" >/dev/null 2>&1; then
                echo 0 >> "$STATUS_FILE"
            else
                echo 1 >> "$STATUS_FILE"
            fi
        ) &
        ((running++)) || true

        if (( running >= MAX_JOBS )); then
            wait -n 2>/dev/null || true
            ((running--)) || true
            ((completed++)) || true
            pct=$(( completed * 100 / TOTAL_FILES ))
            echo "$pct"
            echo "# Theming wallpapers ($completed of $TOTAL_FILES)..."
        fi
    done

    while (( running > 0 )); do
        wait -n 2>/dev/null || true
        ((running--)) || true
        ((completed++)) || true
        pct=$(( completed * 100 / TOTAL_FILES ))
        echo "$pct"
        echo "# Theming wallpapers ($completed of $TOTAL_FILES)..."
    done
) | zenity --progress \
    --title="Wallpaper Theming" \
    --text="Theming wallpapers..." \
    --percentage=0 \
    --auto-close \
    --no-cancel 2>/dev/null || true

SUCCESS_COUNT=$(grep -c "^0$" "$STATUS_FILE" 2>/dev/null || true)
FAIL_COUNT=$(grep -c "^1$" "$STATUS_FILE" 2>/dev/null || true)

if (( FAIL_COUNT > 0 )); then
    echo "  ⚠ Completed with ${SUCCESS_COUNT} succeeded and ${FAIL_COUNT} failed."
    helper_notify normal "Themed ${SUCCESS_COUNT} wallpaper(s) (${FAIL_COUNT} failed)"
else
    echo "  ✅ Successfully themed ${SUCCESS_COUNT} wallpaper(s) with ${SELECTED_NAME}."
    helper_notify normal "Successfully themed $SUCCESS_COUNT wallpaper(s) with $SELECTED_NAME"
fi
helper_wait_for_q "  Press 'q' to close..."

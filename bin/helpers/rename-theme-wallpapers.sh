#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Title: Rename Theme Wallpapers
# Description: Helper script to standardize theme wallpapers to <theme>-<index>.<ext>
# ==============================================================================

HELPER_TITLE="Rename Theme Wallpapers"
HELPER_ICON=""
HELPER_ORDER=30

REAL_SCRIPT="$(readlink -f "${BASH_SOURCE[0]}")"
ROOT_DIR="$(cd -- "$(dirname -- "${REAL_SCRIPT}")/../.." && pwd)"
# shellcheck source=../lib/helper-ui.sh
source "${ROOT_DIR}/bin/lib/helper-ui.sh"

THEMES_DIR="${THEMES_DIR:-${ROOT_DIR}/themes}"

# Validate CLI args before spawning a floating terminal window
AUTO_YES=false
_ARGS=("$@")
while (( $# > 0 )); do
    case "$1" in
        --yes|-y|--headless)
            AUTO_YES=true
            HELPER_HEADLESS=true
            shift
            ;;
        --themes-dir)
            [[ $# -ge 2 ]] || helper_fail "Missing directory path after --themes-dir"
            THEMES_DIR="$2"
            shift 2
            ;;
        --inner)
            shift
            ;;
        -h|--help)
            echo "Usage: $(basename "$0") [--yes|-y|--headless] [--themes-dir <dir>]"
            exit 0
            ;;
        *)
            echo "Error: Unknown option: $1" >&2
            echo "Usage: $(basename "$0") [--yes|-y|--headless] [--themes-dir <dir>]" >&2
            exit 2
            ;;
    esac
done

helper_maybe_spawn_window "$0" "--inner --headless --yes -y" "${_ARGS[@]}"

if [[ "$AUTO_YES" != "true" ]]; then
    clear 2>/dev/null || true
    helper_print_title
fi
helper_enable_error_pause

if [[ ! -d "$THEMES_DIR" ]]; then
    helper_fail "themes directory not found at $THEMES_DIR"
fi

if [[ "$AUTO_YES" != "true" ]]; then
    echo "  Standardize theme wallpapers to <theme>-<index>.<ext>?"
    echo ""
    read -rp "  Proceed? [Y/n]: " response || exit 0
    response="${response:-Y}"
    if [[ "$response" =~ ^[qQ]$ ]] || [[ ! "$response" =~ ^[Yy]$ ]]; then
        echo ""
        echo "  Aborted."
        helper_wait_for_q "  Press 'q' to close..."
        exit 0
    fi
    echo ""
fi

echo "  Validating theme backgrounds before renaming..."
echo ""

declare -a invalid_entries=()
declare -a theme_names=()
shopt -s nullglob
for tdir in "$THEMES_DIR"/*; do
    [[ -d "$tdir" ]] || continue
    bg_dir="${tdir}/backgrounds"
    [[ -d "$bg_dir" ]] || continue
    theme_names+=("$(basename "$tdir")")
    for entry in "$bg_dir"/*; do
        [[ -e "$entry" ]] || continue
        if [[ ! -f "$entry" ]]; then
            invalid_entries+=("$entry")
            continue
        fi
        ext="${entry##*.}"
        case "${ext,,}" in
            jpg|jpeg|png|webp) ;;
            *) invalid_entries+=("$entry") ;;
        esac
    done
done
shopt -u nullglob

if (( ${#invalid_entries[@]} > 0 )); then
    echo "  Non-image file(s) detected in theme backgrounds:" >&2
    for bad in "${invalid_entries[@]}"; do
        echo "    - ${bad}" >&2
    done
    echo "  Aborting before renaming any files." >&2
    helper_fail "Non-image file(s) found in theme backgrounds; nothing was renamed."
fi

total=0
mapfile -t sorted_themes < <(printf '%s\n' "${theme_names[@]}" | LC_ALL=C sort)
for theme in "${sorted_themes[@]}"; do
    [[ -n "$theme" ]] || continue
    bg_dir="${THEMES_DIR}/${theme}/backgrounds"
    mapfile -t files < <(
        shopt -s nullglob
        for f in "$bg_dir"/*; do
            [[ -f "$f" ]] && basename "$f"
        done | LC_ALL=C sort
    )
    (( ${#files[@]} == 0 )) && continue

    echo "  [${theme}] Renaming ${#files[@]} wallpaper(s)..."

    # Phase 1: Temporary names to prevent collision
    declare -a temp_paths=()
    declare -a temp_exts=()
    idx=0
    for fname in "${files[@]}"; do
        idx=$((idx + 1))
        ext=".${fname##*.}"
        temp_path="${bg_dir}/__tmp_renaming_${theme}_${idx}${ext}"
        mv -f -- "${bg_dir}/${fname}" "$temp_path"
        temp_paths+=("$temp_path")
        temp_exts+=("$ext")
    done

    # Phase 2: Standardized names
    for i in "${!temp_paths[@]}"; do
        final_path="${bg_dir}/${theme}-$((i + 1))${temp_exts[$i]}"
        mv -f -- "${temp_paths[$i]}" "$final_path"
        total=$((total + 1))
    done
done

printf '\n  %b[✓]%b All %d theme wallpapers standardized successfully.\n' "${CLR_GREEN}" "${CLR_RESET}" "$total"

helper_notify normal "Successfully standardized theme wallpapers"
helper_wait_for_q "  Press 'q' to close..."

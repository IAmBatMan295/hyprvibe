#!/usr/bin/env bash
set -euo pipefail

if ! command -v cliphist >/dev/null 2>&1; then
    notify-send -u critical "Clipboard Menu" "cliphist is not installed" 2>/dev/null || true
    exit 1
fi

HISTORY_SNAPSHOT="$(cliphist list | head -n 50 || true)"
MENU_TSV=""

if [[ -n "$HISTORY_SNAPSHOT" ]]; then
    # Structured TSV: opaque cliphist ID in col 1, clean display label in col 2 (zero whitespace mangling)
    MENU_TSV="$(printf '%s\n' "$HISTORY_SNAPSHOT" | awk -F'\t' '{
        id = $1
        body = substr($0, length(id) + 2)
        gsub(/\r/, "", body)
        gsub(/\[\[ binary data /, "[", body)
        gsub(/ \]\]/, "]", body)
        gsub(/\t/, " ", body)
        printf "%s\t%s\n", id, body
    }')"
fi

DMENU_STATUS=0
SELECTED_ID="$({ [[ -n "$MENU_TSV" ]] && printf '%s\n' "$MENU_TSV"; true; } | hyprvibe-dmenu -dmenu \
    --preset clipboard \
    --mode search \
    --input-format tsv \
    --bind "ctrl+c:10" \
    -p " " \
    -i)" || DMENU_STATUS=$?

if [[ "$DMENU_STATUS" -eq 10 ]]; then
    cliphist wipe
    wl-copy --clear
    exit 0
fi

if [[ "$DMENU_STATUS" -ne 0 || -z "$SELECTED_ID" ]]; then
    exit 0
fi

cliphist decode "$SELECTED_ID" | wl-copy

#!/usr/bin/env bash

# State-based screen recorder powered by gpu-screen-recorder.
# Toggle script: first run opens menu to start, second run stops recording cleanly.

RECORDINGS_DIR="$HOME/Pictures/Recordings"
STATE_DIR="${XDG_RUNTIME_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/hyprvibe/run}"
if [[ -L "$STATE_DIR" ]]; then
    echo "Error: Refusing symlinked runtime directory: $STATE_DIR" >&2
    exit 1
fi
mkdir -p "$STATE_DIR"
[[ -n "${XDG_RUNTIME_DIR:-}" ]] || chmod 700 "$STATE_DIR"
mkdir -p "$RECORDINGS_DIR"
PIDFILE="$STATE_DIR/screen-record.pid"
LOGFILE="$STATE_DIR/screen-record.log"
if [[ -L "$PIDFILE" || -L "$LOGFILE" ]]; then
    echo "Error: Refusing symlinked runtime file in $STATE_DIR" >&2
    exit 1
fi

stop_pidfile() {
    local pf="$1"
    [ -f "$pf" ] || return 1

    local rec_pid rec_comm
    rec_pid=$(cat "$pf" 2>/dev/null || true)
    if [[ -n "$rec_pid" && "$rec_pid" =~ ^[0-9]+$ ]] && kill -0 "$rec_pid" 2>/dev/null; then
        rec_comm="$(ps -p "$rec_pid" -o comm= 2>/dev/null | tr -d '[:space:]' || true)"
        if [[ -n "$rec_comm" && "$rec_comm" != gpu-screen-reco* && "$rec_comm" != bash && "$rec_comm" != sh ]]; then
            rm -f "$pf"
            return 1
        fi
        # Notify once immediately on keypress, then flush container headers cleanly without extra popups.
        notify-send -h string:x-canonical-private-synchronous:screen-record "Recording Stopped" "Saving to $RECORDINGS_DIR" -t 2500 2>/dev/null || true
        kill -SIGINT "$rec_pid" 2>/dev/null || true
        for _ in {1..100}; do
            kill -0 "$rec_pid" 2>/dev/null || break
            sleep 0.05
        done
        if kill -0 "$rec_pid" 2>/dev/null; then
            kill -SIGTERM "$rec_pid" 2>/dev/null || true
            for _ in {1..20}; do
                kill -0 "$rec_pid" 2>/dev/null || break
                sleep 0.05
            done
        fi
        rm -f "$pf"
        return 0
    fi

    rm -f "$pf"
    return 1
}

# RUNNING STATE -> CLOSED STATE
if stop_pidfile "$PIDFILE"; then
    exit 0
fi

# CLOSED STATE -> RUNNING STATE: ensure gpu-screen-recorder is installed
if ! command -v gpu-screen-recorder >/dev/null 2>&1; then
    notify-send -u critical "Screen Recorder" "gpu-screen-recorder is not installed" 2>/dev/null || true
    exit 1
fi

profiles=(
    "1080p • Lossless"
    "Native • Lossless"
)

selected=$(printf '%s\n' "${profiles[@]}" | hyprvibe-dmenu -dmenu --preset record --mode list || true)
[ -z "$selected" ] && exit 0

case "$selected" in
    "1080p • Lossless")
        SCALE_MODE="1080p"
        ;;
    "Native • Lossless")
        SCALE_MODE="native"
        ;;
    *)
        exit 1
        ;;
esac

# Detect focused monitor output and physical resolution dynamically
FOCUSED_OUTPUT=""
MON_WIDTH=""
MON_HEIGHT=""
if command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
    MON_JSON=$(hyprctl monitors -j 2>/dev/null || true)
    IFS=$'\t' read -r FOCUSED_OUTPUT MON_WIDTH MON_HEIGHT < <(
        printf '%s' "$MON_JSON" | jq -r '
            (([.[] | select(.focused == true)] | .[0]) // .[0] // empty)
            | [(.name // ""), (.width // ""), (.height // "")]
            | @tsv
        ' 2>/dev/null || true
    )
fi

FPS=60
EXT="mkv"
TARGET_W=""
TARGET_H=""
NEEDS_SCALE=false

if [ "$SCALE_MODE" = "1080p" ]; then
    if [[ "$MON_WIDTH" =~ ^[0-9]+$ && "$MON_HEIGHT" =~ ^[0-9]+$ && "$MON_WIDTH" -gt 0 && "$MON_HEIGHT" -gt 0 ]]; then
        if [ "$MON_WIDTH" -ge "$MON_HEIGHT" ] && [ "$MON_HEIGHT" -gt 1080 ]; then
            TARGET_H=1080
            TARGET_W=$(awk -v w="$MON_WIDTH" -v h="$MON_HEIGHT" 'BEGIN { print int((w * 1080 / h) / 2 + 0.5) * 2 }')
            NEEDS_SCALE=true
        elif [ "$MON_HEIGHT" -gt "$MON_WIDTH" ] && [ "$MON_WIDTH" -gt 1080 ]; then
            TARGET_W=1080
            TARGET_H=$(awk -v w="$MON_WIDTH" -v h="$MON_HEIGHT" 'BEGIN { print int((h * 1080 / w) / 2 + 0.5) * 2 }')
            NEEDS_SCALE=true
        else
            TARGET_W="$MON_WIDTH"
            TARGET_H="$MON_HEIGHT"
        fi
        RES_TAG="${TARGET_W}x${TARGET_H}"
    else
        TARGET_W="1920"
        TARGET_H="1080"
        NEEDS_SCALE=true
        RES_TAG="1080p"
    fi
else
    if [[ "$MON_WIDTH" =~ ^[0-9]+$ && "$MON_HEIGHT" =~ ^[0-9]+$ && "$MON_WIDTH" -gt 0 && "$MON_HEIGHT" -gt 0 ]]; then
        RES_TAG="${MON_WIDTH}x${MON_HEIGHT}"
    elif [[ -n "$MON_HEIGHT" ]]; then
        RES_TAG="${MON_HEIGHT}p"
    else
        RES_TAG="native"
    fi
fi

LABEL="${FPS}fps-${RES_TAG}-lossless"
FILENAME="recording-$(date +%Y-%m-%d_%H-%M-%S).$EXT"
OUTPUT="$RECORDINGS_DIR/$FILENAME"

GSR_TARGET="${FOCUSED_OUTPUT:-portal}"
GSR_ARGS=(
    -w "$GSR_TARGET"
    -f "$FPS"
    -c "$EXT"
    -k auto
    -q ultra
    -bm qp
    -cr full
    -fm vfr
    -tune performance
    -a default_output
    -fallback-cpu-encoding yes
    -o "$OUTPUT"
)
if [ "$NEEDS_SCALE" = true ] && [ -n "$TARGET_W" ] && [ -n "$TARGET_H" ]; then
    GSR_ARGS+=(-s "${TARGET_W}x${TARGET_H}")
fi

nohup gpu-screen-recorder "${GSR_ARGS[@]}" > "$LOGFILE" 2>&1 &
rec_pid=$!
echo "$rec_pid" > "$PIDFILE"
sleep 0.2
if ! kill -0 "$rec_pid" 2>/dev/null; then
    rm -f "$PIDFILE"
    err_tail="$(tail -n 2 "$LOGFILE" 2>/dev/null || true)"
    notify-send -u critical "Recording Failed" "${err_tail:-gpu-screen-recorder exited immediately}" -t 4000 2>/dev/null || true
    exit 1
fi
notify-send "Recording Started" "$LABEL" -t 2000
exit 0

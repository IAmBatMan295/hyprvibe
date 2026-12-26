#!/bin/bash

# State-based screen recorder (gpu-screen-recorder primary, wf-recorder fallback).
# Toggle script: first run opens menu to start, second run stops recording cleanly.

RECORDINGS_DIR="$HOME/Pictures/Recordings"
STATE_DIR="${XDG_RUNTIME_DIR:-/tmp/hyprvibe-$UID}"
mkdir -p -m 700 "$STATE_DIR"
mkdir -p "$RECORDINGS_DIR"
PIDFILE="$STATE_DIR/screen-record.pid"
LEGACY_PIDFILE="$STATE_DIR/wf-recorder.pid"
LOGFILE="$STATE_DIR/screen-record.log"

stop_pidfile() {
    local pf="$1"
    [ -f "$pf" ] || return 1

    local rec_pid rec_comm
    rec_pid=$(cat "$pf" 2>/dev/null || true)
    if [[ -n "$rec_pid" && "$rec_pid" =~ ^[0-9]+$ ]] && kill -0 "$rec_pid" 2>/dev/null; then
        rec_comm="$(ps -p "$rec_pid" -o comm= 2>/dev/null | tr -d '[:space:]' || true)"
        if [[ -n "$rec_comm" && "$rec_comm" != gpu-screen-reco* && "$rec_comm" != wf-recorder* && "$rec_comm" != bash && "$rec_comm" != sh ]]; then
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
if stop_pidfile "$PIDFILE" || stop_pidfile "$LEGACY_PIDFILE"; then
    exit 0
fi

# CLOSED STATE -> RUNNING STATE: ensure at least one recorder backend is installed
USE_GSR=false
if command -v gpu-screen-recorder >/dev/null 2>&1; then
    USE_GSR=true
elif ! command -v wf-recorder >/dev/null 2>&1; then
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
GOP=120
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

if [ "$USE_GSR" = true ]; then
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
fi

# Legacy wf-recorder fallback when gpu-screen-recorder is unavailable
detect_encoder() {
    local dri_dir="${DRI_DIR:-/dev/dri}"
    local -a candidates=()
    local node

    if [[ -n "${RENDER_DEV:-}" && -e "${RENDER_DEV}" ]]; then
        candidates=("${RENDER_DEV}")
    elif [[ -d "$dri_dir" ]]; then
        while IFS= read -r -d '' node; do
            candidates+=("$node")
        done < <(find "$dri_dir" -maxdepth 1 -name "renderD*" -print0 2>/dev/null | sort -z)
    fi

    if command -v ffmpeg >/dev/null 2>&1; then
        for node in "${candidates[@]}"; do
            if ffmpeg -init_hw_device "vaapi=va:${node}" -f lavfi -i nullsrc=s=256x256:d=0.01 -vf 'format=nv12,hwupload' -c:v h264_vaapi -f null - >/dev/null 2>&1; then
                echo "h264_vaapi nv12 ${node}"
                return 0
            fi
        done

        if command -v nvidia-smi >/dev/null 2>&1 && ffmpeg -encoders 2>/dev/null | grep -q "h264_nvenc"; then
            echo "h264_nvenc yuv420p"
            return 0
        fi
    fi

    echo "libx264 yuv420p"
    return 1
}

DEFAULT_SINK=$(pactl get-default-sink 2>/dev/null || true)
if [ -n "$DEFAULT_SINK" ]; then
    AUDIO_PARAMS=("--audio=${DEFAULT_SINK}.monitor" "-R" "48000" "-C" "flac" "-P" "compression_level=1")
else
    AUDIO_PARAMS=("--audio" "-R" "48000" "-C" "flac" "-P" "compression_level=1")
fi

read -r VIDEO_CODEC _PIX_FMT DETECTED_RENDER_DEV < <(detect_encoder || true)

SCALE_EXPR=""
if [ "$NEEDS_SCALE" = true ] && [ -n "$TARGET_W" ] && [ -n "$TARGET_H" ]; then
    SCALE_EXPR="w=${TARGET_W}:h=${TARGET_H}"
fi

CODEC_PARAMS=("-b" "0" "-p" "g=$GOP")
case "$VIDEO_CODEC" in
    h264_vaapi)
        VAAPI_FILTER="scale_vaapi=${SCALE_EXPR:+${SCALE_EXPR}:}format=nv12:out_range=full"
        CODEC_PARAMS+=("-F" "$VAAPI_FILTER" "-p" "rc_mode=CQP" "-p" "qp=20" "-p" "async_depth=4")
        if [[ -n "${DETECTED_RENDER_DEV:-}" && -e "${DETECTED_RENDER_DEV}" ]]; then
            CODEC_PARAMS+=("-d" "$DETECTED_RENDER_DEV")
        fi
        ;;
    h264_nvenc)
        [ -n "$SCALE_EXPR" ] && CODEC_PARAMS+=("-F" "scale=${SCALE_EXPR}:flags=bilinear")
        CODEC_PARAMS+=("-x" "yuv420p" "-p" "preset=p4" "-p" "rc=vbr" "-p" "cq=20")
        ;;
    libx264)
        notify-send "Screen Record" "Hardware encoder unavailable. Using software encoding (libx264)" -t 3000
        CODEC_PARAMS+=("--no-dmabuf" "-x" "yuv420p" "-p" "preset=veryfast" "-p" "crf=20")
        [ -n "$SCALE_EXPR" ] && CODEC_PARAMS+=("-F" "scale=${SCALE_EXPR}:flags=bilinear")
        ;;
esac

OUTPUT_PARAMS=()
if [[ -n "$FOCUSED_OUTPUT" ]]; then
    OUTPUT_PARAMS=("-o" "$FOCUSED_OUTPUT")
fi

nohup wf-recorder \
    --codec="$VIDEO_CODEC" \
    -r "$FPS" \
    "${OUTPUT_PARAMS[@]}" \
    "${AUDIO_PARAMS[@]}" \
    "${CODEC_PARAMS[@]}" \
    -f "$OUTPUT" > "$LOGFILE" 2>&1 &

echo $! > "$PIDFILE"
notify-send "Recording Started" "$LABEL" -t 2000

exit 0

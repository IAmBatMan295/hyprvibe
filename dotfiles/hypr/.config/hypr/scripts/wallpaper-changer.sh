#!/usr/bin/env bash

# ---- CONFIG ----
# Option B Union Read (zero symlinks):
# Scans BOTH the active theme's built-in backgrounds/ AND ~/Pictures/Wallpapers/<theme>/.
# If WALL_DIR is explicitly set in the environment, scans only WALL_DIR (legacy/test override).
WALL_ROOT="${WALL_ROOT:-$HOME/Pictures/Wallpapers}"
STATE_ROOT="${XDG_STATE_HOME:-$HOME/.local/state}/hyprvibe"
CURRENT_STATE_DIR="${STATE_DIR:-${STATE_ROOT}/current}"
INTERVAL="${WALLPAPER_INTERVAL:-120}"
STATE_FILE="${STATE_ROOT}/current_wallpaper"
_RUN_DIR="${XDG_RUNTIME_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/hyprvibe/run}"
if [[ -L "$_RUN_DIR" ]]; then
  echo "Error: Refusing symlinked runtime directory: $_RUN_DIR" >&2
  exit 1
fi
mkdir -p "$_RUN_DIR"
[[ -n "${XDG_RUNTIME_DIR:-}" ]] || chmod 700 "$_RUN_DIR"
LOCK_FILE="${_RUN_DIR}/hyprvibe-wallpaper-changer.lock"
PID_FILE="${WALLPAPER_PID_FILE:-${_RUN_DIR}/hyprvibe-wallpaper-changer.pid}"
if [[ -L "$LOCK_FILE" || -L "$PID_FILE" ]]; then
  echo "Error: Refusing symlinked runtime file in $_RUN_DIR" >&2
  exit 1
fi

if ! command -v awww >/dev/null 2>&1; then
  exit 0
fi

# Ensure single running instance
exec 200>"$LOCK_FILE"
if ! flock -n 200; then
  exit 0
fi

printf '%s\n' "$$" > "$PID_FILE"
mkdir -p "$(dirname "$STATE_FILE")"

SLEEP_PID=""
RELOAD_REQUESTED=0
SINGLE_WALL_MODE=0
DECK_TOTAL=0
LAST_WALL=""
DECK=()
_CACHED_FPS=""

ensure_daemon() {
  if ! pgrep -x awww-daemon >/dev/null 2>&1; then
    awww-daemon 200>&- >/dev/null 2>&1 &
    for ((i = 0; i < 30; i++)); do
      if awww query >/dev/null 2>&1; then
        break
      fi
      sleep 0.05
    done
  fi
}

# Detect currently displayed wallpaper on startup
if [[ -f "$STATE_FILE" ]]; then
  LAST_WALL="$(cat "$STATE_FILE" 2>/dev/null)"
fi

get_current_fps() {
  local rate="${1:-}"
  if [[ -z "$rate" ]] && command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
    rate=$(hyprctl monitors -j 2>/dev/null | jq -r '(([.[] | select(.focused == true)] | .[0]) // .[0] // empty) | .refreshRate // empty | floor' 2>/dev/null || true)
  fi
  if [[ -z "$rate" ]]; then
    rate=$(hyprctl monitors 2>/dev/null | awk -F'[@.]' '/@/ {print $2; exit}')
  fi
  if [[ -n "$rate" && "$rate" =~ ^[0-9]+$ && "$rate" -ge 30 ]]; then
    # Cap transition FPS at 60 to avoid excessive awww-daemon CPU burn on 120-240Hz panels
    (( rate > 60 )) && rate=60
    echo "$rate"
  else
    echo "60"
  fi
}

get_active_theme_bg_hex() {
  local colors_file="${CURRENT_STATE_DIR}/colors.toml"
  local hex=""
  if [[ -r "$colors_file" ]]; then
    hex="$(sed -nE 's/^[[:space:]]*background[[:space:]]*=[[:space:]]*"?#?([0-9a-fA-F]{6})"?.*$/\1/p' "$colors_file" | head -n 1 || true)"
  fi
  printf '%s\n' "${hex:-000000}"
}

resolve_wallpaper_sources() {
  local -n out_dirs="$1"
  out_dirs=()

  if [[ -n "${WALL_DIR:-}" ]]; then
    [[ -d "$WALL_DIR" ]] && out_dirs+=("$WALL_DIR")
    return 0
  fi

  local theme_name=""
  if [[ -r "${CURRENT_STATE_DIR}/theme.name" ]]; then
    theme_name="$(<"${CURRENT_STATE_DIR}/theme.name")"
    theme_name="${theme_name//[[:space:]]/}"
  fi

  # 1. Built-in / theme-bundled default backgrounds
  if [[ -d "${CURRENT_STATE_DIR}/theme/backgrounds" ]]; then
    out_dirs+=("${CURRENT_STATE_DIR}/theme/backgrounds")
  fi

  # 2. User per-theme wallpapers directory (~/Pictures/Wallpapers/<theme>/)
  if [[ -n "$theme_name" && -d "${WALL_ROOT}/${theme_name}" ]]; then
    out_dirs+=("${WALL_ROOT}/${theme_name}")
  fi
}

refill_deck() {
  local -a src_dirs=()
  resolve_wallpaper_sources src_dirs
  DECK=()

  if (( ${#src_dirs[@]} == 0 )); then
    return
  fi

  readarray -d '' -t DECK < <(find -L "${src_dirs[@]}" -maxdepth 1 -type f \( -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.png" -o -iname "*.webp" \) -print0 2>/dev/null | shuf -z)

  local count=${#DECK[@]}
  DECK_TOTAL=$count
  if (( count == 0 )); then
    return
  fi

  # Prevent repeating the last wallpaper across cycle boundaries
  if (( count > 1 )) && [[ -n "$LAST_WALL" && "${DECK[0]}" == "$LAST_WALL" ]]; then
    local swap_idx=$(( (RANDOM % (count - 1)) + 1 ))
    local tmp="${DECK[0]}"
    DECK[0]="${DECK[swap_idx]}"
    DECK[swap_idx]="$tmp"
  fi
}

should_skip_rotation() {
  _CACHED_FPS=""
  # Skip when screen is locked
  pgrep -x hyprlock >/dev/null 2>&1 && return 0

  # Skip when power-saver profile is active
  if command -v powerprofilesctl >/dev/null 2>&1; then
    [[ "$(powerprofilesctl get 2>/dev/null || true)" == "power-saver" ]] && return 0
  fi

  # Skip if any active monitor is fullscreen or DPMS-off; capture focused refreshRate in the same jq pass
  if command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
    local mons_json ws_json dpms_all_off=""
    mons_json="$(hyprctl monitors -j 2>/dev/null || true)"
    if [[ -n "$mons_json" ]]; then
      IFS=$'\t' read -r dpms_all_off _CACHED_FPS < <(
        printf '%s' "$mons_json" | jq -r '
          [
            (if (length > 0 and all(.[]; .dpmsStatus == false)) then "1" else "0" end),
            ((([.[] | select(.focused == true)] | .[0]) // .[0] // {}) | .refreshRate // "" | if . == "" then "" else (floor | tostring) end)
          ] | @tsv
        ' 2>/dev/null || true
      )
      if [[ "$dpms_all_off" == "1" ]]; then
        return 0
      fi
      ws_json="$(hyprctl workspaces -j 2>/dev/null || true)"
      if [[ -n "$ws_json" ]] && printf '%s' "$ws_json" | jq -e --argjson mons "$mons_json" '
        ($mons | map(.activeWorkspace.id)) as $active |
        any(.[]; (.id as $id | ($active | index($id) != null)) and (.hasfullscreen == true))
      ' >/dev/null 2>&1; then
        return 0
      fi
    fi
  fi
  return 1
}

change_wallpaper() {
  local force="${1:-0}"
  if [[ "$force" != "1" && "$SINGLE_WALL_MODE" == "1" ]]; then
    return
  fi

  # Refill and shuffle deck when empty so 0/1-wallpaper themes short-circuit before skip probes
  if (( ${#DECK[@]} == 0 )); then
    refill_deck
  fi

  local count=${#DECK[@]}
  if (( count == 0 )); then
    # Theme has zero wallpapers: clear screen cleanly to active theme background color
    local bg_hex solid_marker
    bg_hex="$(get_active_theme_bg_hex)"
    solid_marker="solid:${bg_hex}"
    if [[ "$LAST_WALL" == "$solid_marker" ]]; then
      SINGLE_WALL_MODE=1
      return
    fi
    if [[ "$force" != "1" ]] && should_skip_rotation; then
      return
    fi
    ensure_daemon
    awww clear "$bg_hex" 200>&- >/dev/null 2>&1 || true
    LAST_WALL="$solid_marker"
    echo "$solid_marker" > "$STATE_FILE" 2>/dev/null || true
    SINGLE_WALL_MODE=1
    return
  fi

  # If theme has only 1 wallpaper and we are already showing it, lock static mode and avoid re-rendering
  if (( DECK_TOTAL == 1 && count == 1 )) && [[ "${DECK[0]}" == "$LAST_WALL" ]]; then
    DECK=()
    SINGLE_WALL_MODE=1
    return
  fi

  _CACHED_FPS=""
  if [[ "$force" != "1" ]] && should_skip_rotation; then
    return
  fi

  local wall="${DECK[0]}"
  DECK=("${DECK[@]:1}")
  if (( DECK_TOTAL == 1 )); then
    SINGLE_WALL_MODE=1
  else
    SINGLE_WALL_MODE=0
  fi

  ensure_daemon

  local fps
  fps=$(get_current_fps "$_CACHED_FPS")

  # Surprise effect animated transition matched to active display refresh rate
  awww img "$wall" \
    --transition-type random \
    --transition-duration 1.2 \
    --transition-fps "$fps" \
    --transition-bezier .23,1,.32,1 \
    --resize crop 200>&- >/dev/null 2>&1 || true

  LAST_WALL="$wall"
  echo "$wall" > "$STATE_FILE" 2>/dev/null || true
}

on_usr1() {
  # Clear deck + LAST_WALL so theme switch applies immediately even if filenames repeat or signal hits pre-sleep
  RELOAD_REQUESTED=1
  SINGLE_WALL_MODE=0
  DECK_TOTAL=0
  DECK=()
  LAST_WALL=""
  if [[ -n "$SLEEP_PID" ]]; then
    kill "$SLEEP_PID" 2>/dev/null || true
  fi
}

cleanup() {
  if [[ -n "${SLEEP_PID:-}" ]]; then
    kill "$SLEEP_PID" 2>/dev/null || true
  fi
  rm -f "$PID_FILE" 2>/dev/null || true
  exit 0
}

trap 'cleanup' SIGINT SIGTERM
trap '' SIGHUP
trap 'on_usr1' SIGUSR1

# Ensure daemon is running immediately on launch
ensure_daemon

while true; do
  _force_reload="$RELOAD_REQUESTED"
  RELOAD_REQUESTED=0
  change_wallpaper "$_force_reload"
  if (( RELOAD_REQUESTED == 1 )); then
    continue
  fi
  sleep "$INTERVAL" 200>&- &
  SLEEP_PID=$!
  wait "$SLEEP_PID" 2>/dev/null || true
  SLEEP_PID=""
done

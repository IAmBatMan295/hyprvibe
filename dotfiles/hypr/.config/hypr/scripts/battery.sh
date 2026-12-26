#!/usr/bin/env bash
set -euo pipefail

# Detect system battery device (BAT*, CMB*, etc.; skip HID Device batteries)
POWER_SUPPLY_DIR="${POWER_SUPPLY_DIR:-/sys/class/power_supply}"
BAT_DIR=""
for b in "$POWER_SUPPLY_DIR"/*; do
  [[ -d "$b" && -f "$b/capacity" && -f "$b/status" ]] || continue
  if [[ -f "$b/type" ]]; then
    ps_type="$(< "$b/type")"
    ps_type="${ps_type//[[:space:]]/}"
    [[ "$ps_type" == "Battery" ]] || continue
  fi
  if [[ -f "$b/scope" ]]; then
    ps_scope="$(< "$b/scope")"
    ps_scope="${ps_scope//[[:space:]]/}"
    [[ "$ps_scope" == "Device" ]] && continue
  fi
  BAT_DIR="$b"
  break
done

# If no battery found (e.g. desktop PC), exit cleanly
if [[ -z "$BAT_DIR" ]]; then
  exit 0
fi

STATE_DIR="${XDG_RUNTIME_DIR:-/tmp/hyprvibe-$UID}"
mkdir -p -m 700 "$STATE_DIR"

# Ensure single running instance
exec 201>"${STATE_DIR}/hyprvibe-battery.lock"
if ! flock -n 201; then
  exit 0
fi

SOUND_FILE="/usr/share/sounds/freedesktop/stereo/suspend-error.oga"

play_alert() {
  if [[ -f "$SOUND_FILE" ]] && command -v pw-play >/dev/null 2>&1; then
    pw-play "$SOUND_FILE" &
  fi
}

while true; do
  bat_lvl="$(< "$BAT_DIR/capacity")" 2>/dev/null || bat_lvl=100
  bat_status="$(< "$BAT_DIR/status")" 2>/dev/null || bat_status="Unknown"

  # Strip any unexpected whitespace and guard against transient empty sysfs reads
  bat_lvl="${bat_lvl//[[:space:]]/}"
  bat_status="${bat_status//[[:space:]]/}"
  [[ "$bat_lvl" =~ ^[0-9]+$ ]] || { sleep 30; continue; }

  if [[ "$bat_status" == "Discharging" ]]; then
    # Critical Battery at 15% or below
    if (( bat_lvl <= 15 )) && [[ ! -f "$STATE_DIR/bat_crit_sent" ]]; then
      play_alert
      notify-send -u critical -t 0 -h string:x-canonical-private-synchronous:battery "  Battery Level is Critical (${bat_lvl}%)!" 2>/dev/null || true
      touch "$STATE_DIR/bat_crit_sent"

    # Low Battery at 30% or below (above 15%)
    elif (( bat_lvl <= 30 && bat_lvl > 15 )) && [[ ! -f "$STATE_DIR/bat_low_sent" ]]; then
      play_alert
      notify-send -u normal -h string:x-canonical-private-synchronous:battery "  Battery Level is Low (${bat_lvl}%)" 2>/dev/null || true
      touch "$STATE_DIR/bat_low_sent"
    fi
  else
    # Reset flags when charging or full
    rm -f "$STATE_DIR/bat_crit_sent" "$STATE_DIR/bat_low_sent"
  fi

  sleep 30
done

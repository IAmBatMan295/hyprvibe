#!/usr/bin/env bash
set -euo pipefail

if ! command -v powerprofilesctl >/dev/null 2>&1; then
  notify-send -u critical "Power Profile" "powerprofilesctl is not installed or unavailable" 2>/dev/null || true
  exit 1
fi

if ! active=$(powerprofilesctl get 2>/dev/null) || [[ -z "$active" ]]; then
  notify-send -u critical "Power Profile" "Failed to query active power profile" 2>/dev/null || true
  exit 1
fi

SCRIPT_DIR="$(cd -- "$(dirname -- "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
TOGGLE_REFRESH="${SCRIPT_DIR}/toggle-refresh.sh"

flag_for() { [[ "$active" == "$1" ]] && echo "active" || echo ""; }

run_launcher() {
  printf 'performance\t  Performance\t\t\t\t%s\nbalanced\t  Balanced\t\t\t\t%s\npower-saver\t󰌪  Power Saver\t\t\t\t%s\n' \
    "$(flag_for performance)" "$(flag_for balanced)" "$(flag_for power-saver)" | \
    hyprvibe-dmenu -dmenu --preset profiles --mode list --input-format tsv -select "$active"
}

run_cmd() {
  case "$1" in
  performance)
    if ! powerprofilesctl set performance; then
      notify-send -u critical "Power Profile" "Failed to switch to Performance Mode" 2>/dev/null || true
      exit 1
    fi
    notify-send -t 3000 "Power Profile" "Set to  Performance Mode" 2>/dev/null || true

    # One-shot restore to native max refresh + VRR; manual toggles afterward stay respected.
    if [[ -x "$TOGGLE_REFRESH" ]] && command -v hyprctl >/dev/null 2>&1; then
      local switched_info switched_out switched_rate
      if switched_info=$("$TOGGLE_REFRESH" --high --quiet 2>/dev/null); then
        IFS=$'\t' read -r switched_out switched_rate <<<"$switched_info"
        if [[ -n "${switched_out:-}" && -n "${switched_rate:-}" ]]; then
          notify-send -t 4000 "Performance Active" "Refresh rate restored to ${switched_rate}Hz VRR (${switched_out})" 2>/dev/null || true
        fi
      fi
    fi
    ;;
  balanced)
    if ! powerprofilesctl set balanced; then
      notify-send -u critical "Power Profile" "Failed to switch to Balanced Mode" 2>/dev/null || true
      exit 1
    fi
    notify-send -t 3000 "Power Profile" "Set to   Balanced Mode" 2>/dev/null || true
    ;;
  power-saver)
    if ! powerprofilesctl set power-saver; then
      notify-send -u critical "Power Profile" "Failed to switch to Power Saver Mode" 2>/dev/null || true
      exit 1
    fi
    notify-send -t 3000 "Power Profile" "Set to 󰌪 Power Saver Mode" 2>/dev/null || true

    if [[ -x "$TOGGLE_REFRESH" ]] && command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
      local vrr_state switched_info switched_out switched_rate
      vrr_state=$(hyprctl getoption misc.vrr -j 2>/dev/null | jq -r '.int // empty' 2>/dev/null || true)
      if [[ "$vrr_state" != "0" ]]; then
        if switched_info=$("$TOGGLE_REFRESH" --low --quiet 2>/dev/null); then
          IFS=$'\t' read -r switched_out switched_rate <<<"$switched_info"
          if [[ -n "${switched_out:-}" ]]; then
            notify-send -t 4000 "Power Saver Active" "Refresh rate locked to 60Hz (${switched_out})" 2>/dev/null || true
          fi
        else
          notify-send -u critical "Power Saver Active" "Failed to lock refresh rate to 60Hz" 2>/dev/null || true
        fi
      fi
    fi
    ;;
  esac
}

chosen="$(run_launcher || true)"
[[ -n "$chosen" ]] && run_cmd "$chosen"

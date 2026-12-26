#!/usr/bin/env bash
set -euo pipefail

run_launcher() {
  printf '%s\n%s\n%s\n%s\n' \
    $'--lock\t  Lock' \
    $'--logout\t  Logout' \
    $'--restart\t  Reboot' \
    $'--shutdown\t  Shutdown' | \
    hyprvibe-dmenu -dmenu --preset power --mode list --input-format tsv
}

run_cmd() {
  case "$1" in
  --shutdown)
    systemctl poweroff
    ;;
  --restart)
    systemctl reboot
    ;;
  --logout)
    hyprctl dispatch 'hl.dsp.exit()'
    ;;
  --lock)
    sleep 0.2
    hyprlock
    ;;
  esac
}

chosen="$(run_launcher || true)"
[[ -n "$chosen" ]] && run_cmd "$chosen"

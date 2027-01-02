var LOW_THRESHOLD = 30
var CRITICAL_THRESHOLD = 15
var ALERT_SOUND_PATH = "/usr/share/sounds/freedesktop/stereo/suspend-error.oga"

// Pure event-driven battery threshold transition machine (mirrors legacy battery.sh).
// Resets alert flags cleanly whenever battery is absent, not discharging, or rises above threshold.
function evaluateBatteryAlert(present, discharging, percent, lowSent, critSent) {
  var low = !!lowSent
  var crit = !!critSent

  if (!present || !discharging) {
    return { lowSent: false, critSent: false, alert: null }
  }

  var num = Number(percent)
  if (percent === null || percent === undefined || percent === "" || !isFinite(num) || num < 0) {
    return { lowSent: low, critSent: crit, alert: null }
  }

  var pct = Math.max(0, Math.min(100, Math.round(num)))

  if (pct > LOW_THRESHOLD) {
    return { lowSent: false, critSent: false, alert: null }
  }

  if (pct <= CRITICAL_THRESHOLD) {
    if (!crit) {
      var critSummary = "\uf468  Battery Level is Critical (" + pct + "%)!"
      return {
        lowSent: true,
        critSent: true,
        alert: {
          level: "critical",
          urgency: "critical",
          timeoutMs: 0,
          syncHint: "string:x-canonical-private-synchronous:battery",
          summary: critSummary,
          notifyArgv: [
            "notify-send", "-u", "critical", "-t", "0",
            "-h", "string:x-canonical-private-synchronous:battery",
            critSummary
          ],
          playSound: true
        }
      }
    }
    return { lowSent: true, critSent: true, alert: null }
  }

  // Above critical threshold (15% < pct <= 30%): re-arm critical alert if recovered above 15%.
  crit = false
  if (!low) {
    var lowSummary = "\uf243  Battery Level is Low (" + pct + "%)"
    return {
      lowSent: true,
      critSent: false,
      alert: {
        level: "low",
        urgency: "normal",
        timeoutMs: -1,
        syncHint: "string:x-canonical-private-synchronous:battery",
        summary: lowSummary,
        notifyArgv: [
          "notify-send", "-u", "normal",
          "-h", "string:x-canonical-private-synchronous:battery",
          lowSummary
        ],
        playSound: true
      }
    }
  }

  return { lowSent: true, critSent: false, alert: null }
}

if (typeof module !== "undefined") {
  module.exports = {
    LOW_THRESHOLD: LOW_THRESHOLD,
    CRITICAL_THRESHOLD: CRITICAL_THRESHOLD,
    ALERT_SOUND_PATH: ALERT_SOUND_PATH,
    evaluateBatteryAlert: evaluateBatteryAlert
  }
}

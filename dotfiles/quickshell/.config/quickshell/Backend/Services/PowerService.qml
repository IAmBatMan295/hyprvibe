pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.UPower
import HyprVibeLauncher
import "../Models/BatteryAlertModel.js" as AlertModel

// Shared UPower battery indicator & event-driven threshold alert service (zero polling timers).
QtObject {
  id: root

  property bool _lowAlertSent: false
  property bool _critAlertSent: false

  readonly property bool batteryPresent: {
    var device = UPower.displayDevice
    return !!(device && device.isPresent)
  }

  readonly property bool batteryReady: {
    var device = UPower.displayDevice
    return !!(device && device.ready && device.isPresent)
  }

  readonly property real batteryFraction: {
    var device = UPower.displayDevice
    return (device && device.isPresent) ? Math.max(0, Math.min(1, device.percentage)) : 0
  }

  readonly property int batteryPercent: batteryReady ? Math.round(batteryFraction * 100) : -1

  readonly property bool discharging: {
    var device = UPower.displayDevice
    return !!(device && device.isPresent && UPower.onBattery)
  }

  readonly property bool chargeThresholdActive: {
    var d = UPower.displayDevice
    if (!(d && d.isPresent && !discharging)) return false
    var fraction = batteryFraction
    if (d.state === UPowerDeviceState.Discharging) return false
    if (d.state === UPowerDeviceState.PendingCharge) return true
    if (d.state === UPowerDeviceState.FullyCharged && fraction < 0.99) return true
    if (d.state !== UPowerDeviceState.Charging || fraction >= 0.99) return false
    return Number(d.changeRate || 0) <= 0.2 || Number(d.timeToFull || 0) >= 8 * 60 * 60
  }

  readonly property bool fullyCharged: {
    var device = UPower.displayDevice
    return !!(device && device.isPresent && device.state === UPowerDeviceState.FullyCharged && !root.chargeThresholdActive)
  }

  readonly property bool batteryFull: fullyCharged || (!root.discharging && batteryFraction >= 1)
  readonly property bool batteryFlowIdle: batteryFull || chargeThresholdActive

  readonly property bool charging: {
    var d = UPower.displayDevice
    return !!(d && d.isPresent && !UPower.onBattery && !root.batteryFlowIdle)
  }

  readonly property string tooltipText: {
    var d = UPower.displayDevice
    var state = chargeThresholdActive ? "Holding" : modeLabel()
    var rate = (d && d.isPresent && isFinite(Number(d.changeRate)))
      ? (Math.abs(Number(d.changeRate)).toFixed(1) + "W")
      : ""
    if (state && rate) return state + " · " + rate
    return state || rate || "Battery"
  }

  function evaluateBatteryAlert(present, isDischarging, percent, lowSent, critSent) {
    return AlertModel.evaluateBatteryAlert(present, isDischarging, percent, lowSent, critSent)
  }

  function _dispatchBatteryAlert(alert) {
    if (!alert) return
    if (alert.playSound && SystemCore.pathExists(AlertModel.ALERT_SOUND_PATH)) {
      Quickshell.execDetached(["pw-play", AlertModel.ALERT_SOUND_PATH])
    }
    if (alert.notifyArgv && alert.notifyArgv.length > 0) {
      Quickshell.execDetached(alert.notifyArgv)
    }
  }

  function _syncBatteryAlerts() {
    var next = AlertModel.evaluateBatteryAlert(
      batteryReady,
      discharging,
      batteryPercent,
      _lowAlertSent,
      _critAlertSent
    )
    _lowAlertSent = next.lowSent
    _critAlertSent = next.critSent
    if (next.alert) _dispatchBatteryAlert(next.alert)
  }

  onBatteryReadyChanged: _syncBatteryAlerts()
  onDischargingChanged: _syncBatteryAlerts()
  onBatteryPercentChanged: _syncBatteryAlerts()
  Component.onCompleted: _syncBatteryAlerts()

  function modeLabel() {
    var d = UPower.displayDevice
    if (!d || !d.isPresent) return ""
    if (chargeThresholdActive) return "Threshold"
    if (discharging) return "On battery"
    if (Number(d.percentage || 0) >= 1) return "Fully charged"
    return "Charging"
  }
}

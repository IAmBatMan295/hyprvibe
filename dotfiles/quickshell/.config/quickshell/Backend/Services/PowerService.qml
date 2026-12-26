pragma Singleton
import QtQuick
import Quickshell.Services.UPower

// Shared UPower battery indicator service (event-driven, zero polling timers, zero boot sysfs I/O).
QtObject {
  id: root

  readonly property bool batteryPresent: {
    var device = UPower.displayDevice
    return !!(device && device.isPresent)
  }

  readonly property real batteryFraction: {
    var device = UPower.displayDevice
    return (device && device.isPresent) ? Math.max(0, Math.min(1, device.percentage)) : 0
  }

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

  function batteryIcon() {
    var d = UPower.displayDevice
    if (!d || !d.isPresent) return ""
    if (!discharging) {
      if (d.state === UPowerDeviceState.Charging && !chargeThresholdActive && Number(d.percentage || 0) < 0.99) {
        return "󰂄"
      }
      return "󰚥"
    }
    var verticalIcons = ["󰁺", "󰁻", "󰁼", "󰁽", "󰁾", "󰁿", "󰂀", "󰂁", "󰂂", "󰁹"]
    var pct = Math.max(0, Math.min(1, Number(d.percentage || 0)))
    if (d.state === UPowerDeviceState.FullyCharged || pct >= 0.99) return "󰁹"
    var index = Math.max(0, Math.min(9, Math.floor(pct * 10)))
    return verticalIcons[index]
  }

  function modeLabel() {
    var d = UPower.displayDevice
    if (!d || !d.isPresent) return ""
    if (chargeThresholdActive) return "Threshold"
    if (discharging) return "On battery"
    if (Number(d.percentage || 0) >= 1) return "Fully charged"
    return "Charging"
  }
}

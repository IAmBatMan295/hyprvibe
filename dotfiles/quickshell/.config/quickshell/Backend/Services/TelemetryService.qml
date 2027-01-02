pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import HyprVibeLauncher
import qs.Backend.Config

// Shared hardware & media telemetry singleton across all monitors.
// Suspends background pollers during fullscreen games or when the bar is hidden/widget disabled.
QtObject {
  id: root

  function _hasWidget(widgetId) {
    var layout = ShellConfig.barConfig && ShellConfig.barConfig.layout ? ShellConfig.barConfig.layout : null
    if (!layout) return true
    var regions = ["left", "center", "right"]
    for (var i = 0; i < regions.length; i++) {
      var list = layout[regions[i]]
      if (!Array.isArray(list)) continue
      for (var j = 0; j < list.length; j++) {
        var entry = list[j]
        var id = typeof entry === "string" ? entry : (entry && entry.id ? String(entry.id) : "")
        if (id === widgetId) return true
      }
    }
    return false
  }

  readonly property bool hasBacklightWidget: _hasWidget("hyprvibe.backlight")
  readonly property bool hasCpuWidget: _hasWidget("hyprvibe.cpu")
  readonly property bool hasMemoryWidget: _hasWidget("hyprvibe.memory")
  readonly property bool hasMediaWidget: _hasWidget("hyprvibe.media")

  function workspaceHasFullscreen(ws) {
    return !!(ws && (ws.hasFullscreen || ws.hasfullscreen))
  }

  readonly property bool focusedFullscreen: workspaceHasFullscreen(Hyprland.focusedWorkspace)

  readonly property bool anyMonitorFullscreen: {
    if (focusedFullscreen) return true
    var mons = Hyprland.monitors ? Hyprland.monitors.values : []
    for (var i = 0; i < mons.length; i++) {
      if (workspaceHasFullscreen(mons[i] ? mons[i].activeWorkspace : null)) return true
    }
    return false
  }

  readonly property bool allMonitorsFullscreen: {
    var mons = Hyprland.monitors ? Hyprland.monitors.values : []
    if (!mons || mons.length === 0) return focusedFullscreen
    for (var i = 0; i < mons.length; i++) {
      if (!workspaceHasFullscreen(mons[i] ? mons[i].activeWorkspace : null)) return false
    }
    return true
  }

  property bool barCollapsed: false
  readonly property bool telemetrySuspended: ShellConfig.barHidden || barCollapsed || allMonitorsFullscreen
  readonly property bool _anyPolledWidget: hasCpuWidget || hasMemoryWidget || (backlightAvailable && hasBacklightWidget) || hasMediaWidget
  property int _pollTick: 0

  onTelemetrySuspendedChanged: {
    if (telemetrySuspended) {
      _pollTick = 0
    } else if (!_anyPolledWidget && hasBacklightWidget) {
      refreshBacklight()
    }
  }
  onHasBacklightWidgetChanged: if (hasBacklightWidget && !telemetrySuspended) refreshBacklight()
  onHasCpuWidgetChanged: if (hasCpuWidget && !telemetrySuspended) pollCpu()
  onHasMemoryWidgetChanged: if (hasMemoryWidget && !telemetrySuspended) pollMemory()
  onHasMediaWidgetChanged: if (hasMediaWidget && !telemetrySuspended) mediaRefreshTimer.restart()

  // Backlight
  property bool backlightAvailable: false
  property int backlightPercent: 40
  property int backlightTarget: 40

  function refreshBacklight() {
    var info = SystemCore.readBacklight()
    if (info && info.available) {
      root.backlightAvailable = true
      var num = Number(info.percent)
      if (!isNaN(num) && !blHoldoffTimer.running) {
        root.backlightPercent = num
        root.backlightTarget = num
      }
    } else {
      root.backlightAvailable = false
    }
  }

  property Timer blHoldoffTimer: Timer {
    interval: 800
    repeat: false
    onTriggered: if (root.backlightAvailable) root.refreshBacklight()
  }

  function adjustBacklight(delta) {
    if (!backlightAvailable) return
    var step = 1
    var next = Math.max(1, Math.min(100, backlightTarget + (delta > 0 ? step : -step)))
    backlightTarget = next
    backlightPercent = next
    blHoldoffTimer.restart()
    if (!SystemCore.setBacklightPercent(next)) {
      Quickshell.execDetached(["brightnessctl", "set", next + "%"])
    }
  }

  // Power Profile (native Qt6 DBus binding via SystemCore)
  readonly property bool powerProfileAvailable: SystemCore.powerProfileAvailable
  readonly property string powerProfile: SystemCore.powerProfile

  function setPowerProfileName(p) {
    if (p) SystemCore.setPowerProfile(p)
  }

  function refreshPowerProfile() {
    SystemCore.refreshPowerProfile()
  }

  // CPU & Memory
  property string cpuFrequency: "— GHz"
  property string cpuUsage: "0%"
  property var cpuCoreUsages: []
  property string cpuTooltip: "CPU: 0%"
  property real cpuGhz: 0.0
  property real cpuPeakGhz: 0.0
  property real cpuMinGhz: 0.0
  property real cpuMaxGhz: 0.0
  readonly property real cpuSpeedRatio: cpuMaxGhz > 0 ? Math.max(0, Math.min(1, cpuGhz / cpuMaxGhz)) : 0
  property real cpuUsageRatio: 0.0

  function _formatCpuTooltip(overall, cores) {
    var lines = ["CPU: " + overall]
    if (cores && cores.length > 0) {
      lines.push("---")
      for (var i = 0; i < cores.length; i++) {
        lines.push("Core " + i + ": " + cores[i] + "%")
      }
    }
    return lines.join("\n")
  }

  function pollCpu() {
    var s = SystemCore.sampleCpu()
    if (!s || !s.valid) return
    var curVal = Number(s.curGhz)
    if (isFinite(curVal) && curVal > 0) {
      root.cpuGhz = curVal
      root.cpuFrequency = s.frequency || (curVal.toFixed(1) + " GHz")
      if (root.cpuMaxGhz < curVal) root.cpuMaxGhz = curVal
    }
    var peakVal = Number(s.peakGhz)
    if (isFinite(peakVal) && peakVal > 0) root.cpuPeakGhz = peakVal
    var minVal = Number(s.minGhz)
    if (isFinite(minVal) && minVal > 0) root.cpuMinGhz = minVal
    var maxVal = Number(s.maxGhz)
    if (isFinite(maxVal) && maxVal > 0) root.cpuMaxGhz = Math.max(maxVal, root.cpuGhz)
    if (s.hasUsage) {
      root.cpuUsageRatio = Number(s.usageRatio) || 0
      root.cpuUsage = s.usage || "0%"
      if (s.coreUsages && s.coreUsages.length > 0) {
        root.cpuCoreUsages = s.coreUsages
      }
    }
    root.cpuTooltip = root._formatCpuTooltip(root.cpuUsage, root.cpuCoreUsages)
  }

  property string memoryText: "— GB"
  property string memoryTooltip: "Memory"
  property real memoryUsedGb: 0.0
  property real memoryTotalGb: 0.0
  readonly property real memoryUsageRatio: memoryTotalGb > 0 ? Math.max(0, Math.min(1, memoryUsedGb / memoryTotalGb)) : 0

  function pollMemory() {
    var m = SystemCore.readMemory()
    if (!m || !m.valid) return
    var used = Number(m.usedGb)
    var tot = Number(m.totalGb)
    if (isFinite(used) && used >= 0) root.memoryUsedGb = used
    if (isFinite(tot) && tot > 0) root.memoryTotalGb = tot
    if (m.text) root.memoryText = m.text
    if (m.tooltip) root.memoryTooltip = m.tooltip
  }

  // Media (strictly MPD via rmpc)
  property string _rmpcState: "Stop"
  property string _rmpcTitle: ""
  property string _rmpcArtist: ""
  property string _rmpcFile: ""

  readonly property string playbackState: _rmpcState
  readonly property string songTitle: _rmpcTitle
  readonly property string songArtist: _rmpcArtist
  readonly property string songFile: _rmpcFile

  function _clearMpdTrack() {
    root._rmpcFile = ""
    root._rmpcTitle = ""
    root._rmpcArtist = ""
  }

  function _normalizeRmpcState(raw) {
    var s = String(raw || "").trim().toLowerCase()
    if (s === "play") return "Play"
    if (s === "pause") return "Pause"
    return "Stop"
  }

  function _triggerMpdPoll() {
    if (root.telemetrySuspended || !root.hasMediaWidget) return
    var m = SystemCore.queryMpdStatus()
    if (!m || !m.state) {
      root._rmpcState = "Stop"
      root._clearMpdTrack()
      return
    }
    root._rmpcState = root._normalizeRmpcState(m.state)
    var f = m.file ? String(m.file) : ""
    var t = m.title ? String(m.title) : ""
    var a = m.artist ? String(m.artist) : ""
    if (!f && !t && !a) {
      root._clearMpdTrack()
    } else {
      root._rmpcFile = f
      root._rmpcTitle = t
      root._rmpcArtist = a
    }
  }

  // Single aligned 2s master clock (replaces 4 coprime 2s/3s/5s timers):
  //   CPU: every tick (2s)
  //   Memory: every 2nd tick (4s)
  //   Backlight & idle Media: every 3rd tick (6s)
  //   Playing Media: every tick (2s)
  function _runMasterTick() {
    var tick = root._pollTick
    root._pollTick = (tick + 1) % 6
    if (root.hasCpuWidget) root.pollCpu()
    if (root.hasMemoryWidget && (tick % 2 === 0)) root.pollMemory()
    if (root.hasBacklightWidget && root.backlightAvailable && !blHoldoffTimer.running && (tick % 3 === 0)) {
      root.refreshBacklight()
    }
    if (root.hasMediaWidget && (root.playbackState === "Play" || tick % 3 === 0)) {
      root._triggerMpdPoll()
    }
  }

  property Timer masterPollTimer: Timer {
    interval: 2000
    repeat: true
    running: !root.telemetrySuspended && root._anyPolledWidget
    triggeredOnStart: true
    onRunningChanged: if (!running) root._pollTick = 0
    onTriggered: root._runMasterTick()
  }

  property Timer mediaRefreshTimer: Timer {
    interval: 120
    repeat: false
    onTriggered: root._triggerMpdPoll()
  }

  Component.onCompleted: {
    if (hasBacklightWidget) refreshBacklight()
  }

  function triggerMediaAction(action) {
    if (action !== "prev" && action !== "toggle" && action !== "next") return
    if (!SystemCore.sendMpdCommand(action)) {
      if (action === "prev") Quickshell.execDetached(["rmpc", "prev"])
      else if (action === "toggle") Quickshell.execDetached(["rmpc", "togglepause"])
      else if (action === "next") Quickshell.execDetached(["rmpc", "next"])
    }
    mediaRefreshTimer.restart()
  }
}

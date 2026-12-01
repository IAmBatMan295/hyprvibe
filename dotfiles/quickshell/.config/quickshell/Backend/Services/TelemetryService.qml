pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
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

  readonly property bool allMonitorsFullscreen: {
    var mons = Hyprland.monitors ? Hyprland.monitors.values : []
    if (!mons || mons.length === 0) {
      return !!(Hyprland.focusedWorkspace && (Hyprland.focusedWorkspace.hasFullscreen || Hyprland.focusedWorkspace.hasfullscreen))
    }
    for (var i = 0; i < mons.length; i++) {
      var ws = mons[i] ? mons[i].activeWorkspace : null
      if (!ws || !(ws.hasFullscreen || ws.hasfullscreen)) return false
    }
    return true
  }

  readonly property bool telemetrySuspended: ShellConfig.barHidden || allMonitorsFullscreen

  onTelemetrySuspendedChanged: {
    if (!telemetrySuspended) {
      if (hasBacklightWidget) refreshBacklight()
      if (hasCpuWidget) pollCpu()
      if (hasMemoryWidget) pollMemory()
      if (hasMediaWidget) mediaRefreshTimer.restart()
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

  property Timer blPollTimer: Timer {
    interval: 5000
    repeat: true
    running: !root.telemetrySuspended && root.backlightAvailable && root.hasBacklightWidget
    onTriggered: if (!blHoldoffTimer.running) root.refreshBacklight()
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
  property real cpuGhz: 0.0
  property real cpuMinGhz: 0.0
  property real cpuMaxGhz: 0.0
  readonly property real cpuSpeedRatio: {
    if (cpuMaxGhz <= 0) return 0
    if (cpuMinGhz > 0 && cpuMaxGhz > cpuMinGhz + 0.05) {
      return Math.max(0, Math.min(1, (cpuGhz - cpuMinGhz) / (cpuMaxGhz - cpuMinGhz)))
    }
    return Math.max(0, Math.min(1, cpuGhz / cpuMaxGhz))
  }
  property real cpuUsageRatio: 0.0

  function pollCpu() {
    var s = SystemCore.sampleCpu()
    if (!s || !s.valid) return
    var curVal = Number(s.curGhz)
    if (isFinite(curVal) && curVal > 0) {
      root.cpuGhz = curVal
      root.cpuFrequency = s.frequency || (curVal.toFixed(1) + " GHz")
      if (root.cpuMaxGhz < curVal) root.cpuMaxGhz = curVal
    }
    var minVal = Number(s.minGhz)
    if (isFinite(minVal) && minVal > 0) root.cpuMinGhz = minVal
    var maxVal = Number(s.maxGhz)
    if (isFinite(maxVal) && maxVal > 0) root.cpuMaxGhz = maxVal
    if (s.hasUsage) {
      root.cpuUsageRatio = Number(s.usageRatio) || 0
      root.cpuUsage = s.usage || "0%"
    }
  }

  property Timer cpuPollTimer: Timer {
    interval: 2000
    repeat: true
    running: !root.telemetrySuspended && root.hasCpuWidget
    triggeredOnStart: true
    onTriggered: root.pollCpu()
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

  property Timer memPollTimer: Timer {
    interval: 3000
    repeat: true
    running: !root.telemetrySuspended && root.hasMemoryWidget
    triggeredOnStart: true
    onTriggered: root.pollMemory()
  }

  // Media (strictly MPD via rmpc)
  property string _rmpcState: "Stop"
  property string _rmpcTitle: ""
  property string _rmpcArtist: ""
  property string _rmpcFile: ""
  property bool _rmpcRefreshPending: false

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
    if (SystemCore.isMpdListening()) {
      if (rmpcPollProc.running) {
        root._rmpcRefreshPending = true
      } else {
        rmpcPollProc.running = true
      }
    } else {
      root._rmpcState = "Stop"
      root._clearMpdTrack()
    }
  }

  property Process rmpcPollProc: Process {
    command: ["bash", "-c", "rmpc status 2>/dev/null; echo '---'; rmpc song 2>/dev/null"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var str = String(text || "").trim()
        var sepIdx = str.indexOf("---")
        var statusRaw = sepIdx >= 0 ? str.slice(0, sepIdx).trim() : str
        var songRaw = sepIdx >= 0 ? str.slice(sepIdx + 3).trim() : ""

        if (!statusRaw) {
          root._rmpcState = "Stop"
          root._clearMpdTrack()
        } else {
          try {
            var st = JSON.parse(statusRaw)
            if (st && typeof st === "object" && st.state) {
              root._rmpcState = root._normalizeRmpcState(st.state)
            } else {
              root._rmpcState = "Stop"
            }
          } catch (e) {
            root._rmpcState = "Stop"
          }

          if (!songRaw || songRaw === "null") {
            root._clearMpdTrack()
          } else {
            try {
              var sg = JSON.parse(songRaw)
              if (sg && typeof sg === "object") {
                var meta = (sg.metadata && typeof sg.metadata === "object") ? sg.metadata : {}
                root._rmpcFile = sg.file ? String(sg.file) : ""
                root._rmpcTitle = meta.title ? String(meta.title) : (sg.title ? String(sg.title) : "")
                root._rmpcArtist = meta.artist ? String(meta.artist) : (sg.artist ? String(sg.artist) : "")
              } else {
                root._clearMpdTrack()
              }
            } catch (e2) {
              root._clearMpdTrack()
            }
          }
        }

        if (root._rmpcRefreshPending) {
          root._rmpcRefreshPending = false
          Qt.callLater(root._triggerMpdPoll)
        }
      }
    }
  }

  property Timer mediaPollTimer: Timer {
    interval: root.playbackState === "Play" ? 2000 : 5000
    repeat: true
    running: !root.telemetrySuspended && root.hasMediaWidget
    triggeredOnStart: true
    onTriggered: root._triggerMpdPoll()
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
    if (action === "prev") Quickshell.execDetached(["rmpc", "prev"])
    else if (action === "toggle") Quickshell.execDetached(["rmpc", "togglepause"])
    else if (action === "next") Quickshell.execDetached(["rmpc", "next"])
    else return
    mediaRefreshTimer.restart()
  }
}

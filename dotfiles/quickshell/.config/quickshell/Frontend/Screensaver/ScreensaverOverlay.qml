import QtQuick
import Quickshell
import HyprVibeLauncher
import qs.Backend.Config
import qs.Frontend.Ui
import "../../Backend/Models/ScreensaverModel.js" as Model

// Single-process lazy-loaded pixel-art screensaver controller.
// Holds zero PanelWindows/Timers/Rectangles when idle; instantiates ScreensaverWindow on demand.
Item {
  id: root
  visible: false

  property bool open: false
  readonly property bool loaded: screenLoader.active
  property bool fullscreenBlocked: GlitchBus.hyprFullscreen
  property bool polkitActive: false
  property bool suppressExternalCommands: false

  property var engine: null
  property var grid: null
  property var frameState: ({
    strokeColor: "#458588",
    fillColor: "#0c1617",
    fills: [],
    borders: [],
    eyes: [],
    foodSpans: []
  })
  property int frameRevision: 0

  property double _stepAccumMs: 0
  property double _lastDpr: 1.0
  property double _savedBacklightRaw: -1
  property string _savedBacklightDevice: ""

  signal willOpen()

  onPolkitActiveChanged: {
    if (polkitActive && open) closeScreensaver()
  }

  Component.onDestruction: _restoreBacklight()

  Connections {
    target: ThemeStore
    function onPaletteColorsChanged() {
      if (root.engine && root.open) {
        Model.updatePalette(root.engine, ThemeStore.paletteColors)
        var t = root.engine.cfg.speedMs > 0 ? (root._stepAccumMs / root.engine.cfg.speedMs) : 0
        root.frameState = Model.buildRenderFrame(root.engine, root.grid, t, root._lastDpr)
        root.frameRevision += 1
      }
    }
  }

  function _isLidClosed() {
    var raw = SystemCore.readFileText("/proc/acpi/button/lid/LID0/state")
      || SystemCore.readFileText("/proc/acpi/button/lid/LID/state")
      || ""
    return raw.toLowerCase().indexOf("closed") >= 0
  }

  function _computeMinScreenBounds() {
    var list = Quickshell.screens || []
    var minW = 1440
    var minH = 900
    var found = false
    for (var i = 0; i < list.length; i++) {
      var s = list[i]
      if (!s || s.width <= 0 || s.height <= 0) continue
      if (!found) {
        minW = s.width
        minH = s.height
        found = true
      } else {
        if (s.width < minW) minW = s.width
        if (s.height < minH) minH = s.height
      }
    }
    return { width: minW, height: minH }
  }

  function _resolvedConfig() {
    var vals = ThemeStore.shellValues || {}
    if (!("screensaver.speed-ms" in vals)
        && !("screensaver.max-length" in vals)
        && !("screensaver.dim-brightness" in vals)) {
      var raw = SystemCore.readFileText(ThemeStore.home + "/.config/hyprvibe/global-shell.toml")
      if (raw) {
        var parsed = SystemCore.parseShellToml(raw)
        if (parsed) vals = parsed
      }
    }
    return Model.normalizeConfig(vals)
  }

  function _primaryDpr() {
    var list = Quickshell.screens || []
    if (list.length > 0 && list[0] && list[0].devicePixelRatio > 0) return list[0].devicePixelRatio
    return 1.0
  }

  function _initSimulation() {
    var cfg = _resolvedConfig()
    var bounds = _computeMinScreenBounds()
    var g = Model.computeGrid(bounds.width, bounds.height)
    var eng = Model.createEngine(g, cfg, ThemeStore.paletteColors)
    var dpr = _primaryDpr()
    root.grid = g
    root.engine = eng
    root._stepAccumMs = 0
    root._lastDpr = dpr
    root.frameState = Model.buildRenderFrame(eng, g, 1.0, dpr)
    root.frameRevision += 1
    return cfg
  }

  function _dimBacklight(targetPercent) {
    if (root._savedBacklightRaw >= 0) return
    var bl = SystemCore.readBacklight()
    if (!bl || !bl.available) return
    var maxRaw = Math.round(Number(bl.maxRaw))
    var curRaw = Math.round(Number(bl.raw))
    if (!(maxRaw > 0) || !isFinite(curRaw) || curRaw < 0) return

    var dev = String(bl.device || "")
    root._savedBacklightDevice = dev
    root._savedBacklightRaw = curRaw

    var targetRaw = Math.max(1, Math.min(maxRaw, Math.round((targetPercent * maxRaw) / 100.0)))
    if (targetRaw !== curRaw) {
      SystemCore.setBacklightRaw(targetRaw, dev)
    }
  }

  function _restoreBacklight() {
    if (root._savedBacklightRaw < 0) return
    var restoreRaw = Math.round(root._savedBacklightRaw)
    var restoreDev = root._savedBacklightDevice
    root._savedBacklightRaw = -1
    root._savedBacklightDevice = ""
    if (!root.suppressExternalCommands && restoreRaw >= 0) {
      SystemCore.setBacklightRaw(restoreRaw, restoreDev)
    }
  }

  function openScreensaver(force) {
    if (root.polkitActive || root._isLidClosed()) return "skipped"
    if (!force && root.fullscreenBlocked) return "skipped"
    if (root.open) return "already_open"

    root.willOpen()
    var cfg = root._initSimulation()
    if (!root.suppressExternalCommands) {
      Quickshell.execDetached(["dunstctl", "close-all"])
      Quickshell.execDetached(["hyprctl", "dispatch", 'hl.dsp.submap("reset")'])
      root._dimBacklight(cfg.dimBrightness)
    }
    root.open = true
    return "opened"
  }

  function closeScreensaver() {
    if (!root.open) return "already_closed"
    root._restoreBacklight()
    root.open = false
    root.engine = null
    root.grid = null
    root._stepAccumMs = 0
    root.frameState = {
      strokeColor: "#458588",
      fillColor: "#0c1617",
      fills: [],
      borders: [],
      eyes: [],
      foodSpans: []
    }
    root.frameRevision += 1
    Qt.callLater(gc)
    return "closed"
  }

  function toggleScreensaver() {
    if (root.open) return closeScreensaver()
    return openScreensaver(true)
  }

  // Invoked synchronously from primary ScreensaverWindow's vsync-locked render tick
  function advanceFrame(frameTimeSec, dpr) {
    var eng = root.engine
    var g = root.grid
    if (!root.open || !eng || !g) return
    var useDpr = (dpr && dpr > 0) ? dpr : root._lastDpr
    root._lastDpr = useDpr
    var stepMs = eng.cfg.speedMs
    var dtMs = Math.min(stepMs * 2, Math.max(0, Number(frameTimeSec || 0) * 1000.0))
    root._stepAccumMs += dtMs

    var snapped = false
    while (root._stepAccumMs >= stepMs) {
      root._stepAccumMs -= stepMs
      if (Model.step(eng)) {
        root._stepAccumMs = 0
        snapped = true
        break
      }
    }

    var t = snapped ? 1.0 : (stepMs > 0 ? (root._stepAccumMs / stepMs) : 1.0)
    root.frameState = Model.buildRenderFrame(eng, g, t, useDpr)
    root.frameRevision += 1
  }

  Loader {
    id: screenLoader
    active: root.open
    source: "ScreensaverScreensHost.qml"
    onLoaded: {
      if (!item) return
      item.grid = Qt.binding(function() { return root.grid })
      item.frameState = Qt.binding(function() { return root.frameState })
      item.frameRevision = Qt.binding(function() { return root.frameRevision })
      item.maxSegments = Qt.binding(function() { return root.engine ? root.engine.cfg.maxLength : 20 })
      item.tickRequested.connect(root.advanceFrame)
      item.closeRequested.connect(function() { root.closeScreensaver() })
    }
  }
}

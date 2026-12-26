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
  property bool _hasFirstFrame: false
  property bool _openingPending: false
  property double _savedBacklightRaw: -1
  property string _savedBacklightDevice: ""

  signal willOpen()

  onPolkitActiveChanged: {
    if (polkitActive && (open || _openingPending)) closeScreensaver()
  }

  Component.onDestruction: _restoreBacklight(true)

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

  // Wait ~260ms after synchronous hardware backlight write so the eDP OLED panel's
  // hardware brightness ramp completely finishes BEFORE mapping the screensaver overlay.
  Timer {
    id: openAfterDimTimer
    interval: 260
    repeat: false
    onTriggered: {
      if (!root._openingPending) return
      root._openingPending = false
      if (root.polkitActive || root._isLidClosed()) {
        root._restoreBacklight(false)
        root._clearSimulation()
        return
      }
      root.open = true
    }
  }

  // Restore hardware brightness right after the screensaver surface unmaps so the
  // screensaver itself never flashes bright right before vanishing.
  Timer {
    id: restoreBacklightTimer
    interval: 40
    repeat: false
    onTriggered: root._restoreBacklight(false)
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
    root._hasFirstFrame = false
    root._lastDpr = dpr
    // Render initial pose at t = 0.0 (matches _stepAccumMs = 0 -> monotonic forward glide, zero frame-1 snap-back)
    root.frameState = Model.buildRenderFrame(eng, g, 0.0, dpr)
    root.frameRevision += 1
    return cfg
  }

  function _clearSimulation() {
    root.engine = null
    root.grid = null
    root._stepAccumMs = 0
    root._hasFirstFrame = false
    root.frameState = {
      strokeColor: "#458588",
      fillColor: "#0c1617",
      fills: [],
      borders: [],
      eyes: [],
      foodSpans: []
    }
    root.frameRevision += 1
  }

  // Returns true if hardware brightness was actively lowered. Never brightens the screen.
  function _dimBacklight(targetPercent) {
    if (root._savedBacklightRaw >= 0) return false
    var bl = SystemCore.readBacklight()
    if (!bl || !bl.available) return false
    var maxRaw = Math.round(Number(bl.maxRaw))
    var curRaw = Math.round(Number(bl.raw))
    if (!(maxRaw > 0) || !isFinite(curRaw) || curRaw < 0) return false

    var dev = String(bl.device || "")
    var targetRaw = Math.max(1, Math.min(maxRaw, Math.round((targetPercent * maxRaw) / 100.0)))
    if (targetRaw >= curRaw) return false

    root._savedBacklightDevice = dev
    root._savedBacklightRaw = curRaw
    return SystemCore.setBacklightRaw(targetRaw, dev, "", true)
  }

  function _restoreBacklight(synchronous) {
    if (root._savedBacklightRaw < 0) return
    var restoreRaw = Math.round(root._savedBacklightRaw)
    var restoreDev = root._savedBacklightDevice
    root._savedBacklightRaw = -1
    root._savedBacklightDevice = ""
    if (!root.suppressExternalCommands && restoreRaw >= 0) {
      SystemCore.setBacklightRaw(restoreRaw, restoreDev, "", !!synchronous)
    }
  }

  function openScreensaver(force) {
    if (root.polkitActive || root._isLidClosed()) return "skipped"
    if (!force && root.fullscreenBlocked) return "skipped"
    if (root.open || root._openingPending) return "already_open"

    restoreBacklightTimer.stop()
    root.willOpen()
    var cfg = root._initSimulation()
    var dimmed = false
    if (!root.suppressExternalCommands) {
      // Lower hardware brightness synchronously FIRST before mapping the overlay surface
      dimmed = root._dimBacklight(cfg.dimBrightness)
      Quickshell.execDetached(["dunstctl", "close-all"])
      Quickshell.execDetached(["hyprctl", "dispatch", 'hl.dsp.submap("reset")'])
    }
    if (dimmed && !root.suppressExternalCommands) {
      root._openingPending = true
      openAfterDimTimer.restart()
    } else {
      root.open = true
    }
    return "opened"
  }

  function closeScreensaver() {
    if (root._openingPending) {
      openAfterDimTimer.stop()
      root._openingPending = false
      root._clearSimulation()
      root._restoreBacklight(false)
      return "closed"
    }
    if (!root.open) return "already_closed"
    root.open = false
    root._clearSimulation()
    if (root.suppressExternalCommands) {
      root._restoreBacklight(false)
    } else {
      restoreBacklightTimer.restart()
    }
    Qt.callLater(gc)
    return "closed"
  }

  function toggleScreensaver() {
    if (root.open || root._openingPending) return closeScreensaver()
    return openScreensaver(true)
  }

  // Invoked synchronously from primary ScreensaverWindow's vsync-locked render tick
  function advanceFrame(frameTimeSec, dpr) {
    var eng = root.engine
    var g = root.grid
    if (!root.open || !eng || !g) return
    var useDpr = (dpr && dpr > 0) ? dpr : root._lastDpr
    root._lastDpr = useDpr

    // Skip the first frame's potentially stale/huge initialization delta so motion starts smoothly from t = 0
    if (!root._hasFirstFrame) {
      root._hasFirstFrame = true
      return
    }

    var stepMs = eng.cfg.speedMs
    // Cap any single compositor hiccup to ~2 frames (33.3ms) to eliminate sudden visual jumps
    var dtMs = Math.min(33.33, Math.max(0, Number(frameTimeSec || 0) * 1000.0))
    root._stepAccumMs += dtMs

    var didReset = false
    while (root._stepAccumMs >= stepMs) {
      root._stepAccumMs -= stepMs
      if (Model.step(eng)) {
        root._stepAccumMs = 0
        didReset = true
        break
      }
    }

    // After a reset, start cleanly at t = 0.0 so the next frame glides monotonically forward (never snaps back)
    var t = didReset ? 0.0 : (stepMs > 0 ? (root._stepAccumMs / stepMs) : 0.0)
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

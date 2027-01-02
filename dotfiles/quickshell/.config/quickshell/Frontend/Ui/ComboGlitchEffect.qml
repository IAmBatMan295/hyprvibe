import QtQml
import QtQuick
import qs.Backend.Config

// Reusable combined glitch + burst CRT container (Effects 1 + 4 + 5).
// Driven declaratively by Style tokens (`componentId` -> shell.toml [effects])
// with zero continuous shader overhead between 480ms bursts.
//
// Supported glitchMode: "none" | "spatial" | "data" | "crt" | "combo"
// Supported crtMode:    "off" | "burst" | "fulltime"
Item {
  id: root

  default property alias content: stage.data

  property string componentId: ""
  property var sharedDataEffect: null
  property bool useSyncedClock: true
  property bool suspended: false
  property string glitchMode: Style.componentGlitchMode(componentId)
  property string crtMode: Style.componentCrtMode(componentId)
  property int intervalMs: Style.effects.glitchIntervalMs
  property int burstMs: Style.effects.glitchBurstMs
  property real scanlineAlpha: Style.effects.crtScanlineAlpha

  readonly property bool _useSpatial: glitchMode === "spatial" || glitchMode === "combo"
  readonly property bool _useData: glitchMode === "data" || glitchMode === "combo"
  readonly property bool _useCrtBurst: glitchMode === "crt" || glitchMode === "combo"
  readonly property var _spatialFx: spatialLoader.item
  readonly property var dataEffect: sharedDataEffect ? sharedDataEffect : localDataFx.object
  readonly property bool bursting: !suspended && ((_spatialFx && _spatialFx.active) || (dataEffect && dataEffect.active) || _crtBurstIntensity > 0.005)

  property real _crtBurstIntensity: 0.0

  function reset() {
    if (_spatialFx) _spatialFx.reset()
    if (dataEffect) dataEffect.reset()
    crtDecayTimer.stop()
    _crtBurstIntensity = 0.0
  }

  function fireBurst() {
    if (!Style.effects.enabled || root.suspended) return
    if (_useSpatial && _spatialFx) _spatialFx.fire(burstMs)
    if (_useData && dataEffect) dataEffect.fire(burstMs)
    if (crtMode !== "off" && _useCrtBurst) {
      _crtBurstIntensity = 1.0
      _crtDecayElapsed = 0
      crtDecayTimer.restart()
    }
  }

  property int _crtDecayElapsed: 0

  onSuspendedChanged: if (suspended) reset()

  Instantiator {
    id: localDataFx
    active: root.sharedDataEffect === null && Style.effects.enabled && root._useData
    delegate: DataGlitchEffect {}
  }

  Connections {
    target: GlitchBus
    enabled: root.useSyncedClock
    function onBurstTriggered() {
      if (root.visible && !root.suspended && Style.effects.enabled && Style.effects.animations && root.glitchMode !== "none") {
        root.fireBurst()
      }
    }
  }

  Timer {
    interval: Math.max(500, root.intervalMs)
    repeat: true
    running: !root.useSyncedClock && !root.suspended && root.visible && Style.effects.enabled && Style.effects.animations && root.glitchMode !== "none"
    onTriggered: root.fireBurst()
  }

  // Stepped ~21 FPS CRT burst decay matching CrtShaderEffect (zero 120Hz uniform churn)
  Timer {
    id: crtDecayTimer
    interval: 48
    repeat: true
    onTriggered: {
      var dur = Math.max(150, root.burstMs)
      root._crtDecayElapsed += interval
      var t = Math.min(1.0, root._crtDecayElapsed / dur)
      var inv = 1.0 - t
      root._crtBurstIntensity = inv * inv
      if (t >= 1.0) {
        root._crtBurstIntensity = 0.0
        crtDecayTimer.stop()
      }
    }
  }

  CrtShaderEffect {
    anchors.fill: parent
    suspended: root.suspended
    animateAmbient: root.crtMode === "fulltime"
    active: !root.suspended && Style.effects.enabled && (
      root.crtMode === "fulltime" ||
      (root.crtMode === "burst" && root._crtBurstIntensity > 0.005)
    )
    burstIntensity: root._crtBurstIntensity
    scanlineAlpha: root.scanlineAlpha

    Item {
      id: stage
      x: (root._useSpatial && root._spatialFx) ? root._spatialFx.jitterX : 0
      y: (root._useSpatial && root._spatialFx) ? root._spatialFx.jitterY : 0
      width: parent.width
      height: parent.height
      transform: Scale {
        origin.x: stage.width / 2
        origin.y: stage.height / 2
        xScale: (root._useSpatial && root._spatialFx) ? root._spatialFx.squashX : 1.0
        yScale: (root._useSpatial && root._spatialFx) ? root._spatialFx.squashY : 1.0
      }
    }

    Loader {
      id: spatialLoader
      anchors.fill: parent
      active: Style.effects.enabled && root._useSpatial && !root.suspended
      sourceComponent: Component {
        SpatialGlitchEffect {
          targetItem: stage
          sliceEnabled: root._useSpatial
        }
      }
    }
  }
}

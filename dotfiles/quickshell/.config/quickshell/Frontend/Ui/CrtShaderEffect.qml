import QtQuick
import QtQuick.Window
import qs.Backend.Config

// Reusable burst-optimized CRT ShaderEffect wrapper.
// Allocates its FBO and steps uniform time only while `active && !suspended`
// so idle themes and between-burst intervals pay zero GPU memory or timer cost.
Item {
  id: root

  default property alias content: host.data

  property bool active: false
  property bool suspended: false
  property real burstIntensity: 0.0
  property real scanlineAlpha: Style.effects.crtScanlineAlpha
  property color accentColor: ThemeStore.accent
  property bool animateAmbient: false
  property real _time: 0.0

  readonly property real _dpr: (Window.window && Window.window.screen && Window.window.screen.devicePixelRatio > 0)
    ? Window.window.screen.devicePixelRatio
    : 1.0

  // Finite ~21fps stepped clock during active bursts only (zero 120Hz continuous animation).
  Timer {
    interval: 48
    repeat: true
    running: root.visible && root.active && !root.suspended && (root.animateAmbient || root.burstIntensity > 0.005)
    onTriggered: root._time = (root._time + 0.048) % 600.0
  }

  Component {
    id: crtEffectComp
    ShaderEffect {
      property real u_time: root._time
      property real u_intensity: root.burstIntensity
      property real u_width: Math.max(1.0, host.width * root._dpr)
      property real u_height: Math.max(1.0, host.height * root._dpr)
      property real u_scanlineAlpha: root.scanlineAlpha
      property color u_accent: root.accentColor
      fragmentShader: Qt.resolvedUrl("shaders/crt_effect.frag.qsb")
    }
  }

  Item {
    id: host
    anchors.fill: parent
    layer.enabled: root.active && !root.suspended
    layer.samplerName: "source"
    layer.smooth: false
    layer.effect: host.layer.enabled ? crtEffectComp : null
  }
}

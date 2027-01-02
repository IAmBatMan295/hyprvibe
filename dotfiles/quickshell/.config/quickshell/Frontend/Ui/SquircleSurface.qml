import QtQuick
import QtQuick.Window
import qs.Backend.Config

// GPU-accelerated continuous-curvature (squircle / superellipse) surface matching
// Hyprland's decoration:rounding_power. Only instantiated by BorderSurface when
// radius > 0 && roundingPower > 2.05 (zero cost on square themes).
ShaderEffect {
  id: root

  property color fillColor: "transparent"
  property color borderColor: "transparent"
  property real borderWidth: 0
  property real cornerRadius: 0
  property real roundingPower: Style.roundingPower

  readonly property real _dpr: (Window.window && Window.window.screen && Window.window.screen.devicePixelRatio > 0)
    ? Window.window.screen.devicePixelRatio
    : 1.0

  property real u_width: Math.max(1.0, width * _dpr)
  property real u_height: Math.max(1.0, height * _dpr)
  // Match Hyprland's convention: cornerRadius is the inner radius, border sits outside it
  // (r_outer = cornerRadius + borderWidth), so every Quickshell card/panel matches Hyprland windows 1:1.
  property real u_radius: cornerRadius > 0 ? ((cornerRadius + Math.max(0.0, borderWidth)) * _dpr) : 0.0
  property real u_power: Math.max(1.0, Math.min(10.0, roundingPower))
  property real u_borderWidth: Math.max(0.0, borderWidth * _dpr)
  property color u_fillColor: fillColor
  property color u_borderColor: borderColor

  blending: true
  fragmentShader: Qt.resolvedUrl("shaders/squircle.frag.qsb")
}

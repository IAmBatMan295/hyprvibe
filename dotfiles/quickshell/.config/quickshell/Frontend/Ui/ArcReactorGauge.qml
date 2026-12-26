import QtQuick
import QtQuick.Shapes
import qs.Backend.Config

// Minimal smooth circular CPU load ring.
// Event-driven with analytical CurveRenderer anti-aliasing and zero idle wakeups.
Item {
  id: root

  property real ratio: 0.0
  property real speedRatio: 0.0
  property bool suspended: false
  property bool animate: Style.effects.animations
  readonly property int _baseSize: Math.max(14, Style.space(16))
  // Even pixel diameter matches barSize parity so vertical centering has zero half-pixel shift
  property int size: _baseSize - (_baseSize % 2)

  property color normalColor: ThemeStore.bar.text
  property color urgentColor: ThemeStore.bar.active
  property color trackColor: Qt.rgba(normalColor.r, normalColor.g, normalColor.b, 0.22)

  readonly property real clampedRatio: Math.max(0, Math.min(1, ratio))
  readonly property color activeColor: Style.loadStateColor(clampedRatio, normalColor, urgentColor)

  property real animatedRatio: clampedRatio

  Behavior on animatedRatio {
    enabled: root.animate && !root.suspended && root.visible
    NumberAnimation {
      duration: 280
      easing.type: Easing.OutCubic
    }
  }

  implicitWidth: size
  implicitHeight: size

  // Smooth circular background track ring (single GPU SDF quad)
  Rectangle {
    anchors.centerIn: parent
    width: arcShape.rad * 2 + arcShape.strokeW
    height: width
    radius: width / 2
    antialiasing: true
    color: "transparent"
    border.width: arcShape.strokeW
    border.color: root.trackColor
  }

  Shape {
    id: arcShape
    anchors.fill: parent
    antialiasing: true
    preferredRendererType: Shape.CurveRenderer
    readonly property real cx: width / 2
    readonly property real cy: height / 2
    readonly property real strokeW: Math.max(1.5, width * 0.10)
    readonly property real rad: Math.max(2, Math.min(cx, cy) - strokeW / 2 - 1.0)

    ShapePath {
      fillColor: "transparent"
      strokeColor: root.animatedRatio > 0.005 ? root.activeColor : "transparent"
      strokeWidth: arcShape.strokeW
      capStyle: ShapePath.RoundCap

      PathAngleArc {
        centerX: arcShape.cx
        centerY: arcShape.cy
        radiusX: arcShape.rad
        radiusY: arcShape.rad
        startAngle: -90
        sweepAngle: Math.max(0.1, 360.0 * root.animatedRatio)
      }
    }
  }
}

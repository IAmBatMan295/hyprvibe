import QtQuick
import QtQuick.Shapes
import qs.Backend.Config

// Micro Arc Reactor circular gauge for CPU speed & load.
// Pure GPU vector Shape arcs with 15 FPS stepped spin when active,
// zero idle wakeups when suspended (fullscreen/gaming/hidden).
Item {
  id: root

  property real ratio: 0.0
  property real speedRatio: 0.0
  property bool suspended: false
  property bool animate: Style.effects.animations
  property int size: Math.max(14, Style.space(18))

  property color normalColor: ThemeStore.bar.text
  property color urgentColor: ThemeStore.bar.active
  property color reticleColor: ThemeStore.muted
  property color trackColor: Qt.rgba(ThemeStore.muted.r, ThemeStore.muted.g, ThemeStore.muted.b, 0.18)

  readonly property real clampedRatio: Math.max(0, Math.min(1, ratio))
  readonly property color activeColor: Style.loadStateColor(clampedRatio, normalColor, urgentColor)
  // Quantize speedRatio into 5 gears cleanly
  readonly property int _speedGear: Math.max(0, Math.min(4, Math.round(Math.max(0, Math.min(1, speedRatio)) * 4)))
  readonly property int spinDurationMs: 6400 - _speedGear * 900
  readonly property bool spinActive: visible && animate && !suspended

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

  Shape {
    id: reticleShape
    anchors.fill: parent
    readonly property real cx: width / 2
    readonly property real cy: height / 2
    readonly property real rad: Math.max(2, Math.min(cx, cy) - 1.5)
    readonly property real strokeW: Math.max(1.1, width * 0.068)

    Timer {
      interval: 66
      repeat: true
      running: root.spinActive
      onTriggered: reticleShape.rotation = (reticleShape.rotation + (360.0 * interval) / root.spinDurationMs) % 360.0
    }

    ShapePath {
      fillColor: "transparent"
      strokeColor: root.reticleColor
      strokeWidth: reticleShape.strokeW
      capStyle: ShapePath.RoundCap

      PathAngleArc {
        centerX: reticleShape.cx
        centerY: reticleShape.cy
        radiusX: reticleShape.rad
        radiusY: reticleShape.rad
        startAngle: -23
        sweepAngle: 140
      }

      PathAngleArc {
        centerX: reticleShape.cx
        centerY: reticleShape.cy
        radiusX: reticleShape.rad
        radiusY: reticleShape.rad
        startAngle: 163
        sweepAngle: 125
        moveToStart: true
      }
    }
  }

  Shape {
    id: arcShape
    anchors.fill: parent
    readonly property real cx: width / 2
    readonly property real cy: height / 2
    readonly property real rad: Math.max(2, Math.min(cx, cy) * 0.56)
    readonly property real strokeW: Math.max(1.8, width * 0.13)

    ShapePath {
      fillColor: "transparent"
      strokeColor: root.trackColor
      strokeWidth: arcShape.strokeW
      capStyle: ShapePath.FlatCap

      PathAngleArc {
        centerX: arcShape.cx
        centerY: arcShape.cy
        radiusX: arcShape.rad
        radiusY: arcShape.rad
        startAngle: 0
        sweepAngle: 360
      }
    }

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

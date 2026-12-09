import QtQuick
import qs.Backend.Config

// 2x4 silicon die matrix visualizing normalized RAM capacity usage (0..1).
// Event-driven Grid of 8 crisp cells with proportional frontier charge: zero timers, 0% idle CPU.
Grid {
  id: root

  property real ratio: 0.0
  property int cellCount: 8
  property bool animate: Style.effects.animations
  property color normalColor: ThemeStore.bar.text
  property color urgentColor: ThemeStore.bar.active
  property color inactiveColor: Qt.rgba(ThemeStore.muted.r, ThemeStore.muted.g, ThemeStore.muted.b, 0.35)

  readonly property real clampedRatio: Math.max(0, Math.min(1, ratio))
  readonly property color activeColor: Style.loadStateColor(clampedRatio, normalColor, urgentColor)
  readonly property int cellSize: Math.max(3, Style.space(4))

  columns: 4
  spacing: Math.max(1, Style.space(2))

  Repeater {
    model: root.cellCount

    Rectangle {
      required property int index
      readonly property real cellFill: Math.max(0, Math.min(1, root.clampedRatio * root.cellCount - index))
      width: root.cellSize
      height: root.cellSize
      radius: 1
      color: Qt.rgba(
        root.inactiveColor.r + (root.activeColor.r - root.inactiveColor.r) * cellFill,
        root.inactiveColor.g + (root.activeColor.g - root.inactiveColor.g) * cellFill,
        root.inactiveColor.b + (root.activeColor.b - root.inactiveColor.b) * cellFill,
        root.inactiveColor.a + (root.activeColor.a - root.inactiveColor.a) * cellFill
      )

      Behavior on color {
        enabled: root.animate && root.visible
        ColorAnimation { duration: 220 }
      }
    }
  }
}

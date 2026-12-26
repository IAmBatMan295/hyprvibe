import QtQuick
import qs.Backend.Config
import qs.Frontend.Styles

// Shared Split Ledger row chrome for keyboard-and-mouse-navigable items inside panels.
// Edge-to-edge accent wash bounded top & bottom by crisp 1px accent@0.68 hairlines on
// hover/cursor, subtle 1px muted@0.18 hairline between rows, and smooth 120ms transitions.
// Same card background at rest (zero nested dark boxes).
BorderSurface {
  id: root

  property bool hasCursor: false
  property bool current: false
  property bool pressed: false
  property bool outline: false
  property bool bordered: false
  property real bleedX: 0
  property bool showHairline: false

  property color foreground: ThemeStore.foreground
  property color accent: ThemeStore.accent
  property color fill: "transparent"
  property color currentFill: "transparent"

  readonly property bool _hot: root.hasCursor || root.pressed

  radius: 0
  color: "transparent"
  borderSpec: Border.none()

  Rectangle {
    id: washRect
    x: -root.bleedX
    y: 0
    width: parent.width + (root.bleedX * 2)
    height: parent.height
    z: -1
    color: root.pressed
      ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.24)
      : (root.hasCursor
        ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.16)
        : (root.current
          ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.08)
          : "transparent"))

    Behavior on color {
      enabled: PanelStyle.hoverColorAnimMs > 0
      ColorAnimation { duration: PanelStyle.hoverColorAnimMs; easing.type: Easing.OutCubic }
    }
  }

  // Top 1px accent hairline when focused/hovered (matches LauncherView fixed-list Split Ledger)
  Rectangle {
    visible: root._hot
    x: -root.bleedX
    width: parent.width + (root.bleedX * 2)
    anchors.top: parent.top
    height: 1
    z: 2
    antialiasing: false
    color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.68)
  }

  // Bottom 1px hairline: accent@0.68 when hot, subtle muted@0.18 between resting rows
  Rectangle {
    visible: root._hot || root.showHairline
    x: -root.bleedX
    width: parent.width + (root.bleedX * 2)
    anchors.bottom: parent.bottom
    height: 1
    z: 2
    antialiasing: false
    color: root._hot
      ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.68)
      : PanelStyle.hairlineColor
  }
}

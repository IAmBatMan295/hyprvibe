import QtQuick
import qs.Backend.Config

// Unified on/off toggle switch shared across all panels and Settings.
// Keeps the original toggle palette/fill, one uniform compact size everywhere,
// solid ThemeStore.muted border strictly on hover/cursor (not idle), and a
// concentric BorderSurface knob whose curve matches the track body 1:1.
Item {
  id: root

  property bool checked: false
  property bool busy: false
  property bool interactive: true
  property bool hasCursor: false

  // Kept for caller compatibility; switches always render uniformly without an outer ring.
  property bool cursorRing: false
  property int cursorPad: 0
  property bool rounded: Style.cornerRadius > 0
  property color foreground: ThemeStore.foreground
  property color accent: ThemeStore.accent

  signal toggled()
  signal hovered(bool isHovered)

  readonly property alias containsMouse: mouse.containsMouse
  readonly property bool hot: hasCursor || mouse.containsMouse

  // Single uniform geometry across Audio, Bluetooth, Network, and Settings.
  property int trackHeight: Math.max(16, Math.round(Style.spacing.controlHeight * 0.48))
  property int trackWidth: Math.round(trackHeight * 1.9)
  property int knobSize: Math.max(8, Math.round(trackHeight * 0.625))
  property int knobInset: Math.max(2, Math.round((trackHeight - knobSize) / 2))

  implicitWidth: trackWidth
  implicitHeight: trackHeight

  BorderSurface {
    id: track
    anchors.fill: parent
    // Subtle squircle matching cards/buttons (never bloated to full height/2 pill).
    radius: root.rounded
      ? Math.min(Math.max(2, Math.round(Style.cornerRadius * 0.5)), Math.max(0, height / 2 - 2))
      : 0
    color: root.checked
      ? Style.selectedFillFor(root.foreground, root.accent)
      : Style.normalFillFor(root.foreground, root.accent)
    // Original toggle border at rest; solid dynamic theme muted color ONLY on hover/cursor.
    borderSpec: root.hot
      ? Border.flat(ThemeStore.muted, 1)
      : Border.controlSpec(root.checked ? "selected" : "normal", root.foreground, root.accent)

    Behavior on color { ColorAnimation { duration: 120 } }

    // Concentric BorderSurface knob matching the track's squircle curve 1:1
    // (track inner radius minus gap between inner border wall and knob edge).
    BorderSurface {
      width: root.knobSize
      height: root.knobSize
      radius: root.rounded
        ? Math.max(1, track.radius - Math.max(0, root.knobInset - 1))
        : 0
      borderSpec: Border.none()
      x: root.checked ? track.width - width - root.knobInset : root.knobInset
      anchors.verticalCenter: parent.verticalCenter
      color: root.checked
        ? Style.selectedStateColor(root.foreground, root.accent)
        : Qt.darker(root.foreground, 1.25)

      Behavior on x { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
      Behavior on color { ColorAnimation { duration: 120 } }
    }
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    anchors.margins: -Style.space(4)
    enabled: root.interactive
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onContainsMouseChanged: root.hovered(containsMouse)
    onClicked: if (!root.busy) root.toggled()
  }
}

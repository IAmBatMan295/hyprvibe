import QtQuick
import QtQuick.Controls
import qs.Backend.Config
import qs.Frontend.Styles

// Single-line text input aligned with Split Ledger: shares the exact card surface
// background (no darker nested box), with crisp 1px focus/hover borders and smooth transitions.
TextField {
  id: root

  property color foreground: ThemeStore.foreground
  property color accent: ThemeStore.accent
  property color selectionTint: Style.selectionFillFor(foreground, accent)
  property bool password: false
  property real horizontalPadding: Style.spacing.controlPaddingX
  property real verticalPadding: Style.spacing.inputPaddingY
  property bool hasCursor: false

  readonly property bool _focused: activeFocus
  readonly property bool _hot: hovered || hasCursor
  readonly property var _borderSpec: Border.flat(
    _focused ? root.accent : (_hot ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.68) : PanelStyle.dividerColor),
    1
  )

  echoMode: password ? TextInput.Password : TextInput.Normal
  font.family: Style.font.family
  font.pixelSize: Style.font.body
  color: foreground
  selectionColor: selectionTint
  selectedTextColor: foreground
  placeholderTextColor: PanelStyle.mutedText

  leftPadding: horizontalPadding + 1
  rightPadding: horizontalPadding + 1
  topPadding: verticalPadding + 1
  bottomPadding: verticalPadding + 1

  background: Rectangle {
    color: "transparent"
    border.width: 1
    border.color: root._focused
      ? root.accent
      : (root._hot ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.68) : PanelStyle.dividerColor)
    radius: Style.cornerRadius
    antialiasing: false

    Behavior on border.color {
      enabled: PanelStyle.hoverColorAnimMs > 0
      ColorAnimation { duration: PanelStyle.hoverColorAnimMs; easing.type: Easing.OutCubic }
    }
  }
}

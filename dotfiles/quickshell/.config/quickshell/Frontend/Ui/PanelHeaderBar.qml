import QtQuick
import QtQuick.Layouts
import qs.Backend.Config
import qs.Frontend.Styles

// Compact, Launcher-aligned Split Ledger header bar shared across all panels and Settings.
// Tighter balanced vertical padding without reducing any font sizes.
Rectangle {
  id: root

  property string iconText: ""
  property bool iconDimmed: false
  property string titleText: ""
  property real bleedX: 0
  default property alias actions: actionRow.data

  width: parent ? parent.width : implicitWidth
  implicitWidth: Style.space(340)
  readonly property real _bottomGap: Style.space(7)
  readonly property real _topPull: root.bleedX > 0 ? Math.min(Style.space(4), Math.floor(root.bleedX * 0.35)) : 0
  readonly property real _rowContentH: Math.max(titleLabel.implicitHeight, actionRow.implicitHeight, Style.space(22))
  implicitHeight: Math.max(Style.space(32), _rowContentH + _bottomGap - _topPull)
  height: implicitHeight
  radius: PanelStyle.cornerRadius
  color: "transparent"

  RowLayout {
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.topMargin: -root._topPull
    anchors.bottom: parent.bottom
    anchors.bottomMargin: root._bottomGap
    anchors.leftMargin: 0
    anchors.rightMargin: 0
    spacing: Style.space(10)

    Text {
      visible: root.iconText !== ""
      Layout.alignment: Qt.AlignVCenter
      textFormat: Text.PlainText
      text: root.iconText
      color: root.iconDimmed ? PanelStyle.mutedText : PanelStyle.accent
      font.family: PanelStyle.iconFontFamily
      font.pixelSize: PanelStyle.titleSize

      Behavior on color {
        enabled: PanelStyle.hoverColorAnimMs > 0
        ColorAnimation { duration: PanelStyle.hoverColorAnimMs; easing.type: Easing.OutCubic }
      }
    }

    Text {
      id: titleLabel
      Layout.fillWidth: true
      Layout.alignment: Qt.AlignVCenter
      textFormat: Text.PlainText
      text: root.titleText
      color: PanelStyle.lightForeground
      font.family: PanelStyle.headingFontFamily
      font.pixelSize: PanelStyle.subtitleSize
      font.bold: true
      elide: Text.ElideRight
    }

    RowLayout {
      id: actionRow
      Layout.alignment: Qt.AlignVCenter
      spacing: Style.space(6)
    }
  }

  Rectangle {
    x: -root.bleedX
    width: parent.width + (root.bleedX * 2)
    anchors.bottom: parent.bottom
    height: 1
    z: 5
    antialiasing: false
    color: PanelStyle.dividerColor
  }
}

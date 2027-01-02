import QtQuick
import QtQuick.Layouts
import qs.Backend.Config
import qs.Frontend.Styles

// Compact, Launcher-aligned Split Ledger header bar shared across all panels and Settings.
// Tighter balanced vertical padding without reducing any font sizes.
Rectangle {
  id: root

  property string titleText: ""
  property real bleedX: 0
  default property alias actions: actionRow.data

  width: parent ? parent.width : implicitWidth
  implicitWidth: Style.space(340)
  readonly property real _rowContentH: Math.max(titleLabel.implicitHeight, actionRow.implicitHeight, Style.space(22))
  // Center cleanly across the full visible header band from inner top border (-bleedX) to top of 1px divider (height - 1).
  implicitHeight: Math.max(Style.space(28), _rowContentH + Style.space(16) - root.bleedX)
  height: implicitHeight
  radius: PanelStyle.cornerRadius
  color: "transparent"

  RowLayout {
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.topMargin: -root.bleedX
    anchors.bottom: parent.bottom
    anchors.bottomMargin: 1
    anchors.leftMargin: 0
    anchors.rightMargin: 0
    spacing: Style.space(10)

    Text {
      id: titleLabel
      Layout.fillWidth: true
      Layout.alignment: Qt.AlignVCenter
      verticalAlignment: Text.AlignVCenter
      textFormat: Text.PlainText
      text: root.titleText
      color: PanelStyle.lightForeground
      font.family: PanelStyle.headingFontFamily
      font.pixelSize: PanelStyle.headingSize
      font.weight: PanelStyle.headingWeight > 0 ? PanelStyle.headingWeight : Font.Bold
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

import QtQuick
import QtQuick.Layouts
import qs.Backend.Config
import qs.Frontend.Styles

// Responsive two-column labeled setting row that stacks cleanly on narrow windows.
Item {
  id: root

  property string label: ""
  property string hint: ""
  property real controlWidth: 0
  default property alias control: controlSlot.children

  readonly property bool stacked: root.width > 0 && root.width < Style.space(420)

  width: parent ? parent.width : Style.space(640)
  implicitHeight: rowGrid.implicitHeight + Style.space(4)

  GridLayout {
    id: rowGrid
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    columns: root.stacked ? 1 : 2
    columnSpacing: Style.space(14)
    rowSpacing: Style.space(6)

    Column {
      Layout.fillWidth: true
      Layout.preferredWidth: 0
      Layout.minimumWidth: root.stacked ? 0 : Style.space(140)
      Layout.alignment: Qt.AlignVCenter
      spacing: Style.space(2)

      Text {
        textFormat: Text.PlainText
        text: root.label
        color: PanelStyle.foreground
        font.family: PanelStyle.fontFamily
        font.pixelSize: PanelStyle.bodySize
        font.weight: PanelStyle.bodyWeight > 0 ? PanelStyle.bodyWeight : Font.Normal
        elide: Text.ElideRight
        width: parent.width
      }

      Text {
        visible: root.hint !== ""
        textFormat: Text.PlainText
        text: root.hint
        color: PanelStyle.mutedText
        font.family: PanelStyle.fontFamily
        font.pixelSize: PanelStyle.captionSize
        wrapMode: Text.WordWrap
        width: parent.width
      }
    }

    Item {
      id: controlSlot
      clip: true
      readonly property int maxCtrlW: root.stacked ? Math.max(0, Math.floor(rowGrid.width)) : Math.max(0, Math.floor(rowGrid.width * 0.56))
      Layout.alignment: root.stacked ? Qt.AlignLeft : (Qt.AlignRight | Qt.AlignVCenter)
      Layout.maximumWidth: maxCtrlW
      implicitWidth: root.controlWidth > 0 ? Math.min(Math.ceil(root.controlWidth), maxCtrlW) : Math.min(Math.ceil(childrenRect.width), maxCtrlW)
      implicitHeight: Math.ceil(childrenRect.height)
    }
  }
}

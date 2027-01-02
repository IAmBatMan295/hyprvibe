import QtQuick
import qs.Backend.Config
import qs.Frontend.Styles

// Inline right-aligned text action for panel rows (Forget, Unpair, Disconnect).
Item {
  id: root

  property string text: ""
  property color hotColor: PanelStyle.accent
  property color normalColor: PanelStyle.mutedText
  property bool focused: false
  property real minWidth: Style.space(46)

  readonly property bool hovered: mouse.containsMouse
  readonly property bool hot: (mouse.containsMouse || focused) && enabled

  signal clicked()

  implicitWidth: Math.max(minWidth, label.implicitWidth)
  implicitHeight: label.implicitHeight + Style.space(6)
  width: implicitWidth
  height: implicitHeight

  Text {
    id: label
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: root.text
    font.family: PanelStyle.fontFamily
    font.pixelSize: PanelStyle.captionSize
    font.bold: root.hot
    color: root.hot ? root.hotColor : root.normalColor
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton
    cursorShape: Qt.PointingHandCursor
    onClicked: root.clicked()
  }
}

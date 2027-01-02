import QtQuick
import qs.Frontend.Styles

// Password visibility eye toggle button shared by NetworkPanel and PolkitDialog.
Item {
  id: root

  property bool shown: false
  property color normalColor: PanelStyle.mutedText
  property color hoverColor: PanelStyle.lightForeground
  property real iconSize: PanelStyle.subtitleSize
  property real buttonSize: 24

  signal toggled()

  implicitWidth: buttonSize
  implicitHeight: buttonSize
  width: implicitWidth
  height: implicitHeight

  Text {
    anchors.centerIn: parent
    textFormat: Text.PlainText
    text: root.shown ? "󰈈" : "󰈉"
    color: eyeMouse.containsMouse ? root.hoverColor : root.normalColor
    font.family: PanelStyle.iconFontFamily
    font.pixelSize: root.iconSize
    renderType: Text.QtRendering
    transformOrigin: Item.Center
    scale: eyeMouse.containsMouse ? 1.12 : 1.0

    Behavior on scale {
      enabled: PanelStyle.rowScaleAnimMs > 0
      NumberAnimation { duration: PanelStyle.rowScaleAnimMs; easing.type: Easing.OutCubic }
    }
    Behavior on color {
      enabled: PanelStyle.hoverColorAnimMs > 0
      ColorAnimation { duration: PanelStyle.hoverColorAnimMs; easing.type: Easing.OutCubic }
    }
  }

  MouseArea {
    id: eyeMouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.toggled()
  }
}

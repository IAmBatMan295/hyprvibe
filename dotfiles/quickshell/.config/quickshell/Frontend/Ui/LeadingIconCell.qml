import QtQuick
import qs.Backend.Config

// Left-anchored header/search icon badge whose top-left and bottom-left corners match the
// parent's concentric inner border curve while its right edge stays square flush against the divider.
Item {
  id: root

  property real outerRadius: 0
  property real borderInset: 0
  property color fillColor: "transparent"
  property color dividerColor: "transparent"
  property real dividerWidth: 1
  property string iconText: ""
  property color iconColor: "white"
  property string fontFamily: Style.font.iconFamily
  property real fontSize: 14
  property bool fontBold: false
  property real iconOpacity: 1.0
  readonly property alias glyphImplicitWidth: glyph.implicitWidth

  readonly property real innerRadius: outerRadius > 0
    ? Math.max(0, Math.min(outerRadius - borderInset, Math.min(width, height) * 0.5))
    : 0

  Item {
    id: bgClip
    anchors.fill: parent
    anchors.rightMargin: root.dividerWidth
    clip: true

    Rectangle {
      visible: root.fillColor.a > 0.001
      x: 0
      y: 0
      width: parent.width + root.innerRadius
      height: parent.height
      radius: root.innerRadius
      color: root.fillColor
    }
  }

  Text {
    id: glyph
    anchors.centerIn: bgClip
    textFormat: Text.PlainText
    text: root.iconText
    color: root.iconColor
    opacity: root.iconOpacity
    font.family: root.fontFamily
    font.pixelSize: root.fontSize
    font.bold: root.fontBold
  }

  Rectangle {
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    width: root.dividerWidth
    color: root.dividerColor
  }
}

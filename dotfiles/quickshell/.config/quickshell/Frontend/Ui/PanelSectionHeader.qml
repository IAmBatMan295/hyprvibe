import QtQuick
import qs.Backend.Config

// Small-caps-style label that introduces a panel section ("DNS provider",
// "Wi-Fi networks", "Output device", "Paired devices"). Exposes font/topPadding
// aliases so adjacent controls can align to glyphs without breaking text bindings.
Item {
  id: root

  property string text: ""
  property color foreground: ThemeStore.title
  property string fontFamily: Style.font.headingFamily
  property real fontSize: Math.max(10, Math.round(Style.font.heading * 0.68))
  property real topPad: Style.space(5)
  property real bottomPad: Style.space(3)
  readonly property alias font: label.font
  readonly property alias topPadding: label.topPadding

  implicitWidth: label.implicitWidth
  implicitHeight: label.implicitHeight

  Text {
    id: label
    anchors.fill: parent
    textFormat: Text.PlainText
    text: root.text
    color: root.foreground
    font.family: root.fontFamily
    font.pixelSize: root.fontSize
    font.weight: Style.font.headingWeight > 0 ? Style.font.headingWeight : Font.Bold
    font.letterSpacing: 1.0
    // Reserve glyph overshoot plus subtle breathing room matching panel headers.
    topPadding: Math.ceil(root.fontSize * 0.15) + root.topPad
    bottomPadding: root.bottomPad
  }
}

import QtQuick
import QtQuick.Layouts
import qs.Backend.Config
import qs.Frontend.Styles

// Compact, Launcher-aligned header bar shared across all panels and Settings.
// Pairs a left-rounded, divider-flush accent icon cell, title, and right-aligned action controls.
Rectangle {
  id: root

  property string iconText: ""
  property bool iconDimmed: false
  property string titleText: ""
  default property alias actions: actionRow.data

  width: parent ? parent.width : implicitWidth
  implicitWidth: Style.space(340)
  implicitHeight: Math.max(Style.space(38), titleLabel.implicitHeight + Style.space(16))
  height: implicitHeight
  radius: PanelStyle.cornerRadius
  color: PanelStyle.darkBackground

  RowLayout {
    anchors.fill: parent
    anchors.margins: 1
    spacing: 0

    LeadingIconCell {
      visible: root.iconText !== ""
      Layout.preferredWidth: root.implicitHeight - 2
      Layout.fillHeight: true
      outerRadius: root.radius
      borderInset: 1
      fillColor: PanelStyle.accent
      dividerWidth: 0
      iconText: GlitchBus.panelGlyph(root.iconText)
      iconColor: Qt.rgba(PanelStyle.darkBackground.r, PanelStyle.darkBackground.g, PanelStyle.darkBackground.b, 1.0)
      iconOpacity: root.iconDimmed ? 0.55 : 1.0
      fontFamily: PanelStyle.iconFontFamily
      fontSize: PanelStyle.titleSize
    }

    RowLayout {
      Layout.fillWidth: true
      Layout.fillHeight: true
      Layout.leftMargin: Style.space(10)
      Layout.rightMargin: Style.space(8)
      spacing: Style.space(8)

      Text {
        id: titleLabel
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: GlitchBus.panelText(root.titleText)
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
  }

  Rectangle {
    anchors.fill: parent
    z: 5
    color: "transparent"
    radius: root.radius
    border.width: 1
    border.color: PanelStyle.subtleBorder
  }
}

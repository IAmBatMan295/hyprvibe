import QtQuick
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui

// Flat hairline contextual strip for PER-THEME sections reflecting footer targetScope (no nested rounded box).
Item {
  id: root

  readonly property bool isAll: SettingsService.targetScope === SettingsService.allThemesToken
  readonly property string targetName: SettingsService.effectiveTargetTheme
  readonly property bool isActive: !isAll && targetName === SettingsService.currentTheme

  readonly property real bleedX: Style.space(18)

  width: parent ? parent.width : Style.space(640)
  implicitHeight: noticeText.implicitHeight + Style.space(16)
  height: implicitHeight

  Rectangle {
    x: -root.bleedX
    width: parent.width + (root.bleedX * 2)
    height: parent.height
    color: root.isAll
      ? Qt.rgba(PanelStyle.accent.r, PanelStyle.accent.g, PanelStyle.accent.b, 0.12)
      : (root.isActive
        ? Qt.rgba(PanelStyle.accent.r, PanelStyle.accent.g, PanelStyle.accent.b, 0.06)
        : Qt.rgba(PanelStyle.mutedText.r, PanelStyle.mutedText.g, PanelStyle.mutedText.b, 0.06))
  }

  Text {
    id: noticeText
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: root.isAll
      ? ("All Themes Broadcast — showing \"" + root.targetName + "\" values; ONLY settings modified or Reset here apply to every theme.")
      : (root.isActive
        ? ("Editing theme: " + root.targetName + " (Active — Apply updates desktop live)")
        : ("Editing inactive theme: " + root.targetName + " (Desktop stays on \"" + SettingsService.currentTheme + "\" until you switch theme)"))
    color: root.isAll ? PanelStyle.accent : PanelStyle.mutedText
    font.family: PanelStyle.fontFamily
    font.pixelSize: PanelStyle.captionSize
  }

  Rectangle {
    x: -root.bleedX
    width: parent.width + (root.bleedX * 2)
    anchors.bottom: parent.bottom
    height: Math.max(1, Style.borderSize)
    antialiasing: false
    color: root.isAll
      ? PanelStyle.accent
      : Qt.rgba(PanelStyle.mutedText.r, PanelStyle.mutedText.g, PanelStyle.mutedText.b, 0.34)
  }
}

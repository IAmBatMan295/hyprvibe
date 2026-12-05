import QtQuick
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui

// Shared contextual banner for PER-THEME sections reflecting footer targetScope.
BorderSurface {
  id: root

  readonly property bool isAll: SettingsService.targetScope === SettingsService.allThemesToken
  readonly property string targetName: SettingsService.effectiveTargetTheme
  readonly property bool isActive: !isAll && targetName === SettingsService.currentTheme

  width: parent ? parent.width : Style.space(640)
  implicitHeight: noticeText.implicitHeight + contentTopInset + contentBottomInset
  height: implicitHeight
  color: isAll
    ? Util.alpha(PanelStyle.accent, 0.14)
    : (isActive ? Util.alpha(PanelStyle.accent, 0.08) : PanelStyle.darkBackground)
  borderSpec: Border.flat(isAll ? PanelStyle.accent : PanelStyle.subtleBorder, 1)
  radius: PanelStyle.cornerRadius
  padding: Style.space(8)

  Text {
    id: noticeText
    x: root.contentLeftInset
    y: root.contentTopInset
    width: Math.max(0, root.width - root.contentLeftInset - root.contentRightInset)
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
}

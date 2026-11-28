import QtQuick
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui

// Staged draft selector for system-wide HyprVibe themes (colors, wallpapers, Hyprland, Quickshell & apps).
Column {
  id: root

  width: parent ? parent.width : Style.space(640)
  spacing: Style.space(12)

  Text {
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: "Applies system-wide across Hyprland borders, wallpapers, Quickshell, terminals, GTK, notifications, and lockscreen."
    color: PanelStyle.mutedText
    font.family: PanelStyle.fontFamily
    font.pixelSize: PanelStyle.captionSize
  }

  PanelSectionHeader {
    text: "ACTIVE THEME"
    foreground: PanelStyle.foreground
    fontFamily: PanelStyle.fontFamily
  }

  Flow {
    width: parent.width
    spacing: Style.space(8)

    Repeater {
      model: SettingsService.themes

      delegate: Button {
        required property string modelData
        readonly property bool isCurrent: modelData === SettingsService.draftTheme

        text: modelData
        bordered: true
        active: isCurrent
        selected: isCurrent
        foreground: isCurrent ? PanelStyle.accent : PanelStyle.foreground
        fontFamily: PanelStyle.fontFamily
        fontSize: PanelStyle.smallSize
        horizontalPadding: Style.space(12)
        verticalPadding: Style.space(6)
        onClicked: SettingsService.setDraftTheme(modelData)
      }
    }
  }
}

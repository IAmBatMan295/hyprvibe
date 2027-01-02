import QtQuick
import QtQuick.Layouts
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui

// Sticky full-width confirmation bar shown directly beneath the Settings title bar
// when promoting the viewed theme's values to Global Mode.
Item {
  id: root

  signal confirmed()
  signal cancelled()

  readonly property string targetName: SettingsService.effectiveTargetTheme
  readonly property string tabLabel: {
    var sec = SettingsService.normalizeSectionId(SettingsService.activeSectionId)
    if (sec === "theme_fonts") return "fonts"
    if (sec === "theme_surfaces") return "surfaces"
    if (sec === "theme_hyprland") return "Hyprland & effects"
    return "settings"
  }

  implicitHeight: confirmRow.implicitHeight + Style.space(16)
  height: implicitHeight

  Rectangle {
    anchors.fill: parent
    color: Qt.rgba(PanelStyle.accent.r, PanelStyle.accent.g, PanelStyle.accent.b, 0.12)
  }

  RowLayout {
    id: confirmRow
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: Style.space(18)
    anchors.rightMargin: Style.space(18)
    anchors.verticalCenter: parent.verticalCenter
    spacing: Style.space(10)

    Text {
      Layout.fillWidth: true
      wrapMode: Text.WordWrap
      textFormat: Text.PlainText
      text: "Apply \"" + root.targetName + "\" " + root.tabLabel + " to all themes (including future ones)?"
      color: PanelStyle.accent
      font.family: PanelStyle.fontFamily
      font.pixelSize: PanelStyle.captionSize
    }

    Button {
      text: "ENABLE GLOBAL"
      bordered: true
      active: true
      foreground: PanelStyle.accent
      fontFamily: PanelStyle.monoFontFamily
      fontSize: PanelStyle.captionSize
      horizontalPadding: Style.space(10)
      verticalPadding: Style.space(4)
      enabled: !SettingsService.applying
      onClicked: root.confirmed()
    }

    Button {
      text: "CANCEL"
      bordered: true
      foreground: PanelStyle.mutedText
      fontFamily: PanelStyle.monoFontFamily
      fontSize: PanelStyle.captionSize
      horizontalPadding: Style.space(8)
      verticalPadding: Style.space(4)
      onClicked: root.cancelled()
    }
  }

  Rectangle {
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    height: Math.max(1, Style.borderSize)
    antialiasing: false
    color: PanelStyle.accent
  }
}

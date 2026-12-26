import QtQuick
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui

// Launcher-backed font family picker row bound to staged SettingsService draft state.
SettingRow {
  id: root

  label: "Font family"
  property string currentFamily: ""
  property bool canReset: false
  property bool allowInherit: false

  signal pickedFamily(string family)
  signal clearedOverride()

  width: parent ? parent.width : Style.space(640)
  controlWidth: Math.ceil(ctrlRow.implicitWidth)

  Row {
    id: ctrlRow
    spacing: Style.space(8)

    Button {
      id: resetBtn
      visible: root.allowInherit && root.canReset
      text: "Reset"
      bordered: true
      foreground: PanelStyle.mutedText
      fontFamily: PanelStyle.fontFamily
      fontSize: PanelStyle.captionSize
      horizontalPadding: Style.space(8)
      verticalPadding: Style.space(4)
      onClicked: root.clearedOverride()
    }

    Button {
      id: pickBtn
      clip: true
      elideMode: Text.ElideRight
      width: Math.min(
        Math.ceil(implicitWidth),
        Math.max(
          Style.space(100),
          Math.floor(root.stacked ? root.width : root.width * 0.54)
            - (resetBtn.visible ? Math.ceil(resetBtn.implicitWidth) + ctrlRow.spacing : 0)
        )
      )
      iconText: "󰛖"
      iconFontFamily: PanelStyle.iconFontFamily
      text: (root.currentFamily || "System Default") + "  ▸"
      bordered: true
      foreground: PanelStyle.foreground
      fontFamily: PanelStyle.fontFamily
      fontSize: PanelStyle.captionSize
      horizontalPadding: Style.space(10)
      verticalPadding: Style.space(4)
      onClicked: {
        SettingsService.requestFontLauncher(root.label, root.currentFamily, function(chosen) {
          if (chosen && String(chosen).trim().length > 0) {
            root.pickedFamily(String(chosen).trim())
          }
        })
      }
    }
  }
}

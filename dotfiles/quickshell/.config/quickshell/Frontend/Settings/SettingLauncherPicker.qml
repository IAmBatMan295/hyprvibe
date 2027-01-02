import QtQuick
import qs.Backend.Config
import qs.Frontend.Styles
import qs.Frontend.Ui

// Reusable launcher-backed selector row bound to staged SettingsService draft state.
SettingRow {
  id: root

  property string currentValue: ""
  property string defaultText: "Default"
  property string iconText: "󰀻"
  property bool canReset: false
  property bool allowReset: false
  property alias extraControl: extraSlot.data

  signal pickRequested()
  signal clearedOverride()

  width: parent ? parent.width : Style.space(640)
  controlWidth: Math.ceil(ctrlRow.implicitWidth)

  Row {
    id: ctrlRow
    spacing: Style.space(8)

    Button {
      id: resetBtn
      visible: root.allowReset && root.canReset
      text: "Reset"
      bordered: true
      foreground: PanelStyle.mutedText
      fontFamily: PanelStyle.fontFamily
      fontSize: PanelStyle.captionSize
      horizontalPadding: Style.space(8)
      verticalPadding: Style.space(4)
      onClicked: root.clearedOverride()
    }

    Row {
      id: extraSlot
      visible: implicitWidth > 0
      spacing: Style.space(8)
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
            - (extraSlot.visible ? Math.ceil(extraSlot.implicitWidth) + ctrlRow.spacing : 0)
        )
      )
      iconText: root.iconText
      iconFontFamily: PanelStyle.iconFontFamily
      text: (root.currentValue || root.defaultText) + "  ▸"
      bordered: true
      foreground: PanelStyle.foreground
      fontFamily: PanelStyle.fontFamily
      fontSize: PanelStyle.captionSize
      horizontalPadding: Style.space(10)
      verticalPadding: Style.space(4)
      onClicked: root.pickRequested()
    }
  }
}

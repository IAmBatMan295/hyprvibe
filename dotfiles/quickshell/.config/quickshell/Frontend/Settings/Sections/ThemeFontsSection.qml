import QtQuick
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui
import ".."

// Per-theme typography controls editing fonts.toml ([roles], [apps], [sizes], [weights]) via schema.
Column {
  id: root

  width: parent ? parent.width : Style.space(640)
  spacing: Style.space(12)

  Repeater {
    model: SettingsService.fontRoleGroups()

    delegate: Column {
      id: groupCol
      required property var modelData
      required property int index

      width: root.width
      spacing: Style.space(12)

      PanelSeparator {
        visible: groupCol.index > 0
        bleedX: Style.space(18)
        foreground: PanelStyle.foreground
      }

      PanelSectionHeader {
        text: groupCol.modelData.title
        foreground: PanelStyle.foreground
      }

      Repeater {
        model: groupCol.modelData.roles || []

        delegate: Column {
          id: roleCol
          required property var modelData

          width: groupCol.width
          spacing: Style.space(12)

          SettingFontPicker {
            roleKey: roleCol.modelData.key
            label: roleCol.modelData.label
            hint: roleCol.modelData.hint
            currentFamily: SettingsService.draftThemeFontStr(roleCol.modelData.key, "JetBrainsMono Nerd Font")
            currentWeight: SettingsService.draftThemeFontWeight(roleCol.modelData.weightKey)
            canReset: SettingsService.draftThemeFontIsOverridden(roleCol.modelData.key)
              || SettingsService.draftThemeFontIsOverridden(roleCol.modelData.weightKey)
            allowInherit: true
            onPickedFamily: function(f) { SettingsService.setDraftThemeFont(roleCol.modelData.key, f) }
            onPickedWeight: function(w) { SettingsService.setDraftThemeFont(roleCol.modelData.weightKey, w > 0 ? String(w) : "") }
            onClearedOverride: {
              SettingsService.setDraftThemeFont(roleCol.modelData.key, "")
              SettingsService.setDraftThemeFont(roleCol.modelData.weightKey, "")
            }
          }

          SettingSlider {
            label: roleCol.modelData.sizeLabel
            hint: roleCol.modelData.sizeHint
            value: SettingsService.draftThemeFontInt(roleCol.modelData.sizeKey, roleCol.modelData.defaultSize)
            minimum: roleCol.modelData.minSize
            maximum: roleCol.modelData.maxSize
            step: 1
            integer: true
            suffix: roleCol.modelData.suffix
            onMovedValue: function(v) { SettingsService.setDraftThemeFont(roleCol.modelData.sizeKey, String(Math.round(v))) }
          }
        }
      }
    }
  }
}

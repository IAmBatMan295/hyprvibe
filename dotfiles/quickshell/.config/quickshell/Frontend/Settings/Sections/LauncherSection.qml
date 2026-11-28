import QtQuick
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui
import ".."

// Staged draft controls for Quickshell Launcher placement, matching, animation, and chrome overrides.
Column {
  id: root

  width: parent ? parent.width : Style.space(640)
  spacing: Style.space(12)

  readonly property string currentAnchor: LauncherStyle.normalizeAnchor(
    SettingsService.draftShellStr(["launcher.anchor"], "center")
  )

  Text {
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: "Applies to Quickshell Launcher menus only (apps, clipboard, helpers, power, theme pickers). Corner radius inherits QUICKSHELL / General."
    color: PanelStyle.mutedText
    font.family: PanelStyle.fontFamily
    font.pixelSize: PanelStyle.captionSize
  }

  PanelSectionHeader {
    text: "PLACEMENT"
    foreground: PanelStyle.foreground
    fontFamily: PanelStyle.fontFamily
  }

  SettingRow {
    label: "Default screen anchor"
    hint: "Applied when no explicit --anchor flag is passed"

    Grid {
      columns: 3
      columnSpacing: Style.space(4)
      rowSpacing: Style.space(4)

      Repeater {
        model: [
          { label: "↖", value: "top-left" },
          { label: "↑", value: "top" },
          { label: "↗", value: "top-right" },
          { label: "←", value: "left" },
          { label: "●", value: "center" },
          { label: "→", value: "right" },
          { label: "↙", value: "bottom-left" },
          { label: "↓", value: "bottom" },
          { label: "↘", value: "bottom-right" }
        ]

        delegate: Button {
          required property var modelData
          readonly property bool isCurrent: modelData.value === root.currentAnchor

          width: Style.space(34)
          height: Style.space(28)
          text: modelData.label
          bordered: true
          selected: isCurrent
          active: isCurrent
          foreground: isCurrent ? PanelStyle.accent : PanelStyle.foreground
          fontFamily: PanelStyle.fontFamily
          fontSize: PanelStyle.smallSize
          horizontalPadding: 0
          verticalPadding: 0
          onClicked: SettingsService.setDraftShellOverride("launcher.anchor", modelData.value)
        }
      }
    }
  }

  SettingSlider {
    label: "Horizontal offset (X)"
    value: SettingsService.draftShellInt(["launcher.x-offset"], 0)
    minimum: -200
    maximum: 200
    step: 8
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftShellOverride("launcher.x-offset", Math.round(v)) }
  }

  SettingSlider {
    label: "Vertical offset (Y)"
    value: SettingsService.draftShellInt(["launcher.y-offset"], 0)
    minimum: -200
    maximum: 200
    step: 8
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftShellOverride("launcher.y-offset", Math.round(v)) }
  }

  PanelSeparator { foreground: PanelStyle.foreground }

  PanelSectionHeader {
    text: "SEARCH & MOTION"
    foreground: PanelStyle.foreground
    fontFamily: PanelStyle.fontFamily
  }

  SettingChoices {
    label: "Matching mode"
    currentValue: SettingsService.draftShellStr(["launcher.matching"], "fuzzy")
    options: [
      { label: "Fuzzy", value: "fuzzy" },
      { label: "Prefix", value: "prefix" },
      { label: "Exact", value: "exact" }
    ]
    onSelectedValue: function(v) { SettingsService.setDraftShellOverride("launcher.matching", v) }
  }

  SettingChoices {
    label: "Open animation"
    currentValue: SettingsService.draftShellStr(["launcher.animation", "effects.launcher-animation"], "none")
    options: [
      { label: "Instant", value: "none" },
      { label: "Fade", value: "fade" },
      { label: "Pop", value: "pop" }
    ]
    onSelectedValue: function(v) { SettingsService.setDraftShellOverride("launcher.animation", v) }
  }

  PanelSeparator { foreground: PanelStyle.foreground }

  PanelSectionHeader {
    text: "APPEARANCE OVERRIDES"
    foreground: PanelStyle.foreground
    fontFamily: PanelStyle.fontFamily
  }

  SettingFontPicker {
    label: "Launcher font family"
    hint: "Inherits Quickshell General font unless overridden here"
    currentFamily: SettingsService.draftShellStr(["launcher.font-family", "font.launcher-family", "font.family"], Style.resolvedFontFamily)
    overrideKey: "launcher.font-family"
    allowInherit: true
    onPickedFamily: function(f) { SettingsService.setDraftShellOverride("launcher.font-family", f) }
    onClearedOverride: SettingsService.setDraftShellOverride("launcher.font-family", "")
  }

  SettingSlider {
    label: "Launcher font size"
    value: SettingsService.draftShellInt(["launcher.font-size"], Style.font.subtitle)
    minimum: 10
    maximum: 22
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftShellOverride("launcher.font-size", Math.round(v)) }
  }

  SettingSlider {
    label: "Card border width"
    value: SettingsService.draftShellInt(["launcher.border-width"], Math.max(3, Style.borderSize + 1))
    minimum: 0
    maximum: 6
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftShellOverride("launcher.border-width", Math.round(v)) }
  }
}

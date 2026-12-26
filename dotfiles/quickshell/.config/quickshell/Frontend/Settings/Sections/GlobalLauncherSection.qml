import QtQuick
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui
import ".."

// Global placement and matching behavior for Quickshell Launcher (~/.config/hyprvibe/global-shell.toml).
// Font size & border width live under PER-THEME / Bar & Panels.
Column {
  id: root

  width: parent ? parent.width : Style.space(640)
  spacing: Style.space(12)

  readonly property string currentAnchor: LauncherStyle.normalizeAnchor(
    SettingsService.draftGlobalStr(["launcher.anchor"], "center")
  )

  Text {
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: "Global Launcher placement, sizing, and search behavior (~/.config/hyprvibe/global-shell.toml)."
    color: PanelStyle.mutedText
    font.family: PanelStyle.fontFamily
    font.pixelSize: PanelStyle.captionSize
  }

  PanelSectionHeader {
    text: "PLACEMENT"
    foreground: PanelStyle.foreground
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
          onClicked: SettingsService.setDraftGlobalOverride("launcher.anchor", modelData.value)
        }
      }
    }
  }

  SettingSlider {
    label: "Horizontal offset (X)"
    value: SettingsService.draftGlobalInt(["launcher.x-offset"], 0)
    minimum: -200
    maximum: 200
    step: 8
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftGlobalOverride("launcher.x-offset", Math.round(v)) }
  }

  SettingSlider {
    label: "Vertical offset (Y)"
    value: SettingsService.draftGlobalInt(["launcher.y-offset"], 0)
    minimum: -200
    maximum: 200
    step: 8
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftGlobalOverride("launcher.y-offset", Math.round(v)) }
  }

  PanelSeparator { bleedX: Style.space(18); foreground: PanelStyle.foreground }

  PanelSectionHeader {
    text: "SEARCH & MOTION"
    foreground: PanelStyle.foreground
  }

  SettingChoices {
    label: "Matching mode"
    currentValue: SettingsService.draftGlobalStr(["launcher.matching"], "fuzzy")
    options: [
      { label: "Fuzzy", value: "fuzzy" },
      { label: "Prefix", value: "prefix" },
      { label: "Exact", value: "exact" }
    ]
    onSelectedValue: function(v) { SettingsService.setDraftGlobalOverride("launcher.matching", v) }
  }

  SettingChoices {
    label: "Open animation"
    currentValue: SettingsService.draftGlobalStr(["launcher.animation"], "none")
    options: [
      { label: "Instant", value: "none" },
      { label: "Fade", value: "fade" },
      { label: "Pop", value: "pop" }
    ]
    onSelectedValue: function(v) { SettingsService.setDraftGlobalOverride("launcher.animation", v) }
  }

  PanelSeparator { bleedX: Style.space(18); foreground: PanelStyle.foreground }

  PanelSectionHeader {
    text: "CARD SIZING"
    foreground: PanelStyle.foreground
  }

  SettingSlider {
    label: "Launcher font size"
    value: SettingsService.draftGlobalInt(["launcher.font-size"], 15)
    minimum: 10
    maximum: 22
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftGlobalOverride("launcher.font-size", Math.round(v)) }
  }

  SettingSlider {
    label: "Card border width"
    value: SettingsService.draftGlobalInt(["launcher.border-width"], 1)
    minimum: 0
    maximum: 6
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftGlobalOverride("launcher.border-width", Math.round(v)) }
  }
}

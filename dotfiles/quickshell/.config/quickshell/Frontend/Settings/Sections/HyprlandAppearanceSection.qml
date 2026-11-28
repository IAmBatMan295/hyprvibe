import QtQuick
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui
import ".."

// Staged draft controls for Hyprland compositor gaps, borders, window rounding, opacity, blur, and shadows.
Column {
  id: root

  width: parent ? parent.width : Style.space(640)
  spacing: Style.space(12)

  Text {
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: "Applies to Hyprland windows & compositor surfaces (~/.config/hyprvibe/hypr-overrides.lua)."
    color: PanelStyle.mutedText
    font.family: PanelStyle.fontFamily
    font.pixelSize: PanelStyle.captionSize
  }

  PanelSectionHeader {
    text: "GAPS, BORDERS & ROUNDING"
    foreground: PanelStyle.foreground
    fontFamily: PanelStyle.fontFamily
  }

  SettingSlider {
    label: "Inner gaps (gaps_in)"
    hint: "Spacing between tiled windows"
    value: SettingsService.draftHyprState.gaps_in
    minimum: 0
    maximum: 24
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftHyprField("gaps_in", Math.round(v)) }
  }

  SettingSlider {
    label: "Outer gaps (gaps_out)"
    hint: "Spacing between windows and screen edge"
    value: SettingsService.draftHyprState.gaps_out
    minimum: 0
    maximum: 36
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftHyprField("gaps_out", Math.round(v)) }
  }

  SettingSlider {
    label: "Window border size"
    hint: "Thickness of focused and unfocused window borders"
    value: SettingsService.draftHyprState.border_size
    minimum: 0
    maximum: 8
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftHyprField("border_size", Math.round(v)) }
  }

  SettingSlider {
    label: "Window corner rounding"
    hint: "Rounding for Hyprland windows; Quickshell follows only when Shell corner radius is -1"
    value: SettingsService.draftHyprState.rounding
    minimum: 0
    maximum: 24
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftHyprField("rounding", Math.round(v)) }
  }

  PanelSeparator { foreground: PanelStyle.foreground }

  PanelSectionHeader {
    text: "OPACITY, BLUR & SHADOWS"
    foreground: PanelStyle.foreground
    fontFamily: PanelStyle.fontFamily
  }

  SettingSlider {
    label: "Active window opacity"
    hint: "Opacity of the focused window"
    value: SettingsService.draftHyprState.active_opacity
    minimum: 0.60
    maximum: 1.00
    step: 0.02
    displayScale: 100
    integer: true
    suffix: "%"
    onMovedValue: function(v) { SettingsService.setDraftHyprField("active_opacity", Number(v.toFixed(2))) }
  }

  SettingSlider {
    label: "Inactive window opacity"
    hint: "Opacity of unfocused windows"
    value: SettingsService.draftHyprState.inactive_opacity
    minimum: 0.40
    maximum: 1.00
    step: 0.02
    displayScale: 100
    integer: true
    suffix: "%"
    onMovedValue: function(v) { SettingsService.setDraftHyprField("inactive_opacity", Number(v.toFixed(2))) }
  }

  SettingToggle {
    label: "Compositor blur"
    hint: "Frosted blur behind translucent windows and Quickshell overlays"
    checked: SettingsService.draftHyprState.blur_enabled === true
    onToggledValue: function(v) { SettingsService.setDraftHyprField("blur_enabled", v) }
  }

  SettingSlider {
    label: "Blur radius"
    value: SettingsService.draftHyprState.blur_size
    minimum: 1
    maximum: 16
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftHyprField("blur_size", Math.round(v)) }
  }

  SettingSlider {
    label: "Blur passes"
    value: SettingsService.draftHyprState.blur_passes
    minimum: 1
    maximum: 5
    step: 1
    integer: true
    onMovedValue: function(v) { SettingsService.setDraftHyprField("blur_passes", Math.round(v)) }
  }

  SettingToggle {
    label: "Window shadows"
    hint: "Compositor drop shadows under floating and tiled windows"
    checked: SettingsService.draftHyprState.shadow_enabled === true
    onToggledValue: function(v) { SettingsService.setDraftHyprField("shadow_enabled", v) }
  }
}

import QtQuick
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui
import ".."
import "."

// Per-theme Hyprland visual mood (opacity, blur, shadows) + theme-specific special effects.
// Global geometry (gaps, borders, rounding) and motion live in GLOBAL / Display & Input.
Column {
  id: root

  width: parent ? parent.width : Style.space(640)
  spacing: Style.space(12)

  ThemeScopeNotice { width: root.width }

  PanelSectionHeader {
    text: "OPACITY, BLUR & SHADOWS"
    foreground: PanelStyle.foreground
  }

  SettingSlider {
    label: "Active window opacity"
    value: SettingsService.draftThemeHyprReal("active_opacity")
    minimum: 0.60
    maximum: 1.00
    step: 0.02
    displayScale: 100
    integer: true
    suffix: "%"
    onMovedValue: function(v) { SettingsService.setDraftThemeHyprField("active_opacity", Number(v.toFixed(2))) }
  }

  SettingSlider {
    label: "Inactive window opacity"
    value: SettingsService.draftThemeHyprReal("inactive_opacity")
    minimum: 0.40
    maximum: 1.00
    step: 0.02
    displayScale: 100
    integer: true
    suffix: "%"
    onMovedValue: function(v) { SettingsService.setDraftThemeHyprField("inactive_opacity", Number(v.toFixed(2))) }
  }

  SettingToggle {
    label: "Compositor blur"
    hint: "Frosted blur behind translucent windows and Quickshell overlays"
    checked: SettingsService.draftThemeHyprBool("blur_enabled")
    onToggledValue: function(v) { SettingsService.setDraftThemeHyprField("blur_enabled", v) }
  }

  SettingSlider {
    label: "Blur radius"
    value: SettingsService.draftThemeHyprInt("blur_size")
    minimum: 1
    maximum: 16
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftThemeHyprField("blur_size", Math.round(v)) }
  }

  SettingSlider {
    label: "Blur passes"
    value: SettingsService.draftThemeHyprInt("blur_passes")
    minimum: 1
    maximum: 5
    step: 1
    integer: true
    onMovedValue: function(v) { SettingsService.setDraftThemeHyprField("blur_passes", Math.round(v)) }
  }

  SettingToggle {
    label: "Window shadows"
    checked: SettingsService.draftThemeHyprBool("shadow_enabled")
    onToggledValue: function(v) { SettingsService.setDraftThemeHyprField("shadow_enabled", v) }
  }

  PanelSeparator { bleedX: Style.space(18); foreground: PanelStyle.foreground }

  PanelSectionHeader {
    text: "SPECIAL VISUAL EFFECTS"
    foreground: PanelStyle.foreground
  }

  SettingToggle {
    label: "Visual effects engine"
    hint: "Master switch for glitch & CRT visual effects (OFF by default except iron-man)"
    checked: SettingsService.draftThemeBool(["effects.enabled"], false)
    onToggledValue: function(v) { SettingsService.setDraftThemeSetting("effects.enabled", v) }
  }

  SettingChoices {
    label: "Bar glitch effect"
    currentValue: SettingsService.draftThemeStr(["effects.bar-glitch"], "none")
    options: [
      { label: "Off", value: "none" },
      { label: "Spatial", value: "spatial" },
      { label: "Data", value: "data" },
      { label: "Combo", value: "combo" }
    ]
    onSelectedValue: function(v) { SettingsService.setDraftThemeSetting("effects.bar-glitch", v) }
  }
}

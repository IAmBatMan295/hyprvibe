import QtQuick
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui
import ".."
import "."

// Per-theme Hyprland window appearance (gaps, borders, rounding, opacity, blur, shadows) + Quickshell special effects engine.
Column {
  id: root

  width: parent ? parent.width : Style.space(640)
  spacing: Style.space(12)

  ThemeScopeNotice { width: root.width }

  PanelSectionHeader {
    text: "GAPS, BORDERS & ROUNDING"
    foreground: PanelStyle.foreground
  }

  SettingSlider {
    label: "Inner gaps (gaps_in)"
    hint: "Spacing between tiled windows for this theme"
    value: SettingsService.draftThemeHyprInt("gaps_in")
    minimum: 0
    maximum: 24
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftThemeHyprField("gaps_in", Math.round(v)) }
  }

  SettingSlider {
    label: "Outer gaps (gaps_out)"
    hint: "Spacing between windows and screen edge"
    value: SettingsService.draftThemeHyprInt("gaps_out")
    minimum: 0
    maximum: 36
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftThemeHyprField("gaps_out", Math.round(v)) }
  }

  SettingSlider {
    label: "Window border size"
    value: SettingsService.draftThemeHyprInt("border_size")
    minimum: 0
    maximum: 8
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftThemeHyprField("border_size", Math.round(v)) }
  }

  SettingSlider {
    label: "Window corner rounding"
    hint: "Rounding for Hyprland windows; Quickshell & Dunst follow when Shell corner radius is -1"
    value: SettingsService.draftThemeHyprInt("rounding")
    minimum: 0
    maximum: 24
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftThemeHyprField("rounding", Math.round(v)) }
  }

  PanelSeparator { foreground: PanelStyle.foreground }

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

  PanelSeparator { foreground: PanelStyle.foreground }

  PanelSectionHeader {
    text: "SPECIAL VISUAL EFFECTS"
    foreground: PanelStyle.foreground
  }

  SettingToggle {
    label: "UI animations"
    hint: "Smooth bar slide, panel fade, and launcher open transitions"
    checked: SettingsService.draftThemeBool(["effects.animations"], true)
    onToggledValue: function(v) { SettingsService.setDraftThemeSetting("effects.animations", v) }
  }

  SettingToggle {
    label: "Visual effects engine"
    hint: "Master switch for glitch effects & custom Iron Man gauges (OFF by default except iron-man)"
    checked: SettingsService.draftThemeBool(["effects.enabled"], false)
    onToggledValue: function(v) { SettingsService.setDraftThemeSetting("effects.enabled", v) }
  }

  SettingChoices {
    label: "Bar CPU gauge"
    currentValue: SettingsService.draftThemeStr(["effects.bar-cpu-style"], "text")
    options: [
      { label: "Classic Text", value: "text" },
      { label: "Arc Reactor", value: "arc-reactor" }
    ]
    onSelectedValue: function(v) { SettingsService.setDraftThemeSetting("effects.bar-cpu-style", v) }
  }

  SettingChoices {
    label: "Bar RAM gauge"
    currentValue: SettingsService.draftThemeStr(["effects.bar-ram-style"], "text")
    options: [
      { label: "Classic Text", value: "text" },
      { label: "Silicon Die", value: "silicon-die" }
    ]
    onSelectedValue: function(v) { SettingsService.setDraftThemeSetting("effects.bar-ram-style", v) }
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

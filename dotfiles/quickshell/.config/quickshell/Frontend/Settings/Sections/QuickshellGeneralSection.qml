import QtQuick
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui
import ".."

// Staged draft defaults shared across Quickshell surfaces only (Bar, Panels, Launcher, Settings).
Column {
  id: root

  width: parent ? parent.width : Style.space(640)
  spacing: Style.space(12)

  Text {
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: "Applies to Quickshell overlays only (Bar, Panels, Launcher, Settings). Does not alter Hyprland windows or apps."
    color: PanelStyle.mutedText
    font.family: PanelStyle.fontFamily
    font.pixelSize: PanelStyle.captionSize
  }

  PanelSectionHeader {
    text: "SHELL TYPOGRAPHY & SCALE"
    foreground: PanelStyle.foreground
    fontFamily: PanelStyle.fontFamily
  }

  SettingFontPicker {
    label: "Shell font family"
    hint: "Shared across Bar, Panels, and Launcher unless overridden per section"
    currentFamily: SettingsService.draftShellStr(["font.family"], Style.resolvedFontFamily)
    overrideKey: "font.family"
    allowInherit: true
    onPickedFamily: function(f) { SettingsService.setDraftShellOverride("font.family", f) }
    onClearedOverride: SettingsService.setDraftShellOverride("font.family", "")
  }

  SettingSlider {
    label: "Shell font size"
    hint: "Scales Quickshell typography and spacing proportionally"
    value: SettingsService.draftShellInt(["font.base-size"], 14)
    minimum: 10
    maximum: 20
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftShellOverride("font.base-size", Math.round(v)) }
  }

  SettingSlider {
    label: "Shell spacing scale"
    hint: "Multiplier applied to Quickshell gaps and padding"
    value: SettingsService.draftShellReal(["spacing.scale"], 1.0)
    minimum: 0.75
    maximum: 1.40
    step: 0.05
    decimals: 2
    suffix: "x"
    onMovedValue: function(v) { SettingsService.setDraftShellOverride("spacing.scale", Number(v.toFixed(2))) }
  }

  PanelSeparator { foreground: PanelStyle.foreground }

  PanelSectionHeader {
    text: "SHELL GEOMETRY"
    foreground: PanelStyle.foreground
    fontFamily: PanelStyle.fontFamily
  }

  SettingSlider {
    label: "Shell corner radius"
    hint: "-1 follows Hyprland rounding; 0+ overrides Bar, Panels & Launcher without changing Hyprland windows"
    value: SettingsService.draftShellInt(["corner.radius"], -1)
    minimum: -1
    maximum: 20
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) {
      var iv = Math.round(v)
      SettingsService.setDraftShellOverride("corner.radius", iv < 0 ? "" : iv)
    }
  }

  PanelSeparator { foreground: PanelStyle.foreground }

  PanelSectionHeader {
    text: "EFFECTS & ANIMATIONS"
    foreground: PanelStyle.foreground
    fontFamily: PanelStyle.fontFamily
  }

  SettingToggle {
    label: "UI animations"
    hint: "Smooth bar slide, panel fade, and launcher open transitions"
    checked: SettingsService.draftShellBool(["effects.animations"], true)
    onToggledValue: function(v) { SettingsService.setDraftShellOverride("effects.animations", v) }
  }

  SettingToggle {
    label: "Visual effects engine"
    hint: "Enables theme glitch accents, CRT scanlines, and custom gauges"
    checked: SettingsService.draftShellBool(["effects.enabled"], false)
    onToggledValue: function(v) { SettingsService.setDraftShellOverride("effects.enabled", v) }
  }

  SettingSlider {
    label: "CRT scanline opacity"
    hint: "Scanline overlay intensity when Visual effects engine is enabled"
    value: SettingsService.draftShellReal(["effects.crt-scanline-alpha"], 0.24)
    minimum: 0.0
    maximum: 0.45
    step: 0.02
    displayScale: 100
    integer: true
    suffix: "%"
    onMovedValue: function(v) { SettingsService.setDraftShellOverride("effects.crt-scanline-alpha", Number(v.toFixed(2))) }
  }
}

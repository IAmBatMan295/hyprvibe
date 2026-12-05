import QtQuick
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui
import ".."
import "."

// Per-theme Quickshell visual appearance: Bar sizing/transparency, Panels surface, Launcher sizing, spacing & corner radius.
Column {
  id: root

  width: parent ? parent.width : Style.space(640)
  spacing: Style.space(12)

  ThemeScopeNotice { width: root.width }

  PanelSectionHeader {
    text: "BAR APPEARANCE"
    foreground: PanelStyle.foreground
  }

  SettingToggle {
    label: "Transparent bar surface"
    hint: "Blend bar into wallpaper per theme instead of opaque surface fill"
    checked: SettingsService.draftThemeBool(["bar.transparent"], false)
    onToggledValue: function(v) { SettingsService.setDraftThemeSetting("bar.transparent", v) }
  }

  SettingSlider {
    label: "Bar height"
    hint: "Top/bottom bar height in pixels (scales with global Quickshell UI scale)"
    value: SettingsService.draftThemeInt(["bar.size-horizontal"], 26)
    minimum: 20
    maximum: 64
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftThemeSetting("bar.size-horizontal", Math.round(v)) }
  }

  SettingSlider {
    label: "Vertical bar width"
    hint: "Left/right bar width in pixels"
    value: SettingsService.draftThemeInt(["bar.size-vertical"], 28)
    minimum: 22
    maximum: 64
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftThemeSetting("bar.size-vertical", Math.round(v)) }
  }

  SettingSlider {
    label: "Bar text size"
    value: SettingsService.draftThemeInt(["bar.font-size", "font.base-size"], Style.font.body)
    minimum: 9
    maximum: 20
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftThemeSetting("bar.font-size", Math.round(v)) }
  }

  SettingSlider {
    label: "Bar icon size"
    value: SettingsService.draftThemeInt(["bar.icon-font"], 13)
    minimum: 10
    maximum: 22
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftThemeSetting("bar.icon-font", Math.round(v)) }
  }

  PanelSeparator { foreground: PanelStyle.foreground }

  PanelSectionHeader {
    text: "PANELS SURFACE"
    foreground: PanelStyle.foreground
  }

  SettingSlider {
    label: "Background opacity"
    hint: "Translucent surface alpha behind popup panels"
    value: SettingsService.draftThemeReal(["panels.background-alpha"], 0.85)
    minimum: 0.40
    maximum: 1.0
    step: 0.02
    displayScale: 100
    integer: true
    suffix: "%"
    onMovedValue: function(v) { SettingsService.setDraftThemeSetting("panels.background-alpha", Number(v.toFixed(2))) }
  }

  SettingSlider {
    label: "Inner padding"
    hint: "Margin inside panel card edges"
    value: SettingsService.draftThemeInt(["panels.padding"], Style.space(12))
    minimum: 6
    maximum: 28
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftThemeSetting("panels.padding", Math.round(v)) }
  }

  SettingSlider {
    label: "Max scroll viewport height"
    hint: "Maximum list height before popup panels scroll"
    value: SettingsService.draftThemeInt(["panels.max-height"], Style.space(520))
    minimum: 320
    maximum: 820
    step: 20
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftThemeSetting("panels.max-height", Math.round(v)) }
  }

  PanelSeparator { foreground: PanelStyle.foreground }

  PanelSectionHeader {
    text: "LAUNCHER & SHARED GEOMETRY"
    foreground: PanelStyle.foreground
  }

  SettingSlider {
    label: "Launcher font size"
    value: SettingsService.draftThemeInt(["launcher.font-size"], Style.font.subtitle)
    minimum: 10
    maximum: 22
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftThemeSetting("launcher.font-size", Math.round(v)) }
  }

  SettingSlider {
    label: "Card border width"
    value: SettingsService.draftThemeInt(["launcher.border-width"], Math.max(3, Style.borderSize + 1))
    minimum: 0
    maximum: 6
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftThemeSetting("launcher.border-width", Math.round(v)) }
  }

  SettingSlider {
    label: "Shell spacing scale"
    hint: "Multiplier applied to Quickshell gaps and padding"
    value: SettingsService.draftThemeReal(["spacing.scale"], 1.0)
    minimum: 0.75
    maximum: 1.40
    step: 0.05
    decimals: 2
    suffix: "x"
    onMovedValue: function(v) { SettingsService.setDraftThemeSetting("spacing.scale", Number(v.toFixed(2))) }
  }

  SettingSlider {
    label: "Shell corner radius"
    hint: "-1 follows theme Hyprland rounding; 0+ overrides Bar, Panels & Launcher corners"
    value: SettingsService.draftThemeInt(["corner.radius"], -1)
    minimum: -1
    maximum: 20
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) {
      var iv = Math.round(v)
      SettingsService.setDraftThemeSetting("corner.radius", iv < 0 ? "" : iv)
    }
  }
}

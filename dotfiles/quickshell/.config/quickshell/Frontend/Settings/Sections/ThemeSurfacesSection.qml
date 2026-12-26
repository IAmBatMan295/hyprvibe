import QtQuick
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui
import ".."
import "."

// Per-theme Quickshell surface translucency (bar, popup panels, launcher, and Polkit overlay).
// Sizing & spacing live in GLOBAL / Display & Geometry, Bar Layout, and Launcher.
Column {
  id: root

  width: parent ? parent.width : Style.space(640)
  spacing: Style.space(12)

  ThemeScopeNotice { width: root.width }

  PanelSectionHeader {
    text: "BAR & OVERLAY SURFACES"
    foreground: PanelStyle.foreground
  }

  SettingToggle {
    label: "Transparent bar surface"
    hint: "Blend bar into wallpaper per theme instead of opaque surface fill"
    checked: SettingsService.draftThemeBool(["bar.transparent"], false)
    onToggledValue: function(v) { SettingsService.setDraftThemeSetting("bar.transparent", v) }
  }

  SettingSlider {
    label: "Popup panels opacity"
    hint: "Translucent surface alpha behind Audio, Bluetooth, Network & Settings panels"
    value: SettingsService.draftThemeReal(["panels.background-alpha"], 0.90)
    minimum: 0.40
    maximum: 1.0
    step: 0.02
    displayScale: 100
    integer: true
    suffix: "%"
    onMovedValue: function(v) { SettingsService.setDraftThemeSetting("panels.background-alpha", Number(v.toFixed(2))) }
  }

  SettingSlider {
    label: "Launcher background opacity"
    hint: "Surface opacity for App Launcher, Clipboard, Theme & Helper menus"
    value: SettingsService.draftThemeReal(["launcher.background-alpha"], 0.85)
    minimum: 0.40
    maximum: 1.0
    step: 0.02
    displayScale: 100
    integer: true
    suffix: "%"
    onMovedValue: function(v) { SettingsService.setDraftThemeSetting("launcher.background-alpha", Number(v.toFixed(2))) }
  }

  SettingSlider {
    label: "Polkit dialog opacity"
    hint: "Surface opacity for the native privilege-elevation authentication dialog"
    value: SettingsService.draftThemeReal(["polkit.background-alpha"], 0.88)
    minimum: 0.40
    maximum: 1.0
    step: 0.02
    displayScale: 100
    integer: true
    suffix: "%"
    onMovedValue: function(v) { SettingsService.setDraftThemeSetting("polkit.background-alpha", Number(v.toFixed(2))) }
  }
}

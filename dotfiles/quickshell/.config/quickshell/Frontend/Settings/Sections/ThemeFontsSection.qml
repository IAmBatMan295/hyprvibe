import QtQuick
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui
import ".."
import "."

// Per-theme typography controls editing fonts.toml ([roles] heading/body/mono/clock, [apps] terminal/gtk) & font.base-size.
Column {
  id: root

  width: parent ? parent.width : Style.space(640)
  spacing: Style.space(12)

  ThemeScopeNotice { width: root.width }

  PanelSectionHeader {
    text: "THEME TYPOGRAPHY ROLES"
    foreground: PanelStyle.foreground
  }

  SettingFontPicker {
    label: "Heading font"
    hint: "Section titles, panel headers, Polkit & launcher header, lock clock (fonts.toml [roles].heading)"
    currentFamily: SettingsService.draftThemeFontStr("roles.heading", "JetBrainsMono Nerd Font")
    canReset: SettingsService.draftThemeFontIsOverridden("roles.heading")
    allowInherit: true
    onPickedFamily: function(f) { SettingsService.setDraftThemeFont("roles.heading", f) }
    onClearedOverride: SettingsService.setDraftThemeFont("roles.heading", "")
  }

  SettingFontPicker {
    label: "Body font"
    hint: "UI labels, buttons, panels, notifications, lock inputs & SDDM (fonts.toml [roles].body)"
    currentFamily: SettingsService.draftThemeFontStr("roles.body", "JetBrainsMono Nerd Font")
    canReset: SettingsService.draftThemeFontIsOverridden("roles.body")
    allowInherit: true
    onPickedFamily: function(f) { SettingsService.setDraftThemeFont("roles.body", f) }
    onClearedOverride: SettingsService.setDraftThemeFont("roles.body", "")
  }

  SettingFontPicker {
    label: "Mono / Telemetry font"
    hint: "CPU/RAM/workspaces, numeric readouts, diffs & action IDs (fonts.toml [roles].mono)"
    currentFamily: SettingsService.draftThemeFontStr("roles.mono", "JetBrainsMono Nerd Font")
    canReset: SettingsService.draftThemeFontIsOverridden("roles.mono")
    allowInherit: true
    onPickedFamily: function(f) { SettingsService.setDraftThemeFont("roles.mono", f) }
    onClearedOverride: SettingsService.setDraftThemeFont("roles.mono", "")
  }

  PanelSeparator { foreground: PanelStyle.foreground }

  PanelSectionHeader {
    text: "CLOCK FONT"
    foreground: PanelStyle.foreground
  }

  SettingFontPicker {
    label: "Clock font"
    hint: "Status bar clock, lock screen clock & SDDM login clock (fonts.toml [roles].clock)"
    currentFamily: SettingsService.draftThemeFontStr("roles.clock", "JetBrainsMono Nerd Font")
    canReset: SettingsService.draftThemeFontIsOverridden("roles.clock")
    allowInherit: true
    onPickedFamily: function(f) { SettingsService.setDraftThemeFont("roles.clock", f) }
    onClearedOverride: SettingsService.setDraftThemeFont("roles.clock", "")
  }

  PanelSeparator { foreground: PanelStyle.foreground }

  PanelSectionHeader {
    text: "APPLICATION FONTS"
    foreground: PanelStyle.foreground
  }

  SettingFontPicker {
    label: "Terminal font (Foot)"
    hint: "Monospace font for Foot terminal sessions (fonts.toml [apps].terminal)"
    currentFamily: SettingsService.draftThemeFontStr("apps.terminal", "JetBrainsMono Nerd Font")
    canReset: SettingsService.draftThemeFontIsOverridden("apps.terminal")
    allowInherit: true
    onPickedFamily: function(f) { SettingsService.setDraftThemeFont("apps.terminal", f) }
    onClearedOverride: SettingsService.setDraftThemeFont("apps.terminal", "")
  }

  SettingFontPicker {
    label: "GTK app font"
    hint: "Interface font for GTK2/GTK3/GTK4 apps synced via GSettings (fonts.toml [apps].gtk)"
    currentFamily: SettingsService.draftThemeFontStr("apps.gtk", "JetBrainsMono Nerd Font")
    canReset: SettingsService.draftThemeFontIsOverridden("apps.gtk")
    allowInherit: true
    onPickedFamily: function(f) { SettingsService.setDraftThemeFont("apps.gtk", f) }
    onClearedOverride: SettingsService.setDraftThemeFont("apps.gtk", "")
  }

  PanelSeparator { foreground: PanelStyle.foreground }

  PanelSectionHeader {
    text: "BASE FONT SIZE"
    foreground: PanelStyle.foreground
  }

  SettingSlider {
    label: "Shell base font size"
    hint: "Scales Quickshell typography, GTK pt size, and Dunst notifications per theme"
    value: SettingsService.draftThemeInt(["font.base-size"], 14)
    minimum: 10
    maximum: 20
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftThemeSetting("font.base-size", Math.round(v)) }
  }
}

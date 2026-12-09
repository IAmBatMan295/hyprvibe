import QtQuick
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui
import ".."

// Staged draft controls for global display scaling, VRR, compositor animations, and pointer input.
Column {
  id: root

  width: parent ? parent.width : Style.space(640)
  spacing: Style.space(12)

  Text {
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: "Global display scaling and compositor input behavior. Persists across all themes (~/.config/hyprvibe/global-shell.toml & hypr-global.lua)."
    color: PanelStyle.mutedText
    font.family: PanelStyle.fontFamily
    font.pixelSize: PanelStyle.captionSize
  }

  PanelSectionHeader {
    text: "DISPLAY & SCALING"
    foreground: PanelStyle.foreground
  }

  SettingSlider {
    label: "Quickshell UI scale"
    hint: "Master scale for Bar, Panels, Launcher, Settings, and Polkit across all themes"
    value: SettingsService.draftGlobalReal(["ui.scale"], 1.0)
    minimum: 0.75
    maximum: 1.60
    step: 0.05
    decimals: 2
    suffix: "x"
    onMovedValue: function(v) { SettingsService.setDraftGlobalOverride("ui.scale", Number(v.toFixed(2))) }
  }

  SettingToggle {
    label: "Auto display scale"
    hint: "Use per-monitor hardware DPI scaling from monitors.lua (" + Number(SettingsService.detectedMonitorScale || 1.0).toFixed(2) + "x active)"
    checked: !(Number(SettingsService.draftHyprGlobal.monitor_scale) > 0)
    onToggledValue: function(autoOn) {
      if (autoOn) {
        SettingsService.setDraftHyprGlobalField("monitor_scale", 0)
      } else {
        var cur = Number(SettingsService.detectedMonitorScale || 1.0)
        var snapped = Math.round(Math.max(0.75, Math.min(2.50, cur)) / 0.05) * 0.05
        SettingsService.setDraftHyprGlobalField("monitor_scale", Number(snapped.toFixed(2)))
      }
    }
  }

  SettingSlider {
    label: "Display scale"
    hint: "Compositor scale override across all displays in 0.05x steps (" + (Number(SettingsService.draftHyprGlobal.monitor_scale) > 0
      ? "custom override active"
      : ("auto " + Number(SettingsService.detectedMonitorScale || 1.0).toFixed(2) + "x")) + ")"
    value: Number(SettingsService.draftHyprGlobal.monitor_scale) > 0
      ? Number(SettingsService.draftHyprGlobal.monitor_scale)
      : Number(SettingsService.detectedMonitorScale || 1.0)
    minimum: 0.75
    maximum: 2.50
    step: 0.05
    decimals: 2
    suffix: "x"
    onMovedValue: function(v) { SettingsService.setDraftHyprGlobalField("monitor_scale", Number(v.toFixed(2))) }
  }

  SettingChoices {
    label: "Variable Refresh Rate (VRR)"
    hint: "Adaptive sync: Off, Always active, or Fullscreen apps/games only"
    currentValue: SettingsService.draftHyprGlobal.vrr
    options: [
      { label: "Off", value: 0 },
      { label: "Always", value: 1 },
      { label: "Fullscreen", value: 2 }
    ]
    onSelectedValue: function(v) { SettingsService.setDraftHyprGlobalField("vrr", v) }
  }

  PanelSeparator { foreground: PanelStyle.foreground }

  PanelSectionHeader {
    text: "MOTION & POINTER INPUT"
    foreground: PanelStyle.foreground
  }

  SettingToggle {
    label: "Hyprland animations"
    hint: "Global compositor window, workspace, and layer open/close motion"
    checked: SettingsService.draftHyprGlobal.animations_enabled === true
    onToggledValue: function(v) { SettingsService.setDraftHyprGlobalField("animations_enabled", v) }
  }

  SettingChoices {
    label: "Mouse focus policy"
    hint: "Cursor follows pointer, Click focuses strictly on press, Disabled ignores hover"
    currentValue: SettingsService.draftHyprGlobal.follow_mouse
    options: [
      { label: "Cursor", value: 1 },
      { label: "Click", value: 2 },
      { label: "Disabled", value: 0 }
    ]
    onSelectedValue: function(v) { SettingsService.setDraftHyprGlobalField("follow_mouse", v) }
  }

  SettingToggle {
    label: "Touchpad natural scroll"
    hint: "Invert two-finger scroll direction on touchpads"
    checked: SettingsService.draftHyprGlobal.natural_scroll === true
    onToggledValue: function(v) { SettingsService.setDraftHyprGlobalField("natural_scroll", v) }
  }
}

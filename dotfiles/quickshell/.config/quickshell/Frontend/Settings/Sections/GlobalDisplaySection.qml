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

  SettingSlider {
    label: "Window corner rounding"
    hint: "Global continuous squircle rounding for Hyprland, Quickshell, Hyprlock, SDDM, Dunst & GTK"
    value: Number(SettingsService.draftHyprGlobal.rounding || 0)
    minimum: 0
    maximum: 24
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftHyprGlobalField("rounding", Math.round(v)) }
  }

  SettingSlider {
    label: "Inner gaps (gaps_in)"
    hint: "Spacing between tiled windows across all themes"
    value: Number(SettingsService.draftHyprGlobal.gaps_in !== undefined ? SettingsService.draftHyprGlobal.gaps_in : 3)
    minimum: 0
    maximum: 24
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftHyprGlobalField("gaps_in", Math.round(v)) }
  }

  SettingSlider {
    label: "Outer gaps (gaps_out)"
    hint: "Spacing between windows and screen edge across all themes"
    value: Number(SettingsService.draftHyprGlobal.gaps_out !== undefined ? SettingsService.draftHyprGlobal.gaps_out : 5)
    minimum: 0
    maximum: 36
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftHyprGlobalField("gaps_out", Math.round(v)) }
  }

  SettingSlider {
    label: "Window border size"
    hint: "Compositor window border thickness across all themes"
    value: Number(SettingsService.draftHyprGlobal.border_size !== undefined ? SettingsService.draftHyprGlobal.border_size : 2)
    minimum: 0
    maximum: 8
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftHyprGlobalField("border_size", Math.round(v)) }
  }

  PanelSeparator { bleedX: Style.space(18); foreground: PanelStyle.foreground }

  PanelSectionHeader {
    text: "SHELL SIZING & PANELS"
    foreground: PanelStyle.foreground
  }

  SettingSlider {
    label: "Shell base font size"
    hint: "Scales Quickshell typography, GTK pt size, and Dunst notifications globally"
    value: SettingsService.draftGlobalInt(["font.base-size"], 14)
    minimum: 10
    maximum: 20
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftGlobalOverride("font.base-size", Math.round(v)) }
  }

  SettingSlider {
    label: "Shell spacing scale"
    hint: "Multiplier applied to Quickshell gaps and padding"
    value: SettingsService.draftGlobalReal(["spacing.scale"], 1.0)
    minimum: 0.75
    maximum: 1.40
    step: 0.05
    decimals: 2
    suffix: "x"
    onMovedValue: function(v) { SettingsService.setDraftGlobalOverride("spacing.scale", Number(v.toFixed(2))) }
  }

  SettingSlider {
    label: "Panel inner padding"
    hint: "Margin inside popup panel card edges"
    value: SettingsService.draftGlobalInt(["panels.padding"], 12)
    minimum: 6
    maximum: 28
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftGlobalOverride("panels.padding", Math.round(v)) }
  }

  SettingSlider {
    label: "Panel max scroll height"
    hint: "Maximum list height before popup panels scroll"
    value: SettingsService.draftGlobalInt(["panels.max-height"], 520)
    minimum: 320
    maximum: 820
    step: 20
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftGlobalOverride("panels.max-height", Math.round(v)) }
  }

  PanelSeparator { bleedX: Style.space(18); foreground: PanelStyle.foreground }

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

  SettingToggle {
    label: "UI animations"
    hint: "Smooth bar slide, panel fade, and launcher open transitions across all themes"
    checked: SettingsService.draftGlobalStr(["effects.animations"], "true").toLowerCase() !== "false"
    onToggledValue: function(v) { SettingsService.setDraftGlobalOverride("effects.animations", v) }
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

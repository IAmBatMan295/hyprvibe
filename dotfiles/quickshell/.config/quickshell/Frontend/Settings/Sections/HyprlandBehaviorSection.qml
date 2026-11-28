import QtQuick
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui
import ".."

// Staged draft controls for Hyprland compositor animations, VRR display mode, and pointer behavior.
Column {
  id: root

  width: parent ? parent.width : Style.space(640)
  spacing: Style.space(12)

  Text {
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: "Applies to Hyprland compositor behavior, display sync, and pointer input (~/.config/hyprvibe/hypr-overrides.lua)."
    color: PanelStyle.mutedText
    font.family: PanelStyle.fontFamily
    font.pixelSize: PanelStyle.captionSize
  }

  PanelSectionHeader {
    text: "ANIMATIONS & DISPLAY"
    foreground: PanelStyle.foreground
    fontFamily: PanelStyle.fontFamily
  }

  SettingToggle {
    label: "Hyprland animations"
    hint: "Compositor window, workspace, and layer open/close motion"
    checked: SettingsService.draftHyprState.animations_enabled === true
    onToggledValue: function(v) { SettingsService.setDraftHyprField("animations_enabled", v) }
  }

  SettingChoices {
    label: "Variable Refresh Rate (VRR)"
    hint: "Adaptive sync: Off, Always active, or Fullscreen apps/games only"
    currentValue: SettingsService.draftHyprState.vrr
    options: [
      { label: "Off", value: 0 },
      { label: "Always", value: 1 },
      { label: "Fullscreen", value: 2 }
    ]
    onSelectedValue: function(v) { SettingsService.setDraftHyprField("vrr", v) }
  }

  PanelSeparator { foreground: PanelStyle.foreground }

  PanelSectionHeader {
    text: "POINTER & TOUCHPAD"
    foreground: PanelStyle.foreground
    fontFamily: PanelStyle.fontFamily
  }

  SettingChoices {
    label: "Mouse focus policy"
    hint: "Cursor follows pointer, Click focuses strictly on press, Disabled ignores hover"
    currentValue: SettingsService.draftHyprState.follow_mouse
    options: [
      { label: "Cursor", value: 1 },
      { label: "Click", value: 2 },
      { label: "Disabled", value: 0 }
    ]
    onSelectedValue: function(v) { SettingsService.setDraftHyprField("follow_mouse", v) }
  }

  SettingToggle {
    label: "Touchpad natural scroll"
    hint: "Invert two-finger scroll direction on touchpads"
    checked: SettingsService.draftHyprState.natural_scroll === true
    onToggledValue: function(v) { SettingsService.setDraftHyprField("natural_scroll", v) }
  }
}

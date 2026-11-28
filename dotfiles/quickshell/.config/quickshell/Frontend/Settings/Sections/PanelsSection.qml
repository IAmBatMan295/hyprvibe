import QtQuick
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui
import ".."

// Staged draft controls shared across Audio, Bluetooth, Network, Battery, and Settings popup cards.
Column {
  id: root

  width: parent ? parent.width : Style.space(640)
  spacing: Style.space(12)

  Text {
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: "Applies to Quickshell popup cards only (Audio, Bluetooth, Network, Battery, Settings). Corner radius inherits QUICKSHELL / General."
    color: PanelStyle.mutedText
    font.family: PanelStyle.fontFamily
    font.pixelSize: PanelStyle.captionSize
  }

  PanelSectionHeader {
    text: "PANEL SURFACE"
    foreground: PanelStyle.foreground
    fontFamily: PanelStyle.fontFamily
  }

  SettingSlider {
    label: "Background opacity"
    hint: "Translucent surface alpha behind panels"
    value: {
      if ("panels.background-alpha" in (SettingsService.draftShellOverrides || {})) {
        return SettingsService.draftShellReal(["panels.background-alpha"], 0.85)
      }
      var popAlpha = SettingsService.draftShellReal(["popups.background-alpha"], 0.85)
      return popAlpha < 0.999 ? popAlpha : 0.85
    }
    minimum: 0.40
    maximum: 1.0
    step: 0.02
    displayScale: 100
    integer: true
    suffix: "%"
    onMovedValue: function(v) { SettingsService.setDraftShellOverride("panels.background-alpha", Number(v.toFixed(2))) }
  }

  SettingSlider {
    label: "Inner padding"
    hint: "Margin inside panel card edges"
    value: SettingsService.draftShellInt(["panels.padding"], Style.space(12))
    minimum: 6
    maximum: 28
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftShellOverride("panels.padding", Math.round(v)) }
  }

  PanelSeparator { foreground: PanelStyle.foreground }

  PanelSectionHeader {
    text: "VIEWPORT & TYPOGRAPHY"
    foreground: PanelStyle.foreground
    fontFamily: PanelStyle.fontFamily
  }

  SettingSlider {
    label: "Max scroll viewport height"
    hint: "Maximum list height before popup panels begin scrolling"
    value: SettingsService.draftShellInt(["panels.max-height"], Style.space(520))
    minimum: 320
    maximum: 820
    step: 20
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftShellOverride("panels.max-height", Math.round(v)) }
  }

  SettingFontPicker {
    label: "Panels font family"
    hint: "Inherits Quickshell General font unless overridden here"
    currentFamily: SettingsService.draftShellStr(["panels.font-family", "font.panels-family", "font.family"], Style.resolvedFontFamily)
    overrideKey: "panels.font-family"
    allowInherit: true
    onPickedFamily: function(f) { SettingsService.setDraftShellOverride("panels.font-family", f) }
    onClearedOverride: SettingsService.setDraftShellOverride("panels.font-family", "")
  }
}

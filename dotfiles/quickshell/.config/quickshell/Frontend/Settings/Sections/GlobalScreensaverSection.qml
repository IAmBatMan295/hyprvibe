import QtQuick
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui
import ".."

// Global pixel-art screensaver speed, max tail length, and active brightness dim (~/.config/hyprvibe/global-shell.toml).
Column {
  id: root

  width: parent ? parent.width : Style.space(640)
  spacing: Style.space(12)

  Text {
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: "Global pixel-art OLED screensaver preferences (~/.config/hyprvibe/global-shell.toml). Interrupt only on keypress or mouse click."
    color: PanelStyle.mutedText
    font.family: PanelStyle.fontFamily
    font.pixelSize: PanelStyle.captionSize
  }

  PanelSectionHeader {
    text: "SIMULATION & DISPLAY"
    foreground: PanelStyle.foreground
  }

  SettingSlider {
    label: "Snake step interval"
    hint: "Milliseconds per grid cell advance (lower is faster movement)"
    value: SettingsService.draftGlobalInt(["screensaver.speed-ms"], 40)
    minimum: 20
    maximum: 200
    step: 5
    integer: true
    suffix: " ms"
    onMovedValue: function(v) { SettingsService.setDraftGlobalOverride("screensaver.speed-ms", Math.round(v)) }
  }

  SettingSlider {
    label: "Max length before reset"
    hint: "Segment count reached before snake respawns with a fresh theme accent color"
    value: SettingsService.draftGlobalInt(["screensaver.max-length"], 16)
    minimum: 6
    maximum: 40
    step: 1
    integer: true
    suffix: " seg"
    onMovedValue: function(v) { SettingsService.setDraftGlobalOverride("screensaver.max-length", Math.round(v)) }
  }

  SettingSlider {
    label: "Overlay brightness"
    hint: "Backlight level applied while screensaver overlay is active (restored on close)"
    value: SettingsService.draftGlobalInt(["screensaver.dim-brightness"], 15)
    minimum: 5
    maximum: 100
    step: 5
    integer: true
    suffix: "%"
    onMovedValue: function(v) { SettingsService.setDraftGlobalOverride("screensaver.dim-brightness", Math.round(v)) }
  }
}

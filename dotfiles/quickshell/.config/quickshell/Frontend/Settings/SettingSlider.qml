import QtQuick
import qs.Backend.Config
import qs.Frontend.Styles
import qs.Frontend.Ui

// Labeled slider sizing proportionally to available row width cleanly.
SettingRow {
  id: root

  property real value: 0
  property real minimum: 0
  property real maximum: 1
  property real step: 0.05
  property bool integer: false
  property string suffix: ""
  property real displayScale: 1
  property int decimals: 0

  signal movedValue(real val)

  readonly property int readoutWidth: Style.space(52)
  readonly property int trackWidth: root.stacked
    ? Math.max(Style.space(120), Math.round(root.width - readoutWidth - Style.space(10)))
    : Math.min(Style.space(220), Math.max(Style.space(110), Math.round(root.width * 0.34)))

  controlWidth: trackWidth + Style.space(10) + readoutWidth

  Row {
    spacing: Style.space(10)

    PanelSlider {
      id: slider
      width: root.trackWidth
      anchors.verticalCenter: parent.verticalCenter
      focusable: true
      minimum: root.minimum
      maximum: root.maximum
      step: root.step
      integer: root.integer && root.displayScale === 1
      value: root.value
      fillColor: PanelStyle.accent
      knobColor: PanelStyle.foreground
      onReleased: function(v) { root.movedValue(v) }
    }

    Text {
      width: root.readoutWidth
      anchors.verticalCenter: parent.verticalCenter
      horizontalAlignment: Text.AlignRight
      textFormat: Text.PlainText
      text: {
        var scaled = slider.liveValue * root.displayScale
        var formatted = root.integer ? String(Math.round(scaled)) : scaled.toFixed(root.decimals)
        return formatted + root.suffix
      }
      color: PanelStyle.mutedText
      font.family: PanelStyle.monoFontFamily
      font.pixelSize: PanelStyle.captionSize
      font.bold: true
    }
  }
}

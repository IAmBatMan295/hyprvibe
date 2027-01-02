import QtQuick
import qs.Backend.Config
import qs.Frontend.Styles

// Indeterminate progress/scan sweep bar shared by Network, Bluetooth, and Polkit.
Rectangle {
  id: root

  property bool running: false
  property color trackColor: PanelStyle.dividerColor
  property color barColor: PanelStyle.accent
  property real barHeight: 2
  property int durationMs: 850
  property real segmentFraction: 0.35

  width: parent ? parent.width : 0
  height: barHeight
  color: trackColor
  clip: true
  antialiasing: false

  Rectangle {
    visible: root.running
    width: parent.width * root.segmentFraction
    height: parent.height
    color: root.barColor
    antialiasing: false

    SequentialAnimation on x {
      running: root.running && Style.effects.animations
      loops: Animation.Infinite
      NumberAnimation {
        from: -root.width * root.segmentFraction
        to: root.width
        duration: root.durationMs
        easing.type: Easing.InOutCubic
      }
    }
  }
}

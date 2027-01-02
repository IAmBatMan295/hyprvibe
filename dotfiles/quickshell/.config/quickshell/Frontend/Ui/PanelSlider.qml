import QtQuick
import qs.Backend.Config

Item {
  id: root

  property QtObject bar: null
  property real value: 0
  property real minimum: 0
  property real maximum: 1
  property real step: 0.05
  property bool integer: false
  property color trackColor: bar ? Style.selectedFillFor(bar.foreground, ThemeStore.accent) : Util.alpha(ThemeStore.foreground, 0.2)
  property color fillColor: bar ? bar.foreground : ThemeStore.foreground
  property color knobColor: bar ? bar.foreground : ThemeStore.foreground
  property bool dragging: false
  property real trackHeight: Math.max(4, Math.round(Style.spacing.controlHeight * 0.11))
  property real knobSize: Math.max(14, Math.round(Style.spacing.controlHeight * 0.38))
  property real liveValue: value
  property bool focusable: false

  // macOS-style notches. When > 1, that many evenly-spaced tick marks are cut
  // into the track (drawn in the panel background color, so only the part
  // crossing the track shows). Purely visual — snapping is the caller's job via
  // `integer`/`step` or an index-based value. Default 0 leaves the track plain.
  property int tickCount: 0
  property color tickColor: bar ? bar.background : ThemeStore.background

  activeFocusOnTab: focusable
  onValueChanged: if (!dragging) liveValue = value

  function stepBy(delta) {
    var stepSize = root.step > 0 ? root.step : (root.integer ? 1 : (root.range / 20))
    var next = mouseArea.snapValue(root.liveValue + delta * stepSize)
    if (Math.abs(next - root.liveValue) <= 1e-6) return
    root.liveValue = next
    root.moved(next)
    root.released(next)
    root.liveValue = root.value
  }

  Keys.onLeftPressed: function(event) { event.accepted = true; root.stepBy(-1) }
  Keys.onRightPressed: function(event) { event.accepted = true; root.stepBy(1) }

  signal moved(real value)
  signal released(real value)

  // Right-click is a secondary action on the whole track — audio uses it to
  // mute the channel the slider belongs to. Dragging stays left-button only.
  signal rightClicked()

  implicitWidth: Style.space(200)
  implicitHeight: Math.max(Style.space(22), knobSize + Style.spacing.md)

  readonly property real range: Math.max(0.0001, maximum - minimum)
  readonly property real progress: Math.max(0, Math.min(1, (liveValue - minimum) / range))
  readonly property bool _hot: mouseArea.containsMouse || root.dragging

  Rectangle {
    id: track
    anchors.verticalCenter: parent.verticalCenter
    anchors.left: parent.left
    anchors.right: parent.right
    height: root.trackHeight
    radius: Style.cornerRadius > 0 ? height / 2 : 0
    color: root.trackColor
  }

  Rectangle {
    id: fill
    anchors.verticalCenter: track.verticalCenter
    anchors.left: track.left
    height: track.height
    radius: track.radius
    color: root.fillColor
    width: track.width * root.progress

    Behavior on width {
      enabled: !root.dragging
      NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
    }
  }

  Repeater {
    model: root.tickCount > 1 ? root.tickCount : 0
    Rectangle {
      required property int index
      width: Math.max(1, Style.space(2))
      height: root.trackHeight + Style.space(4)
      radius: Style.cornerRadius > 0 ? 1 : 0
      color: root.tickColor
      anchors.verticalCenter: track.verticalCenter
      x: Math.max(0, Math.min(track.width - width,
                              track.width * (index / (root.tickCount - 1)) - width / 2))
    }
  }

  Rectangle {
    id: knob
    width: Style.cornerRadius > 0 ? root.knobSize : Math.max(Style.space(8), Math.round(root.knobSize * 0.58))
    height: root.knobSize
    radius: Style.cornerRadius > 0 ? root.knobSize / 2 : 0
    antialiasing: radius > 0
    color: root.knobColor
    border.color: root.bar ? root.bar.background : ThemeStore.background
    border.width: Math.max(1, Style.space(2))
    anchors.verticalCenter: track.verticalCenter
    x: Math.max(0, Math.min(track.width - width, track.width * root.progress - width / 2))
    scale: root._hot ? 1.15 : 1.0

    Behavior on x {
      enabled: !root.dragging
      NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
    }

    Behavior on scale {
      NumberAnimation { duration: 110; easing.type: Easing.OutCubic }
    }
  }

  MouseArea {
    id: mouseArea
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton

    function snapValue(raw) {
      var stepSize = root.step > 0 ? root.step : (root.integer ? 1 : 0)
      var val = stepSize > 0
        ? root.minimum + Math.round((raw - root.minimum) / stepSize) * stepSize
        : raw
      if (root.integer) val = Math.round(val)
      else val = Math.round(val * 10000) / 10000
      return Math.max(root.minimum, Math.min(root.maximum, val))
    }

    function valueFromX(x) {
      if (track.width <= 0) return root.minimum
      var clamped = Math.max(0, Math.min(track.width, x))
      var raw = root.minimum + (clamped / track.width) * root.range
      return snapValue(raw)
    }

    onPressed: function(mouse) {
      if (mouse.button !== Qt.LeftButton) return
      root.dragging = true
      var next = valueFromX(mouse.x)
      root.liveValue = next
      root.moved(next)
    }
    onClicked: function(mouse) {
      if (mouse.button === Qt.RightButton) root.rightClicked()
    }
    onPositionChanged: function(mouse) {
      if (!root.dragging) return
      var next = valueFromX(mouse.x)
      if (Math.abs(next - root.liveValue) <= 1e-6) return
      root.liveValue = next
      root.moved(next)
    }
    onReleased: function(mouse) {
      if (mouse.button !== Qt.LeftButton) return
      root.dragging = false
      root.released(root.liveValue)
      root.liveValue = root.value
    }
    onCanceled: {
      if (!root.dragging) return
      root.dragging = false
      root.liveValue = root.value
    }
  }
}

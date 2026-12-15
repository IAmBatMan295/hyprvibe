import QtQuick
import Quickshell
import Quickshell.Wayland

// Full-screen pixel-art OLED screensaver layer-shell surface instantiated only while active.
PanelWindow {
  id: winRoot

  property var targetScreen: null
  property var grid: null
  property var frameState: null
  property int frameRevision: 0
  property int maxSegments: 20
  property bool isPrimaryScreen: true

  signal tickRequested(real frameTimeSec, real dpr)
  signal closeRequested()

  screen: winRoot.targetScreen
  visible: true
  color: "#000000"
  surfaceFormat.opaque: true
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.namespace: "hyprvibe-screensaver"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: winRoot.isPrimaryScreen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }

  readonly property int fillPoolSize: Math.max(32, winRoot.maxSegments + 4)
  readonly property int borderPoolSize: Math.max(128, (winRoot.maxSegments + 4) * 5)
  readonly property int foodPoolSize: 48

  property bool _armed: false
  property string _lastFoodSig: ""

  function syncPools() {
    var fs = winRoot.frameState
    if (!fs) return

    var i = 0
    var item = null
    var r = null

    var fills = fs.fills || []
    var fLen = Math.min(fills.length, fillRep.count)
    for (i = 0; i < fLen; i++) {
      item = fillRep.itemAt(i)
      r = fills[i]
      if (!item || !r) continue
      item.x = r.x
      item.y = r.y
      item.width = r.w
      item.height = r.h
      item.color = fs.fillColor
      item.visible = true
    }
    for (i = fLen; i < fillRep.count; i++) {
      item = fillRep.itemAt(i)
      if (item && item.visible) item.visible = false
    }

    var borders = fs.borders || []
    var bLen = Math.min(borders.length, borderRep.count)
    for (i = 0; i < bLen; i++) {
      item = borderRep.itemAt(i)
      r = borders[i]
      if (!item || !r) continue
      item.x = r.x
      item.y = r.y
      item.width = r.w
      item.height = r.h
      item.color = fs.strokeColor
      item.visible = true
    }
    for (i = bLen; i < borderRep.count; i++) {
      item = borderRep.itemAt(i)
      if (item && item.visible) item.visible = false
    }

    var eyes = fs.eyes || []
    var eLen = Math.min(eyes.length, eyeRep.count)
    for (i = 0; i < eLen; i++) {
      item = eyeRep.itemAt(i)
      r = eyes[i]
      if (!item || !r) continue
      item.x = r.x
      item.y = r.y
      item.width = r.w
      item.height = r.h
      item.color = r.color
      item.visible = true
    }
    for (i = eLen; i < eyeRep.count; i++) {
      item = eyeRep.itemAt(i)
      if (item && item.visible) item.visible = false
    }

    var food = fs.foodSpans || []
    var fdSig = food.length > 0 ? (food[0].x + "," + food[0].y + ":" + food.length) : "0"
    if (fdSig !== winRoot._lastFoodSig) {
      winRoot._lastFoodSig = fdSig
      var fdLen = Math.min(food.length, foodRep.count)
      for (i = 0; i < fdLen; i++) {
        item = foodRep.itemAt(i)
        r = food[i]
        if (!item || !r) continue
        item.x = r.x
        item.y = r.y
        item.width = r.w
        item.height = r.h
        item.color = r.color
        item.visible = true
      }
      for (i = fdLen; i < foodRep.count; i++) {
        item = foodRep.itemAt(i)
        if (item && item.visible) item.visible = false
      }
    }
  }

  onFrameRevisionChanged: syncPools()

  Timer {
    interval: 220
    repeat: false
    running: true
    onTriggered: winRoot._armed = true
  }

  Rectangle {
    id: oledCanvas
    anchors.fill: parent
    color: "#000000"
    focus: true

    Keys.onPressed: function(event) {
      event.accepted = true
      if (winRoot._armed) winRoot.closeRequested()
    }

    // Center shared grid symmetrically on multi-monitor layouts without distortion
    Item {
      id: playfield
      width: winRoot.grid ? winRoot.grid.width : parent.width
      height: winRoot.grid ? winRoot.grid.height : parent.height
      x: Math.round((parent.width - width) / 2)
      y: Math.round((parent.height - height) / 2)

      Repeater {
        id: foodRep
        model: winRoot.foodPoolSize
        delegate: Rectangle {
          visible: false
          antialiasing: false
        }
      }

      Repeater {
        id: fillRep
        model: winRoot.fillPoolSize
        delegate: Rectangle {
          visible: false
          antialiasing: false
        }
      }

      Repeater {
        id: borderRep
        model: winRoot.borderPoolSize
        delegate: Rectangle {
          visible: false
          antialiasing: false
        }
      }

      Repeater {
        id: eyeRep
        model: 4
        delegate: Rectangle {
          visible: false
          antialiasing: false
        }
      }

      Component.onCompleted: winRoot.syncPools()
    }

    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.BlankCursor
      acceptedButtons: Qt.AllButtons

      // Close strictly on explicit button press or keyboard interrupt; ignore pointer/trackpad movement and scroll
      onPressed: function(mouse) {
        mouse.accepted = true
        if (winRoot._armed) winRoot.closeRequested()
      }

      onWheel: function(wheel) {
        wheel.accepted = true
      }
    }

    // Window-bound compositor vsync clock: ticks strictly on wl_surface frame callbacks at display max Hz
    FrameAnimation {
      id: nativeVsyncTick
      running: winRoot.visible && winRoot.isPrimaryScreen
      onTriggered: {
        var dpr = (winRoot.screen && winRoot.screen.devicePixelRatio > 0) ? winRoot.screen.devicePixelRatio : 1.0
        winRoot.tickRequested(frameTime, dpr)
      }
    }
  }
}

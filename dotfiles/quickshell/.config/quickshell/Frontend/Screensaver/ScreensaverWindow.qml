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
  property string _lastFillColor: ""
  property string _lastStrokeColor: ""
  property int _activeFills: 0
  property int _activeBorders: 0
  property int _activeEyes: 0
  property var _fillItems: []
  property var _borderItems: []
  property var _eyeItems: []
  property var _foodItems: []

  function _cachePools() {
    var i = 0
    var arr = []
    for (i = 0; i < fillRep.count; i++) arr.push(fillRep.itemAt(i))
    _fillItems = arr
    arr = []
    for (i = 0; i < borderRep.count; i++) arr.push(borderRep.itemAt(i))
    _borderItems = arr
    arr = []
    for (i = 0; i < eyeRep.count; i++) arr.push(eyeRep.itemAt(i))
    _eyeItems = arr
    arr = []
    for (i = 0; i < foodRep.count; i++) arr.push(foodRep.itemAt(i))
    _foodItems = arr
  }

  function syncPools() {
    var fs = winRoot.frameState
    if (!fs) return
    if (_fillItems.length === 0 && fillRep.count > 0) _cachePools()

    var i = 0
    var item = null
    var r = null

    var fillCol = fs.fillColor
    var fillColChanged = (fillCol !== _lastFillColor)
    if (fillColChanged) _lastFillColor = fillCol

    var fills = fs.fills || []
    var fLen = Math.min(fills.length, _fillItems.length)
    for (i = 0; i < fLen; i++) {
      item = _fillItems[i]
      r = fills[i]
      if (!item || !r) continue
      if (item.x !== r.x) item.x = r.x
      if (item.y !== r.y) item.y = r.y
      if (item.width !== r.w) item.width = r.w
      if (item.height !== r.h) item.height = r.h
      if (fillColChanged || !item.visible) item.color = fillCol
      if (!item.visible) item.visible = true
    }
    for (i = fLen; i < _activeFills; i++) {
      item = _fillItems[i]
      if (item && item.visible) item.visible = false
    }
    _activeFills = fLen

    var strokeCol = fs.strokeColor
    var strokeColChanged = (strokeCol !== _lastStrokeColor)
    if (strokeColChanged) _lastStrokeColor = strokeCol

    var borders = fs.borders || []
    var bLen = Math.min(borders.length, _borderItems.length)
    for (i = 0; i < bLen; i++) {
      item = _borderItems[i]
      r = borders[i]
      if (!item || !r) continue
      if (item.x !== r.x) item.x = r.x
      if (item.y !== r.y) item.y = r.y
      if (item.width !== r.w) item.width = r.w
      if (item.height !== r.h) item.height = r.h
      if (strokeColChanged || !item.visible) item.color = strokeCol
      if (!item.visible) item.visible = true
    }
    for (i = bLen; i < _activeBorders; i++) {
      item = _borderItems[i]
      if (item && item.visible) item.visible = false
    }
    _activeBorders = bLen

    var eyes = fs.eyes || []
    var eLen = Math.min(eyes.length, _eyeItems.length)
    for (i = 0; i < eLen; i++) {
      item = _eyeItems[i]
      r = eyes[i]
      if (!item || !r) continue
      if (item.x !== r.x) item.x = r.x
      if (item.y !== r.y) item.y = r.y
      if (item.width !== r.w) item.width = r.w
      if (item.height !== r.h) item.height = r.h
      if (!item.visible || String(item.color) !== r.color) item.color = r.color
      if (!item.visible) item.visible = true
    }
    for (i = eLen; i < _activeEyes; i++) {
      item = _eyeItems[i]
      if (item && item.visible) item.visible = false
    }
    _activeEyes = eLen

    var food = fs.foodSpans || []
    var fdSig = food.length > 0 ? (food[0].x + "," + food[0].y + ":" + food.length) : "0"
    if (fdSig !== winRoot._lastFoodSig) {
      winRoot._lastFoodSig = fdSig
      var fdLen = Math.min(food.length, _foodItems.length)
      for (i = 0; i < fdLen; i++) {
        item = _foodItems[i]
        r = food[i]
        if (!item || !r) continue
        item.x = r.x
        item.y = r.y
        item.width = r.w
        item.height = r.h
        item.color = r.color
        item.visible = true
      }
      for (i = fdLen; i < _foodItems.length; i++) {
        item = _foodItems[i]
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
        model: 6
        delegate: Rectangle {
          visible: false
          antialiasing: false
        }
      }

      Component.onCompleted: {
        winRoot._cachePools()
        winRoot.syncPools()
      }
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

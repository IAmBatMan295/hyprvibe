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

  function _syncRectPool(items, rects, prevCount, uniformColor, colorChanged) {
    var list = rects || []
    var len = Math.min(list.length, items.length)
    var i = 0
    var item = null
    var r = null
    for (i = 0; i < len; i++) {
      item = items[i]
      r = list[i]
      if (!item || !r) continue
      if (item.x !== r.x) item.x = r.x
      if (item.y !== r.y) item.y = r.y
      if (item.width !== r.w) item.width = r.w
      if (item.height !== r.h) item.height = r.h
      if (uniformColor !== null) {
        if (colorChanged || !item.visible) item.color = uniformColor
      } else if (!item.visible || !Qt.colorEqual(item.color, r.color)) {
        item.color = r.color
      }
      if (!item.visible) item.visible = true
    }
    for (i = len; i < prevCount; i++) {
      item = items[i]
      if (item && item.visible) item.visible = false
    }
    return len
  }

  function syncPools() {
    var fs = winRoot.frameState
    if (!fs) return
    if (_fillItems.length === 0 && fillRep.count > 0) _cachePools()

    var fillCol = fs.fillColor
    var fillColChanged = (fillCol !== _lastFillColor)
    if (fillColChanged) _lastFillColor = fillCol
    _activeFills = _syncRectPool(_fillItems, fs.fills, _activeFills, fillCol, fillColChanged)

    var strokeCol = fs.strokeColor
    var strokeColChanged = (strokeCol !== _lastStrokeColor)
    if (strokeColChanged) _lastStrokeColor = strokeCol
    _activeBorders = _syncRectPool(_borderItems, fs.borders, _activeBorders, strokeCol, strokeColChanged)

    _activeEyes = _syncRectPool(_eyeItems, fs.eyes, _activeEyes, null, false)

    var food = fs.foodSpans || []
    var fdSig = food.length > 0 ? (food[0].x + "," + food[0].y + ":" + food.length) : "0"
    if (fdSig !== winRoot._lastFoodSig) {
      winRoot._lastFoodSig = fdSig
      _syncRectPool(_foodItems, food, _foodItems.length, null, false)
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

import QtQuick

// Smooth trackpad + mouse-wheel scroll controller for Flickable / ListView / ScrollView.
// Wayland touchpad pixelDelta events track 1:1 with zero lag; discrete mouse-wheel
// notches animate on Qt's native scenegraph animation driver (zero JS per-frame cost).
Item {
  id: root

  property Item target: null
  property var scrollBar: null
  property real wheelStepPx: 54
  property real wheelMultiplier: 1.0
  property int wheelDurationMs: 110
  property real customMaxScrollY: -1
  property bool enabled: true

  property real targetY: 0
  readonly property bool animating: wheelAnim.running

  signal scrolled()

  readonly property real maxScrollY: {
    if (!root.target) return 0
    if (root.customMaxScrollY >= 0) return Math.max(0, root.customMaxScrollY)
    return Math.max(0, Number(root.target.contentHeight || 0) - root.target.height)
  }

  anchors.fill: parent

  function sync(): void {
    wheelAnim.stop()
    if (root.target) {
      root.targetY = Math.max(0, Math.min(root.maxScrollY, Number(root.target.contentY || 0)))
    }
  }

  function handleWheelDelta(pxX, pxY, angX, angY, hasPhase): bool {
    if (!root.enabled || !root.target || root.maxScrollY <= 0) return false
    const hasPx = Math.abs(pxY) > 0 || Math.abs(pxX) > 0
    // On Hyprland + Qt 6 Wayland, physical mouse wheels can be mislabeled as
    // PointerDevice.TouchPad while emitting phase=NoScrollPhase, px=±15, ang=±120.
    // Reserve 1:1 pixelDelta tracking for phased touchpad streams (or events with
    // no angleDelta) so mouse wheels always use wheelStepPx * wheelMultiplier + wheelAnim.
    const usePixelTrack = hasPx && (hasPhase === true || Math.abs(angY) === 0)
    if (usePixelTrack) {
      if (Math.abs(pxX) > Math.abs(pxY)) return false
      if (Math.abs(pxY) <= 0) return false
      wheelAnim.stop()
      const nextY = Math.max(0, Math.min(root.maxScrollY, Number(root.target.contentY || 0) - pxY))
      root.target.contentY = nextY
      root.targetY = nextY
      root.scrolled()
      return true
    }
    if (Math.abs(angX) > Math.abs(angY)) return false
    if (angY === 0) return false
    const curY = Number(root.target.contentY || 0)
    const delta = -(angY / 120.0) * root.wheelStepPx * root.wheelMultiplier
    const sameDir = wheelAnim.running && ((root.targetY - curY) * delta >= 0)
    const base = sameDir ? root.targetY : curY
    const nextTarget = Math.max(0, Math.min(root.maxScrollY, base + delta))
    root.targetY = nextTarget
    if (Math.abs(nextTarget - curY) < 0.5) {
      wheelAnim.stop()
      root.target.contentY = nextTarget
    } else {
      wheelAnim.stop()
      wheelAnim.from = curY
      wheelAnim.to = nextTarget
      wheelAnim.start()
    }
    root.scrolled()
    return true
  }

  Connections {
    target: root.target
    ignoreUnknownSignals: true
    function onDraggingChanged(): void {
      if (root.target && root.target.dragging) root.sync()
    }
    function onContentHeightChanged(): void {
      if (!root.target) return
      const mx = root.maxScrollY
      if (Number(root.target.contentY || 0) > mx) root.target.contentY = mx
      if (root.targetY > mx) root.targetY = mx
    }
  }

  Connections {
    target: root.scrollBar
    ignoreUnknownSignals: true
    function onPressedChanged(): void {
      if (root.scrollBar && root.scrollBar.pressed) root.sync()
    }
  }

  WheelHandler {
    id: wheel
    enabled: root.enabled && root.target !== null && root.maxScrollY > 0
    blocking: enabled
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    target: null

    onWheel: event => {
      if (root.maxScrollY <= 0) {
        event.accepted = false
        return
      }
      if (event.pixelDelta.y === 0 && event.angleDelta.y === 0) {
        event.accepted = (event.pixelDelta.x === 0 && event.angleDelta.x === 0)
        return
      }
      const hasPhase = event.phase !== undefined && event.phase !== Qt.NoScrollPhase
      event.accepted = root.handleWheelDelta(
        event.pixelDelta.x, event.pixelDelta.y,
        event.angleDelta.x, event.angleDelta.y,
        hasPhase
      )
    }
  }

  NumberAnimation {
    id: wheelAnim
    target: root.target
    property: "contentY"
    duration: root.wheelDurationMs
    easing.type: Easing.OutQuad
  }
}

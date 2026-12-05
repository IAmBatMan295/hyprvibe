import QtQuick

// Smooth trackpad + mouse-wheel scroll controller for Flickable / ListView / ScrollView.
// Wayland touchpad pixelDelta events track 1:1 with zero lag or overshoot; discrete mouse
// wheel angleDelta notches animate smoothly via an on-demand FrameAnimation (0% idle CPU).
Item {
  id: root

  property Item target: null
  property var scrollBar: null
  property real wheelStepPx: 54
  property real followSpeed: 24.0
  property real customMaxScrollY: -1
  property bool enabled: true

  property real targetY: 0
  property bool animating: false

  signal scrolled()

  readonly property real maxScrollY: {
    if (!root.target) return 0
    if (root.customMaxScrollY >= 0) return Math.max(0, root.customMaxScrollY)
    return Math.max(0, Number(root.target.contentHeight || 0) - root.target.height)
  }

  anchors.fill: parent

  function sync(): void {
    root.animating = false
    if (root.target) {
      root.targetY = Math.max(0, Math.min(root.maxScrollY, Number(root.target.contentY || 0)))
    }
  }

  function handleWheelDelta(pxX, pxY, angX, angY): bool {
    if (!root.enabled || !root.target || root.maxScrollY <= 0) return false
    const hasPx = Math.abs(pxY) > 0 || Math.abs(pxX) > 0
    if (hasPx) {
      if (Math.abs(pxX) > Math.abs(pxY)) return false
      if (Math.abs(pxY) <= 0) return false
      root.animating = false
      if (typeof root.target.cancelFlick === "function") root.target.cancelFlick()
      const nextY = Math.max(0, Math.min(root.maxScrollY, Number(root.target.contentY || 0) - pxY))
      root.target.contentY = nextY
      root.targetY = nextY
      root.scrolled()
      return true
    }
    if (Math.abs(angX) > Math.abs(angY)) return false
    if (angY === 0) return false
    if (typeof root.target.cancelFlick === "function") root.target.cancelFlick()
    const base = root.animating ? root.targetY : Number(root.target.contentY || 0)
    root.targetY = Math.max(0, Math.min(root.maxScrollY, base - (angY / 120.0) * root.wheelStepPx))
    root.animating = true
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
      event.accepted = root.handleWheelDelta(
        event.pixelDelta.x, event.pixelDelta.y,
        event.angleDelta.x, event.angleDelta.y
      )
    }
  }

  FrameAnimation {
    running: root.animating && root.target !== null && root.target.visible && !(root.scrollBar && root.scrollBar.pressed)
    onTriggered: {
      const dt = Math.min(0.05, Math.max(0.001, frameTime))
      const maxY = root.maxScrollY
      const clampedTarget = Math.max(0, Math.min(maxY, root.targetY))
      const curY = Number(root.target.contentY || 0)
      const diff = clampedTarget - curY
      if (Math.abs(diff) <= 0.35) {
        root.target.contentY = clampedTarget
        root.targetY = clampedTarget
        root.animating = false
      } else {
        const k = 1.0 - Math.exp(-root.followSpeed * dt)
        root.target.contentY = curY + diff * k
      }
    }
  }
}

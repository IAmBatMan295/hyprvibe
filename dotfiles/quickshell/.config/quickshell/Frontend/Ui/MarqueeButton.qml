import QtQuick
import qs.Backend.Config

// Fixed-width bar button with Waybar-style wrapping marquee text and optional
// single-click vs left/right-half double-click zone disambiguation.
WidgetButton {
  id: root

  fixedWidth: 180
  horizontalMargin: 8
  verticalPadding: 2
  labelVisible: false
  hasVisualContent: text !== ""
  contentVisualWidth: viewportWidth

  property real marqueeGap: 36
  property real marqueeSpeed: 42
  property bool alwaysScroll: false
  property bool pauseOnHover: false
  property bool suspended: false
  readonly property bool _marqueeAnimRunning: marqueeAnim.running
  property bool splitDoubleClick: false
  property int doubleClickWindowMs: 240

  property real _pendingClickX: 0

  signal singleClicked()
  signal doubleClickedLeft()
  signal doubleClickedRight()

  function triggerPress(button) {
    triggerPressAt(button, root.width / 2, root.height / 2)
  }

  function triggerPressAt(button, localX, localY) {
    if (!root.visible || !root.interactive || !root.pressable) return
    if (root.bar) root.bar.hideTooltip(root)
    root.pressed(button)
    if (!root.splitDoubleClick || button !== Qt.LeftButton) return

    var clickX = (localX !== undefined && localX !== null) ? localX : (root.width / 2)
    if (clickTimer.running) {
      clickTimer.stop()
      if (clickX < root.width / 2) {
        root.doubleClickedLeft()
      } else {
        root.doubleClickedRight()
      }
    } else {
      root._pendingClickX = clickX
      clickTimer.restart()
    }
  }

  function resetMarquee() {
    marqueeAnim.stop()
    marqueeTrack.x = 0
    if (root.shouldScroll) marqueeAnim.restart()
  }

  onVisibleChanged: {
    if (!visible) clickTimer.stop()
    resetMarquee()
  }
  onInteractiveChanged: if (!interactive) clickTimer.stop()
  onPressableChanged: if (!pressable) clickTimer.stop()
  onTextChanged: resetMarquee()
  onNeedsScrollChanged: resetMarquee()
  onAlwaysScrollChanged: resetMarquee()
  onViewportWidthChanged: if (root.shouldScroll) resetMarquee()

  readonly property real scaledMarqueeGap: Style.spaceReal(marqueeGap)
  readonly property real scaledFixedWidth: fixedWidth > 0 ? Style.spaceReal(fixedWidth) : -1
  readonly property color resolvedColor: root.effectiveColor
  readonly property real viewportWidth: Math.max(0, width - scaledHorizontalMargin * 2)
  readonly property real textWidth: Math.ceil(Math.max(metrics.advanceWidth, metrics.boundingRect.width))
  readonly property string displayText: (root.bar && root.bar.dataEffect && root.bar.dataEffect.active && !root.needsScroll)
    ? root.bar.dataEffect.scrambleText(root.text)
    : root.text
  readonly property bool needsScroll: text !== "" && viewportWidth > 0 && (root.alwaysScroll || textWidth > viewportWidth)
  readonly property bool shouldScroll: root.visible && root.needsScroll && !root.suspended
  readonly property real wrapSpan: Math.max(1, Math.max(root.textWidth, root.viewportWidth) + root.scaledMarqueeGap)

  visible: hasVisualContent
  implicitWidth: scaledFixedWidth > 0 ? scaledFixedWidth : Math.max(12, textWidth + scaledHorizontalMargin * 2)
  implicitHeight: fixedHeight > 0 ? fixedHeight : barSize

  TextMetrics {
    id: metrics
    font.family: root.fontFamily
    font.pixelSize: root.fontSize
    font.bold: root.fontBold
    text: root.text
  }

  Timer {
    id: clickTimer
    interval: root.doubleClickWindowMs
    repeat: false
    onTriggered: if (root.visible && root.interactive && root.pressable) root.singleClicked()
  }

  Item {
    id: viewport
    anchors.fill: parent
    anchors.leftMargin: root.scaledHorizontalMargin
    anchors.rightMargin: root.scaledHorizontalMargin
    clip: true

    Text {
      id: staticLabel
      visible: !root.needsScroll
      anchors.centerIn: parent
      text: root.displayText
      textFormat: Text.PlainText
      color: root.resolvedColor
      font.family: root.fontFamily
      font.pixelSize: root.fontSize
      font.bold: root.fontBold
      renderType: Text.NativeRendering
      horizontalAlignment: Text.AlignHCenter
      verticalAlignment: Text.AlignVCenter
    }

    component MarqueeText: Text {
      height: marqueeTrack.height
      text: root.text
      textFormat: Text.PlainText
      color: root.resolvedColor
      font.family: root.fontFamily
      font.pixelSize: root.fontSize
      font.bold: root.fontBold
      renderType: Text.QtRendering
      verticalAlignment: Text.AlignVCenter
    }

    Item {
      id: marqueeTrack
      visible: root.needsScroll
      x: 0
      y: 0
      height: viewport.height
      width: root.wrapSpan + root.textWidth
      // Bake static text copies into a single GPU texture while scrolling:
      // silky 120 FPS VSync translation with zero per-frame glyph re-batching.
      layer.enabled: root.shouldScroll
      layer.smooth: true

      MarqueeText {
        id: copyA
        x: 0
      }

      MarqueeText {
        id: copyB
        x: root.wrapSpan
      }
    }

    // Native VSync-locked GPU translation (zero JS per-frame cost, butter-smooth at 120Hz)
    NumberAnimation {
      id: marqueeAnim
      target: marqueeTrack
      property: "x"
      from: 0
      to: -root.wrapSpan
      duration: Math.max(500, Math.round(root.wrapSpan / Math.max(10, root.marqueeSpeed) * 1000))
      loops: Animation.Infinite
      easing.type: Easing.Linear
      running: root.shouldScroll
      paused: root.pauseOnHover && root.hovered
      onRunningChanged: if (!running) marqueeTrack.x = 0
    }
  }
}

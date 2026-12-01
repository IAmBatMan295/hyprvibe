import QtQuick
import qs.Backend.Config

// Fixed-width bar button with Waybar-style wrapping marquee text and optional
// single-click vs left/right-half double-click zone disambiguation.
Item {
  id: root

  property var bar: null
  property string text: ""
  property string fontFamily: bar ? bar.fontFamily : Style.font.family
  property real fontSize: Style.font.body
  property bool fontBold: false
  property color foreground: bar ? bar.barForeground : ThemeStore.foreground
  property color activeColor: bar ? bar.urgent : ThemeStore.urgent
  property color hoverColor: ThemeStore.accent
  property bool highlightOnHover: true
  property bool active: false
  property bool useActiveColor: true
  property real fixedWidth: 180
  property real fixedHeight: -1
  property real horizontalMargin: 8
  property real verticalPadding: 2
  property real marqueeGap: 36
  property real marqueeSpeed: 42
  property bool pauseOnHover: false
  property bool suspended: false
  readonly property bool _marqueeAnimRunning: marqueeAnim.running
  property bool dimmed: false
  property bool concealed: false
  property bool interactive: true
  property bool pressable: true
  property bool splitDoubleClick: false
  property int doubleClickWindowMs: 240
  property bool hasVisualContent: text !== ""
  property string tooltipText: ""
  property var registeredBar: null

  property real _pendingClickX: 0
  property real _scrollOffset: 0

  signal pressed(int button)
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

  function hideOwnTooltip() {
    if (root.bar) root.bar.hideTooltip(root)
  }

  function syncClickRegistration() {
    if (registeredBar && registeredBar.unregisterClickTarget) registeredBar.unregisterClickTarget(root)
    registeredBar = root.bar
    if (registeredBar && registeredBar.registerClickTarget) registeredBar.registerClickTarget(root)
  }

  function resetMarquee() {
    root._scrollOffset = 0
    marqueeTrack.x = 0
  }

  onBarChanged: syncClickRegistration()
  onVisibleChanged: {
    if (!visible) {
      hideOwnTooltip()
      clickTimer.stop()
    }
    resetMarquee()
  }
  onInteractiveChanged: {
    if (!interactive) {
      hideOwnTooltip()
      clickTimer.stop()
    }
  }
  onPressableChanged: if (!pressable) clickTimer.stop()
  onConcealedChanged: if (concealed) hideOwnTooltip()
  onTextChanged: resetMarquee()
  onNeedsScrollChanged: resetMarquee()
  onTooltipTextChanged: {
    if (mouseArea.containsMouse && root.bar) {
      root.bar.showTooltip(root, root.tooltipText)
    }
  }
  Component.onCompleted: syncClickRegistration()
  Component.onDestruction: if (registeredBar && registeredBar.unregisterClickTarget) registeredBar.unregisterClickTarget(root)

  readonly property bool vertical: bar ? bar.vertical : false
  readonly property int barSize: bar ? bar.barSize : Style.bar.sizeHorizontal
  readonly property real scaledHorizontalMargin: Style.spaceReal(horizontalMargin)
  readonly property real scaledMarqueeGap: Style.spaceReal(marqueeGap)
  readonly property real scaledFixedWidth: fixedWidth > 0 ? Style.spaceReal(fixedWidth) : -1
  readonly property bool tooltipHovered: visible && interactive && !concealed && mouseArea.containsMouse
  readonly property bool hovered: visible && interactive && !concealed && mouseArea.containsMouse
  readonly property color resolvedColor: {
    if (root.active && root.useActiveColor) return root.activeColor
    if (root.hovered && root.highlightOnHover) return root.hoverColor
    return root.foreground
  }
  readonly property real viewportWidth: Math.max(0, width - scaledHorizontalMargin * 2)
  readonly property real textWidth: Math.ceil(Math.max(metrics.advanceWidth, metrics.boundingRect.width))
  readonly property string displayText: (root.bar && root.bar.dataEffect && root.bar.dataEffect.active)
    ? root.bar.dataEffect.scrambleText(root.text)
    : root.text
  readonly property bool needsScroll: text !== "" && viewportWidth > 0 && textWidth > viewportWidth
  readonly property bool shouldScroll: root.visible && root.needsScroll && !root.suspended
  readonly property real wrapSpan: Math.max(1, root.textWidth + root.scaledMarqueeGap)
  // Distance from widget outer edge to the clipped marquee wrap viewport;
  // Bar.qml subtracts this from Style.gapsOut to keep widget margins symmetric
  // while aligning the wrap edge to Hyprland's window border.
  readonly property real barEdgeInset: scaledHorizontalMargin

  visible: hasVisualContent
  opacity: !hasVisualContent || concealed ? 0 : (dimmed ? 0.45 : 1)
  implicitWidth: scaledFixedWidth > 0 ? scaledFixedWidth : Math.max(12, textWidth + scaledHorizontalMargin * 2)
  implicitHeight: fixedHeight > 0 ? fixedHeight : barSize

  Behavior on opacity {
    NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
  }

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

      Behavior on color {
        enabled: !root.bar || root.bar.foregroundAnimationEnabled
        ColorAnimation { duration: 160 }
      }
    }

    Item {
      id: marqueeTrack
      visible: root.needsScroll
      y: 0
      height: viewport.height
      width: root.textWidth * 2 + root.scaledMarqueeGap

      Text {
        id: copyA
        x: 0
        height: parent.height
        text: root.displayText
        textFormat: Text.PlainText
        color: root.resolvedColor
        font.family: root.fontFamily
        font.pixelSize: root.fontSize
        font.bold: root.fontBold
        renderType: Text.NativeRendering
        verticalAlignment: Text.AlignVCenter

        Behavior on color {
          enabled: !root.bar || root.bar.foregroundAnimationEnabled
          ColorAnimation { duration: 160 }
        }
      }

      Text {
        id: copyB
        x: root.wrapSpan
        height: parent.height
        text: root.displayText
        textFormat: Text.PlainText
        color: root.resolvedColor
        font.family: root.fontFamily
        font.pixelSize: root.fontSize
        font.bold: root.fontBold
        renderType: Text.NativeRendering
        verticalAlignment: Text.AlignVCenter

        Behavior on color {
          enabled: !root.bar || root.bar.foregroundAnimationEnabled
          ColorAnimation { duration: 160 }
        }
      }
    }

    FrameAnimation {
      id: marqueeAnim
      running: root.shouldScroll
      paused: root.pauseOnHover && root.hovered
      onRunningChanged: if (!running) root.resetMarquee()
      onTriggered: {
        var span = root.wrapSpan
        if (span <= 0) return
        var dt = Math.min(0.1, Math.max(0, frameTime))
        var speed = Math.max(10, root.marqueeSpeed)
        root._scrollOffset = (root._scrollOffset + speed * dt) % span
        marqueeTrack.x = -root._scrollOffset
      }
    }
  }

  MouseArea {
    id: mouseArea
    anchors.fill: parent
    acceptedButtons: Qt.RightButton | Qt.MiddleButton
    enabled: root.interactive
    hoverEnabled: true
    cursorShape: root.pressable ? Qt.PointingHandCursor : Qt.ArrowCursor
    onEntered: {
      if (root.bar) root.bar.showTooltip(root, root.tooltipText)
    }
    onExited: {
      if (root.bar) root.bar.hideTooltip(root)
    }
    onClicked: function(mouse) {
      if (root.pressable) root.triggerPressAt(mouse.button, mouse.x, mouse.y)
    }
  }
}

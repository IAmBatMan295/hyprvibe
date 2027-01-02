import QtQuick
import QtQuick.Controls
import qs.Backend.Config

// Shared scrollable ListView with bleedX, PanelScrollBar, SmoothWheelScroller, and currentIndex containment.
ListView {
  id: root

  property real bleedX: 0
  property real maxViewportHeight: 0
  property real wheelStepPx: Style.space(48)
  property bool containCurrentAsync: false

  readonly property bool scrollBarVisible: vScroll.visible
  readonly property real contentColumnWidth: width - (bleedX * 2) - (vScroll.visible ? vScroll.width + Style.space(6) : 0)

  x: -bleedX
  height: maxViewportHeight > 0 ? Math.min(contentHeight, maxViewportHeight) : contentHeight
  spacing: 0
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  interactive: contentHeight > height

  ScrollBar.vertical: PanelScrollBar {
    id: vScroll
    anchors.rightMargin: Style.space(2)
    policy: root.contentHeight > root.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
  }

  SmoothWheelScroller {
    parent: root
    z: 5
    target: root
    scrollBar: vScroll
    wheelStepPx: root.wheelStepPx
  }

  function keepCurrentVisible() {
    if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
  }

  onCurrentIndexChanged: {
    if (currentIndex < 0) return
    if (containCurrentAsync) Qt.callLater(keepCurrentVisible)
    else keepCurrentVisible()
  }
}

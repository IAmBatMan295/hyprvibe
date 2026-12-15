import QtQuick
import Quickshell

// Multi-screen host instantiated lazily by ScreensaverOverlay only while screensaver is open.
Item {
  id: hostRoot
  visible: false

  property var grid: null
  property var frameState: null
  property int frameRevision: 0
  property int maxSegments: 20

  signal tickRequested(real frameTimeSec, real dpr)
  signal closeRequested()

  Variants {
    model: Quickshell.screens
    delegate: Component {
      ScreensaverWindow {
        required property var modelData
        targetScreen: modelData
        grid: hostRoot.grid
        frameState: hostRoot.frameState
        frameRevision: hostRoot.frameRevision
        maxSegments: hostRoot.maxSegments
        isPrimaryScreen: (Quickshell.screens && Quickshell.screens.length > 0 && Quickshell.screens[0] === modelData)
        onTickRequested: function(dt, dpr) { hostRoot.tickRequested(dt, dpr) }
        onCloseRequested: hostRoot.closeRequested()
      }
    }
  }
}

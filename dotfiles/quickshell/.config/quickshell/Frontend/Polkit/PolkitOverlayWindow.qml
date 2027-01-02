import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Backend.Config

// On-demand Wayland layer-shell overlay window loaded strictly during active Polkit flows.
PanelWindow {
  id: overlayWin

  property var targetScreen: null
  property bool active: false
  property var flow: null
  property bool fingerprintAvailable: false

  signal submitRequested(string response)
  signal cancelRequested()

  screen: overlayWin.targetScreen
  visible: true
  color: "transparent"
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.namespace: "hyprvibe-polkit"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: overlayWin.active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }

  onBackingWindowVisibleChanged: {
    if (backingWindowVisible && overlayWin.active) dialog.focusInput()
  }

  Rectangle {
    anchors.fill: parent
    color: ThemeStore.polkit.scrim

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.AllButtons
      onClicked: dialog.focusInput()
    }
  }

  PolkitDialog {
    id: dialog
    anchors.centerIn: parent
    flow: overlayWin.flow
    fingerprintAvailable: overlayWin.fingerprintAvailable

    MouseArea {
      anchors.fill: parent
      z: -1
      acceptedButtons: Qt.AllButtons
      onClicked: function(mouse) { mouse.accepted = true }
    }

    onSubmitRequested: function(response) {
      overlayWin.submitRequested(response)
    }

    onCancelRequested: {
      overlayWin.cancelRequested()
    }

    Component.onCompleted: Qt.callLater(dialog.focusInput)
  }
}

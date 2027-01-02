import QtQuick
import Quickshell
import Quickshell.Services.Polkit
import HyprVibeLauncher
import qs.Backend.Config
import qs.Frontend.Ui
import "PolkitModel.js" as Model

// Single-process native Polkit authentication agent registered with logind/D-Bus.
// UI window lives in PolkitOverlayWindow.qml loaded strictly on demand so idle RAM is ~0 MB.
Item {
  id: root
  visible: false

  readonly property bool registered: agent.isRegistered
  readonly property bool active: agent.isActive
  readonly property bool dialogLoaded: dialogLoader.active
  property bool fingerprintAvailable: false

  readonly property var activeScreen: ScreenHelper.activeScreen

  function refreshFingerprintCapability() {
    var pamRaw = SystemCore.readFileText("/etc/pam.d/polkit-1")
    if (!Model.fingerprintConfiguredFromPamConfig(pamRaw)) {
      root.fingerprintAvailable = false
      return
    }
    root.fingerprintAvailable = !Util.isLidClosed()
  }

  PolkitAgent {
    id: agent
    path: "/org/hyprvibe/PolkitAgent"

    onIsActiveChanged: {
      if (isActive) root.refreshFingerprintCapability()
      else root.fingerprintAvailable = false
    }

    onAuthenticationRequestStarted: {
      root.refreshFingerprintCapability()
    }
  }

  Loader {
    id: dialogLoader
    active: root.active
    source: "PolkitOverlayWindow.qml"
    onLoaded: {
      if (!item) return
      item.targetScreen = Qt.binding(function() { return root.activeScreen })
      item.active = Qt.binding(function() { return root.active })
      item.flow = Qt.binding(function() { return agent.flow })
      item.fingerprintAvailable = Qt.binding(function() { return root.fingerprintAvailable })
      item.submitRequested.connect(function(response) {
        if (agent.flow && !agent.flow.isCompleted) {
          agent.flow.submit(response)
        }
      })
      item.cancelRequested.connect(function() {
        if (agent.flow && !agent.flow.isCompleted) {
          agent.flow.cancelAuthenticationRequest()
        }
      })
    }
  }
}

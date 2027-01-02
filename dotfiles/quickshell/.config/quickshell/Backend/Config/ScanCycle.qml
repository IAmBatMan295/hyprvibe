import QtQuick

// Deterministic off -> restartInterval -> on scan cycle shared by Bluetooth/Network services.
QtObject {
  id: root

  property int restartInterval: 150
  property int duration: 4000
  property bool active: false

  signal restartRequested()
  signal finished()

  function start(needsRestart) {
    if (active) return false
    active = true
    if (needsRestart) restartTimer.restart()
    durationTimer.restart()
    return true
  }

  function cancel() {
    restartTimer.stop()
    durationTimer.stop()
    active = false
  }

  property Timer restartTimer: Timer {
    interval: root.restartInterval
    repeat: false
    onTriggered: if (root.active) root.restartRequested()
  }

  property Timer durationTimer: Timer {
    interval: root.duration
    repeat: false
    onTriggered: {
      root.active = false
      root.finished()
    }
  }
}

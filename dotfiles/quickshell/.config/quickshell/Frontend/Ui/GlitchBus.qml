pragma Singleton
import QtQuick
import Quickshell.Hyprland
import qs.Backend.Config

// Shared coordinator for synchronized bar glitch bursts (`5000ms` single master clock)
// and generalized Hyprland fullscreen cost-saving.
QtObject {
  id: root

  signal burstTriggered()

  property bool barHidden: false

  readonly property bool barClockEnabled: Style.componentGlitchMode("bar") !== "none"
  readonly property int intervalMs: Style.effects.glitchIntervalMs
  readonly property int burstMs: Style.effects.glitchBurstMs

  // Generalized Hyprland fullscreen detection across active outputs / focused workspace
  readonly property bool hyprFullscreen: {
    if (Hyprland.focusedWorkspace && (Hyprland.focusedWorkspace.hasFullscreen || Hyprland.focusedWorkspace.hasfullscreen)) {
      return true
    }
    var mons = Hyprland.monitors ? Hyprland.monitors.values : []
    for (var i = 0; i < mons.length; i++) {
      var ws = mons[i] ? mons[i].activeWorkspace : null
      if (ws && (ws.hasFullscreen || ws.hasfullscreen)) return true
    }
    return false
  }

  readonly property bool allMonitorsFullscreen: {
    var mons = Hyprland.monitors ? Hyprland.monitors.values : []
    if (!mons || mons.length === 0) return hyprFullscreen
    for (var i = 0; i < mons.length; i++) {
      var ws = mons[i] ? mons[i].activeWorkspace : null
      if (!ws || !(ws.hasFullscreen || ws.hasfullscreen)) return false
    }
    return true
  }

  // Suspend global master clock when effects disabled, all outputs fullscreen, or bar hidden
  readonly property bool suspended: !Style.effects.enabled
    || !Style.effects.animations
    || allMonitorsFullscreen
    || barHidden

  readonly property bool _needsSyncedClock: !suspended && !barHidden && barClockEnabled

  function fireSyncedBurst() {
    if (suspended) return
    root.burstTriggered()
  }

  property Timer _syncedBurstTimer: Timer {
    id: syncedBurstTimer
    interval: Math.max(500, root.intervalMs)
    repeat: true
    running: root._needsSyncedClock
    onTriggered: root.fireSyncedBurst()
  }

  property Timer _hyprRefreshDebounce: Timer {
    interval: 50
    repeat: false
    onTriggered: {
      Hyprland.refreshWorkspaces()
      Hyprland.refreshMonitors()
    }
  }

  property Connections _hyprEvents: Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (!event) return
      // Coalesce bursts and skip v1 duplicates / noisy activewindow focus events
      if (event.name === "fullscreen" || event.name === "fullscreenv2"
          || event.name === "workspacev2" || event.name === "focusedmon"
          || event.name === "movewindowv2" || event.name === "closewindow"
          || event.name === "destroywindow") {
        root._hyprRefreshDebounce.restart()
      }
    }
  }
}

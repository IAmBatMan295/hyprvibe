pragma Singleton
import QtQuick
import Quickshell.Hyprland
import qs.Backend.Config
import qs.Backend.Services

// Shared coordinator for synchronized bar glitch bursts (`5000ms` single master clock)
// and generalized Hyprland fullscreen cost-saving.
QtObject {
  id: root

  signal burstTriggered()

  property bool barHidden: false

  readonly property bool barClockEnabled: Style.componentGlitchMode("bar") !== "none"
  readonly property int intervalMs: Style.effects.glitchIntervalMs
  readonly property int burstMs: Style.effects.glitchBurstMs

  // Single source of truth lives on TelemetryService; keep _hyprEvents refresh triggers below
  readonly property bool hyprFullscreen: TelemetryService.anyMonitorFullscreen
  readonly property bool allMonitorsFullscreen: TelemetryService.allMonitorsFullscreen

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

pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland

// Resolves the currently focused Hyprland monitor's Quickshell screen with safe fallback.
QtObject {
  readonly property var activeScreen: {
    var focused = Hyprland.focusedMonitor
    var list = Quickshell.screens || []
    if (focused && focused.name) {
      for (var i = 0; i < list.length; i++) {
        if (list[i] && list[i].name === focused.name) return list[i]
      }
    }
    return list.length > 0 ? list[0] : null
  }
}

import QtQuick
import Quickshell
import Quickshell.Io
import HyprVibeLauncher

import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Bar
import qs.Frontend.Polkit
import "Frontend/Screensaver"
import "Launcher"

// Thin composition root wiring Backend singletons, Frontend Bar/Widgets/Panels,
// single-process LauncherHost, native PolkitOverlay, and centralized monitor-safe IPC targets.
ShellRoot {
  id: shell

  readonly property alias bar: mainBar
  property bool settingsOpen: false
  property string settingsTab: "global_theme"

  WidgetRegistry {
    id: widgetRegistry
  }

  Bar {
    id: mainBar
    widgetRegistry: widgetRegistry
  }

  LauncherHost {
    id: launcher
  }

  Connections {
    target: SettingsService
    function onFontLauncherRequested(title, currentFamily, callback) {
      launcher.openFontPicker(title, SettingsService.fontFamilies, currentFamily, callback)
    }
    function onIconLauncherRequested(title, currentPack, callback) {
      launcher.openIconPicker(title, SettingsService.iconPacks, currentPack, callback)
    }
    function onCursorLauncherRequested(title, currentCursor, callback) {
      launcher.openCursorPicker(title, SettingsService.cursorThemes, currentCursor, callback)
    }
  }

  PolkitOverlay {
    id: polkitOverlay
  }

  ScreensaverOverlay {
    id: screensaverOverlay
    polkitActive: polkitOverlay.active
    onWillOpen: {
      if (launcher.open) launcher.dismiss()
      if (shell.settingsOpen) shell.settingsOpen = false
      if (mainBar.activePopout) mainBar.requestPopout(null)
    }
  }

  onSettingsOpenChanged: {
    if (settingsOpen) {
      SettingsService.refreshEnvironment()
    } else {
      if (SettingsService.fontPickerOpen || SettingsService.iconPickerOpen || SettingsService.cursorPickerOpen) launcher.closeAndFree()
      SettingsService.releaseTransientMemory()
      Qt.callLater(function() {
        gc()
        SystemCore.trimMemory()
      })
    }
  }

  // One-shot post-boot memory trim once Vulkan RHI & bar initialization settle.
  Timer {
    id: bootMemoryTrimTimer
    interval: 1500
    running: true
    repeat: false
    onTriggered: {
      gc()
      SystemCore.trimMemory()
    }
  }

  Loader {
    id: settingsLoader
    active: shell.settingsOpen
    source: "Frontend/Settings/SettingsWindow.qml"
    onLoaded: {
      if (item) {
        item.open = Qt.binding(function() { return shell.settingsOpen })
        item.selectSection(shell.settingsTab)
        item.closeRequested.connect(function() { shell.settingsOpen = false })
      }
    }
  }

  readonly property var _allowedModuleMethods: ({
    "hyprvibe.clock": ["refresh"]
  })

  function invokeModuleMethod(id, method, arg) {
    var allowed = _allowedModuleMethods[String(id || "")]
    if (!allowed || allowed.indexOf(String(method || "")) === -1) return "denied"
    var list = mainBar.moduleWidgets(id)
    for (var i = 0; i < list.length; i++) {
      var item = list[i]
      if (item && typeof item[method] === "function") {
        var result = arg !== undefined && arg !== "" ? item[method](arg) : item[method]()
        return result !== undefined ? String(result) : "ok"
      }
    }
    return "unknown"
  }

  IpcHandler {
    target: "hyprvibe.bar"

    function syncHidden(): void { ShellConfig.syncBarHidden() }
    function show(): void { mainBar.ipcShow() }
    function hide(): void { mainBar.ipcHide() }
    function toggle(): void { mainBar.ipcToggle() }
    function setTransparency(value: string): string {
      mainBar.setRequestedTransparency(String(value || "").trim().toLowerCase() === "true")
      return mainBar.requestedTransparent ? "true" : "false"
    }
    function toggleTransparency(): string {
      mainBar.toggleTransparency()
      return mainBar.requestedTransparent ? "true" : "false"
    }
  }

  IpcHandler {
    target: "hyprvibe.powerprofile"

    function setProfile(p: string): void { TelemetryService.setPowerProfileName(p) }
    function refresh(): void { TelemetryService.refreshPowerProfile() }
  }

  IpcHandler {
    target: "hyprvibe.audio"

    function open(): void { mainBar.summonBarWidget("hyprvibe.audio") }
    function close(): void { mainBar.hideBarWidget("hyprvibe.audio") }
    function show(): void { mainBar.summonBarWidget("hyprvibe.audio") }
    function hide(): void { mainBar.hideBarWidget("hyprvibe.audio") }
    function toggle(): void { mainBar.toggleBarWidget("hyprvibe.audio") }
    function toggleMute(): void { AudioService.toggleOutputMute() }
    function toggleAllMuted(): void { AudioService.toggleAllMuted() }
  }

  IpcHandler {
    target: "hyprvibe.bluetooth"

    function open(): void { mainBar.summonBarWidget("hyprvibe.bluetooth") }
    function close(): void { mainBar.hideBarWidget("hyprvibe.bluetooth") }
    function show(): void { mainBar.summonBarWidget("hyprvibe.bluetooth") }
    function hide(): void { mainBar.hideBarWidget("hyprvibe.bluetooth") }
    function toggle(): void { mainBar.toggleBarWidget("hyprvibe.bluetooth") }
    function toggleBluetooth(): void { BluetoothService.toggleBluetooth() }
  }

  IpcHandler {
    target: "hyprvibe.network"

    function open(): void { mainBar.summonBarWidget("hyprvibe.network") }
    function close(): void { mainBar.hideBarWidget("hyprvibe.network") }
    function show(): void { mainBar.summonBarWidget("hyprvibe.network") }
    function hide(): void { mainBar.hideBarWidget("hyprvibe.network") }
    function toggle(): void { mainBar.toggleBarWidget("hyprvibe.network") }
    function toggleNetwork(): void { NetworkService.toggleNetwork() }
  }

  IpcHandler {
    target: "hyprvibe.power"

    function open(): void { mainBar.summonBarWidget("hyprvibe.power") }
    function close(): void { mainBar.hideBarWidget("hyprvibe.power") }
    function show(): void { mainBar.summonBarWidget("hyprvibe.power") }
    function hide(): void { mainBar.hideBarWidget("hyprvibe.power") }
    function toggle(): void { mainBar.toggleBarWidget("hyprvibe.power") }
  }

  IpcHandler {
    target: "hyprvibe.clock"

    function refresh(): void { shell.invokeModuleMethod("hyprvibe.clock", "refresh", "") }
  }

  IpcHandler {
    target: "hyprvibe.settings"

    function open(): void { shell.settingsOpen = true }
    function close(): void { shell.settingsOpen = false }
    function show(): void { shell.settingsOpen = true }
    function hide(): void { shell.settingsOpen = false }
    function toggle(): void { shell.settingsOpen = !shell.settingsOpen }
    function openTab(tab: string): void {
      if (tab) shell.settingsTab = tab
      if (settingsLoader.item && tab) settingsLoader.item.selectSection(tab)
      shell.settingsOpen = true
    }
  }

  IpcHandler {
    target: "hyprvibe.polkit"

    function status(): string {
      return JSON.stringify({
        registered: polkitOverlay.registered,
        active: polkitOverlay.active,
        dialogLoaded: polkitOverlay.dialogLoaded
      })
    }
  }

  IpcHandler {
    target: "hyprvibe.screensaver"

    function open(): string { return screensaverOverlay.openScreensaver(false) }
    function openForce(): string { return screensaverOverlay.openScreensaver(true) }
    function close(): string { return screensaverOverlay.closeScreensaver() }
    function toggle(): string { return screensaverOverlay.toggleScreensaver() }
    function status(): string {
      return JSON.stringify({
        open: screensaverOverlay.open,
        loaded: screensaverOverlay.loaded,
        fullscreenBlocked: screensaverOverlay.fullscreenBlocked,
        polkitActive: screensaverOverlay.polkitActive
      })
    }
  }

  IpcHandler {
    target: "shell"

    function ping(): string { return "ok" }

    function applyTheme(colorsB64: string, shellB64: string): string {
      ThemeStore.loadColors(Util.decodeBase64(colorsB64))
      ThemeStore.loadShell(Util.decodeBase64(shellB64))
      Style.scheduleRefresh()
      return "ok"
    }

    function reloadConfig(): string {
      ShellConfig.reloadConfig()
      return "ok"
    }

    function toggleBarTransparency(): string {
      mainBar.toggleTransparency()
      return "ok"
    }

    function listShellConfig(): string {
      return JSON.stringify(ShellConfig.shellConfig || {})
    }

    function debugBarGeometry(): string {
      return JSON.stringify(mainBar.debugBarGeometry())
    }

    function summon(id: string, payloadJson: string): string {
      return mainBar.summonBarWidget(id) ? "ok" : "unknown"
    }

    function hide(id: string): void { mainBar.hideBarWidget(id) }
    function toggle(id: string, payloadJson: string): void { mainBar.toggleBarWidget(id) }

    function togglePanelAt(section: string, index: string): string {
      var id = mainBar.panelWidgetIdAt(section, index)
      if (!id) return "unknown"
      mainBar.toggleBarWidget(id)
      return id
    }

    function call(id: string, method: string, arg: string): string {
      return shell.invokeModuleMethod(id, method, arg)
    }
  }
}

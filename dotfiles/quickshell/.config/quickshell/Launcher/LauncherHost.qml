import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui
import HyprVibeLauncher
import "PickerCatalog.js" as PickerCatalog

// Single-process QML + C++ launcher controller hosted directly inside shell.qml's ShellRoot.
// Shares ThemeColor, Style, DesktopEntries, fonts, animations, and GPU/Wayland context cleanly
// with the bar, panels, and Settings GUI — passing one resolved activeConfig object into LauncherView.
Item {
  id: root
  visible: false

  readonly property string homeDir: Quickshell.env("HOME") || ""
  readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || ""
  readonly property string socketPath: Quickshell.env("HYPRVIBE_LAUNCHER_SOCKET")
                                       || (root.runtimeDir ? (root.runtimeDir + "/hyprvibe-launcher.sock") : "")

  property bool open: false
  property string activePicker: ""
  property string activePreset: "drun"
  property var activeConfig: LauncherStyle.resolve("drun", null)
  property var sessionTabs: []
  property string sessionActiveTabId: ""
  property int sessionInitialRow: 0
  property var _pickCallback: null

  readonly property var overlayWindow: overlayLoader.item
  readonly property var palette: LauncherStyle.palette
  readonly property var activeScreen: ScreenHelper.activeScreen

  // Declarative registry for Settings-backed pickers (fonts, icons, cursors)
  readonly property var pickerDescriptors: ({
    fonts: {
      prompt: "\udb81\uded6 ",
      placeholder: function(opts) { return "Filter fonts for " + String(opts.title || "role") + "..." },
      build: function(opts) {
        var cur = String(opts.current || "").trim()
        var roleKey = String(opts.roleKey || "").trim()
        var src = roleKey || opts.families || SettingsService.fontFamilies
        return PickerCatalog.buildFontPicker(src, cur, SystemCore.listFontPickerItems(cur, roleKey === "apps.terminal"))
      }
    },
    icons: {
      prompt: "\udb80\udc3b ",
      placeholder: function(opts) { return "Filter icon packs (" + String(opts.title || "Icon pack") + ")..." },
      build: function(opts) {
        var defPack = SystemCore.defaultIconPack()
        var cur = String(opts.current || defPack).trim() || defPack
        return PickerCatalog.buildIconPicker(opts.packs || [], cur, defPack, SystemCore.listIconPackPickerItems(cur))
      }
    },
    cursors: {
      prompt: "\uf245 ",
      placeholder: function(opts) { return "Filter cursor themes (" + String(opts.title || "Cursor theme") + ")..." },
      build: function(opts) {
        var cur = String(opts.current || "Simp1e").trim() || "Simp1e"
        return PickerCatalog.buildCursorPicker(opts.cursorThemes || [], cur, SystemCore.listCursorThemePickerItems(cur))
      }
    }
  })

  function applyPreset(name, overrides) {
    var r = LauncherStyle.resolve(name, overrides)
    r.renderItemFontPreview = (r.presetName === "fonts")
    r.renderItemIconPreview = (r.presetName === "icons")
    r.renderItemCursorPreview = (r.presetName === "cursors")
    root.activePreset = r.presetName
    root.activeConfig = r
    root.sessionTabs = []
    root.sessionActiveTabId = ""

    cppModel.matchingMode = r.matchingMode
    cppModel.caseSensitive = r.caseSensitive
    cppModel.sortEnabled = r.sortEnabled
    cppModel.categoryFilter = ""
  }

  function _clearPickerState() {
    if (!root.activePicker && !SettingsService.activePicker) return
    root.activePicker = ""
    SettingsService.activePicker = ""
  }

  function dismiss(): void {
    if (cppModel.hasActiveIpc()) cppModel.replyIpc("CANCEL\n")
    root.closeAndFree()
  }

  function closeAndFree() {
    root.open = false
    if (root.activeConfig && root.activeConfig.benchAutoAck) {
      var nextCfg = Object.assign({}, root.activeConfig, {
        benchAutoAck: false,
        renderItemFontPreview: false,
        renderItemIconPreview: false,
        renderItemCursorPreview: false,
        tabBarPosition: "none"
      })
      root.activeConfig = nextCfg
    }
    root.sessionTabs = []
    root.sessionActiveTabId = ""
    root._pickCallback = null
    root._clearPickerState()
    Qt.callLater(function() {
      if (!root.open && !cppModel.hasActiveIpc()) {
        cppModel.clear()
        gc()
        SystemCore.trimMemory()
      }
    })
  }

  function openPicker(kind, opts, onPicked) {
    var k = String(kind || "").trim()
    var desc = root.pickerDescriptors[k]
    if (!desc) return
    var o = opts || ({})
    if (cppModel.hasActiveIpc()) cppModel.replyIpc("CANCEL\n")

    root.applyPreset(k, {
      prompt: desc.prompt,
      placeholder: desc.placeholder(o)
    })
    root._pickCallback = onPicked || null

    var built = desc.build(o)
    root.sessionTabs = built.tabs || []
    root.sessionActiveTabId = built.defaultTab || ""
    cppModel.query = ""
    cppModel.categoryFilter = built.categoryFilter || ""
    cppModel.loadItems(built.items || [])

    var initialIdx = built.initialRow !== undefined ? built.initialRow : 0
    if (built.current !== undefined) {
      initialIdx = 0
      for (var ri = 0; ri < cppModel.count; ++ri) {
        if (cppModel.actionAt(ri) === built.current) { initialIdx = ri; break }
      }
    }
    root.sessionInitialRow = initialIdx
    root.activePicker = k
    SettingsService.activePicker = k
    var wasOpen = root.open
    root.open = true
    if (wasOpen && overlayLoader.item) overlayLoader.item.prepareOpen()
  }

  function loadDesktopEntries(queryStr) {
    var apps = PickerCatalog.buildDesktopEntries(DesktopEntries.applications.values)
    cppModel.loadItems(apps)
    if (queryStr !== undefined && queryStr !== null && String(queryStr).length > 0) {
      cppModel.query = String(queryStr)
    }
    return apps.length
  }

  function launchDesktopEntry(actionValue) {
    var d = DesktopEntries.byId(actionValue)
    if (!d) return
    if (d.runInTerminal && d.command && d.command.length > 0) {
      var term = Quickshell.env("TERMINAL") || "foot"
      Quickshell.execDetached([term, "-e"].concat(d.command))
    } else {
      d.execute()
    }
  }

  function openPreset(name, allowToggle) {
    var target = name || "drun"
    if (allowToggle && root.open && root.activePreset === target && !cppModel.hasActiveIpc()) {
      root.closeAndFree()
      return
    }
    if (cppModel.hasActiveIpc()) cppModel.replyIpc("CANCEL\n")
    root._pickCallback = null
    root._clearPickerState()
    root.applyPreset(target, null)
    root.sessionInitialRow = 0
    cppModel.query = ""
    if (target === "drun") {
      root.loadDesktopEntries("")
      root.open = true
    }
  }

  LauncherModel {
    id: cppModel
    historyPath: root.homeDir + "/.local/state/hyprvibe/launcher-frecency.tsv"
    highlightColor: String(root.palette.accent)

    onIpcRequestReceived: req => {
      var preset = req.preset || (req.dmenu ? "compact" : "drun")
      if (req.toggle && root.open && root.activePreset === preset && !req.dmenu) {
        cppModel.replyIpc("CANCEL\n")
        root.closeAndFree()
        return
      }
      root._pickCallback = null
      root._clearPickerState()
      root.applyPreset(preset, req)
      if (req.itemCount > 0 || req.dmenu) {
        if (req.selectRow !== undefined && req.selectRow >= 0) {
          root.sessionInitialRow = Math.min(Math.max(0, Number(req.selectRow)), Math.max(0, cppModel.count - 1))
        } else {
          root.sessionInitialRow = Math.max(0, req.activeRow !== undefined ? req.activeRow : 0)
        }
      } else {
        root.loadDesktopEntries(req.query ? String(req.query) : "")
        root.sessionInitialRow = (req.selectRow !== undefined && req.selectRow >= 0)
          ? Math.min(Number(req.selectRow), Math.max(0, cppModel.count - 1))
          : 0
      }
      var wasOpen = root.open
      root.open = true
      if (wasOpen && overlayLoader.item) overlayLoader.item.prepareOpen()
    }

    onIpcClientCancelled: root.closeAndFree()
  }

  function focusOverlay(): void {
    if (!root.open || !overlayLoader.item) return
    overlayLoader.item.focusView()
    Qt.callLater(function() {
      if (root.open && overlayLoader.item) overlayLoader.item.focusView()
    })
  }

  Loader {
    id: overlayLoader
    active: root.open
    onLoaded: if (item && root.open) item.prepareOpen()

    sourceComponent: Component {
      PanelWindow {
        id: overlayWin

        function prepareOpen() {
          const self = overlayWin
          const cfg = root.activeConfig || ({})
          const animKind = Style.effects.animations ? String(cfg.animStyle || "none").toLowerCase() : "none"
          const animate = animKind !== "none" && Number(cfg.animMs || 0) > 0
          const usePop = animKind === "pop"
          backdropScrim.opacity = animate ? 0.0 : 1.0
          launcherView.opacity = animate ? 0.0 : 1.0
          launcherView.scale = (animate && usePop) ? 0.96 : 1.0
          Qt.callLater(function() {
            if (root.open && overlayLoader.item === self) {
              launcherView.prepareOpen()
              if (animate) {
                scaleAnim.from = usePop ? 0.96 : 1.0
                scaleAnim.to = 1.0
                openSequence.restart()
              }
            }
          })
          root.focusOverlay()
        }

        // Honors launcher.animation: "none" (instant), "fade" (opacity only), "pop" (opacity + subtle scale).
        ParallelAnimation {
          id: openSequence
          readonly property int animMs: Number((root.activeConfig && root.activeConfig.animMs) || 110)
          NumberAnimation {
            target: backdropScrim
            property: "opacity"
            from: 0.0
            to: 1.0
            duration: Math.max(40, openSequence.animMs)
            easing.type: Easing.OutQuad
          }
          NumberAnimation {
            target: launcherView
            property: "opacity"
            from: 0.0
            to: 1.0
            duration: Math.max(45, openSequence.animMs)
            easing.type: Easing.OutCubic
          }
          NumberAnimation {
            id: scaleAnim
            target: launcherView
            property: "scale"
            from: 0.96
            to: 1.0
            duration: Math.max(45, openSequence.animMs)
            easing.type: Easing.OutCubic
          }
        }

        function focusView() {
          launcherView.focusDefault()
        }

        readonly property var cfg: root.activeConfig || ({})
        readonly property int cfgMargin: cfg.margin !== undefined ? Number(cfg.margin) : 16
        readonly property int cfgXOff: cfg.xOffset !== undefined ? Number(cfg.xOffset) : 0
        readonly property int cfgYOff: cfg.yOffset !== undefined ? Number(cfg.yOffset) : 0
        readonly property string anc: LauncherStyle.normalizeAnchor(cfg.anchor || "center")
        readonly property bool ancLeft: anc === "left" || anc === "top-left" || anc === "bottom-left"
        readonly property bool ancRight: anc === "right" || anc === "top-right" || anc === "bottom-right"
        readonly property bool ancTop: anc === "top" || anc === "top-left" || anc === "top-right"
        readonly property bool ancBottom: anc === "bottom" || anc === "bottom-left" || anc === "bottom-right"

        screen: root.activeScreen
        visible: root.open
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "hyprvibe-launcher"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        anchors {
          top: true
          bottom: true
          left: true
          right: true
        }

        onBackingWindowVisibleChanged: if (backingWindowVisible && root.open) root.focusOverlay()

        Rectangle {
          id: backdropScrim
          anchors.fill: parent
          opacity: 0.0
          color: Qt.rgba(root.palette.dark_background.r, root.palette.dark_background.g, root.palette.dark_background.b, 0.58)
        }

        MouseArea {
          anchors.fill: parent
          acceptedButtons: Qt.AllButtons
          hoverEnabled: true
          onPressed: {
            if (cppModel.hasActiveIpc()) cppModel.replyIpc("CANCEL\n")
            root.closeAndFree()
          }
        }

        Item {
          id: cardContainer
          width: launcherView.width
          height: launcherView.height
          x: {
            var base = overlayWin.ancLeft
              ? overlayWin.cfgMargin
              : (overlayWin.ancRight
                ? Math.max(0, overlayWin.width - width - overlayWin.cfgMargin)
                : (overlayWin.width - width) / 2)
            return Math.round(Math.max(0, Math.min(Math.max(0, overlayWin.width - width), base + overlayWin.cfgXOff)))
          }
          y: {
            var base = overlayWin.ancTop
              ? overlayWin.cfgMargin
              : (overlayWin.ancBottom
                ? Math.max(0, overlayWin.height - height - overlayWin.cfgMargin)
                : (overlayWin.height - height) / 2)
            return Math.round(Math.max(0, Math.min(Math.max(0, overlayWin.height - height), base + overlayWin.cfgYOff)))
          }

          MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            hoverEnabled: true
            onPressed: function(mouse) {
              mouse.accepted = true
              launcherView.focusDefault()
            }
          }

          LauncherView {
            id: launcherView
            anchors.centerIn: parent
            model: cppModel
            palette: root.palette
            config: root.activeConfig
            tabs: root.sessionTabs
            activeTabId: root.sessionActiveTabId
            initialRow: root.sessionInitialRow
            cardWidth: Math.min(Number(overlayWin.cfg.width || 440), Math.max(Style.uiPx(240), overlayWin.width - overlayWin.cfgMargin * 2))

            onTabSelected: tabId => {
              root.sessionActiveTabId = tabId
              root.sessionInitialRow = 0
              cppModel.categoryFilter = (tabId === "all") ? "" : tabId
            }

            onViewReadyForBench: {
              if (cppModel.hasActiveIpc()) {
                cppModel.replyIpc("OK\tBENCH_ACK\t" + cppModel.count + "\t" + cppModel.lastFilterUs
                                  + "\t" + launcherView.width + "x" + launcherView.height + "\n")
              }
              root.closeAndFree()
            }

            onAccepted: (actionValue, label, rowIndex) => {
              var cfg = root.activeConfig || ({})
              var shouldLaunchApp = (root.activePreset === "drun" && !cfg.printOnly)
              var pickCb = (root.activePicker !== "") ? root._pickCallback : null
              if (cppModel.hasActiveIpc()) {
                cppModel.replyIpc("OK\t" + actionValue + "\n")
              }
              if (typeof pickCb === "function") {
                pickCb(actionValue)
              }
              if (shouldLaunchApp) {
                cppModel.recordLaunch(actionValue)
                root.launchDesktopEntry(actionValue)
              }
              root.closeAndFree()
            }

            onCancelled: {
              if (cppModel.hasActiveIpc()) cppModel.replyIpc("CANCEL\n")
              root.closeAndFree()
            }

            onActionTriggered: (exitCode, actionValue) => {
              if (cppModel.hasActiveIpc()) {
                cppModel.replyIpc("ACTION\t" + exitCode + "\t" + (actionValue || "") + "\n")
              }
              root.closeAndFree()
            }

            onClearRequested: {
              if (root.activePreset !== "clipboard") return
              if (cppModel.hasActiveIpc()) {
                cppModel.replyIpc("CLEAR\n")
                root.closeAndFree()
              } else {
                Quickshell.execDetached(["sh", "-c", "cliphist wipe && wl-copy --clear"])
                root.closeAndFree()
              }
            }
          }
        }
      }
    }
  }

  Variants {
    model: {
      if (!root.open) return []
      var screens = Quickshell.screens || []
      if (screens.length <= 1) return []
      var activeName = root.activeScreen ? root.activeScreen.name : ""
      var others = []
      for (var i = 0; i < screens.length; ++i) {
        var s = screens[i]
        if (s && (!activeName || s.name !== activeName)) others.push(s)
      }
      return others
    }

    delegate: Component {
      PanelWindow {
        required property var modelData
        screen: modelData
        visible: root.open && !!root.overlayWindow && !!root.overlayWindow.screen && modelData.name !== root.overlayWindow.screen.name
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "hyprvibe-launcher-dismiss"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        anchors {
          top: true
          bottom: true
          left: true
          right: true
        }

        MouseArea {
          anchors.fill: parent
          acceptedButtons: Qt.AllButtons
          onPressed: {
            if (cppModel.hasActiveIpc()) cppModel.replyIpc("CANCEL\n")
            root.closeAndFree()
          }
        }
      }
    }
  }

  // Coalesces bursts of DesktopEntries startup/package-install signals into a single refresh
  Timer {
    id: drunRefreshTimer
    interval: 60
    repeat: false
    onTriggered: {
      if (root.open && root.activePreset === "drun") {
        root.loadDesktopEntries(cppModel.query)
      }
    }
  }

  Connections {
    target: DesktopEntries.applications
    function onValuesChanged() {
      if (root.open && root.activePreset === "drun") {
        drunRefreshTimer.restart()
      }
    }
  }

  Connections {
    target: ThemeStore
    function onShellValuesChanged() {
      if (root.open && !cppModel.hasActiveIpc()) {
        root.applyPreset(root.activePreset, null)
      }
    }
  }

  IpcHandler {
    target: "launcher"

    function ping(): string { return "ok" }
    function isOpen(): string { return root.open ? "true" : "false" }
    function drun(): string { root.openPreset("drun", false); return "ok" }
    function open(preset: string): string { root.openPreset(preset || "drun", false); return "ok" }
    function toggle(preset: string): string { root.openPreset(preset || "drun", true); return "ok" }
    function close(): void { root.dismiss() }
  }

  Component.onCompleted: {
    cppModel.startIpcServer(root.socketPath)
  }
}

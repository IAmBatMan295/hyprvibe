import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import HyprVibeLauncher

// Single-process QML + C++ launcher controller hosted directly inside shell.qml's ShellRoot.
// Shares ThemeColor, Style, DesktopEntries, fonts, animations, and GPU/Wayland context cleanly
// with the bar, panels, and future Settings GUI — adding near-zero idle RAM.
Item {
  id: root
  visible: false

  readonly property string homeDir: Quickshell.env("HOME") || ""
  readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || ""
  readonly property string socketPath: Quickshell.env("HYPRVIBE_LAUNCHER_SOCKET")
                                       || (root.runtimeDir ? (root.runtimeDir + "/hyprvibe-launcher.sock") : "")

  property bool open: false
  onOpenChanged: SettingsService.launcherOpen = open
  property string activePreset: "drun"
  property bool viewPrintOnly: false

  property bool viewShowSearch: true
  property bool viewShowNumbers: false
  property bool viewShowIcons: true
  property bool viewShowSubtext: true
  property bool viewShowPrompt: true
  property bool viewShowFooter: true
  property bool viewCenterText: false
  property bool viewAllowCustomInput: false
  property bool viewOnlyMatch: false
  property bool viewDynamicHeight: false
  property string viewResultFormat: "s"
  property string viewKeyBinds: ""
  property string viewFontFamily: Style.font.bodyFamily
  property string viewHeadingFontFamily: Style.font.headingFamily
  property string viewMonoFontFamily: Style.font.monoFamily
  property string viewIconFontFamily: Style.font.iconFamily
  property bool viewRenderItemFontPreview: false
  property bool viewRenderItemIconPreview: false
  property bool viewRenderItemCursorPreview: false
  readonly property var overlayWindow: overlayLoader.item
  property var _pickCallback: null
  property int viewFontSize: Math.max(10, Style.font.subtitle)
  property int viewBorderWidth: Math.max(3, Style.borderSize + 1)
  property int viewBorderRadius: Style.cornerRadius
  property string viewAnimStyle: "none"
  property int viewAnimMs: 110
  property string viewPrompt: " "
  property string viewPlaceholder: "Search applications..."
  property string viewEmptyIcon: "󰍉"
  property string viewEmptyTitle: "No items"
  property string viewEmptySubtitle: ""
  property int viewWidth: 440
  property int viewLines: 7
  property int viewRowHeight: 46
  property int viewInitialRow: 0
  property bool viewBenchAutoAck: false
  property string viewAnchor: "center"
  property int viewXOffset: 0
  property int viewYOffset: 0
  property int viewMargin: 16
  property real viewUiScale: Style.uiScale

  // Resolved via LauncherStyle + Style/ThemeStore singletons so theme switches & shell.toml edits apply live
  readonly property var palette: LauncherStyle.palette

  function applyPreset(name, overrides) {
    var r = LauncherStyle.resolve(name, overrides)
    root.activePreset = r.presetName
    root.viewPrintOnly = r.printOnly
    root.viewUiScale = r.uiScale || Style.uiScale
    root.viewFontFamily = r.fontFamily
    root.viewHeadingFontFamily = r.headingFontFamily || r.fontFamily
    root.viewMonoFontFamily = r.monoFontFamily || r.fontFamily
    root.viewIconFontFamily = r.iconFontFamily || r.fontFamily
    root.viewRenderItemFontPreview = (r.presetName === "fonts")
    root.viewRenderItemIconPreview = (r.presetName === "icons")
    root.viewRenderItemCursorPreview = (r.presetName === "cursors")
    root.viewFontSize = r.fontSize
    root.viewBorderWidth = r.borderWidth
    root.viewBorderRadius = r.borderRadius
    root.viewAnimStyle = r.animStyle
    root.viewAnimMs = r.animMs

    root.viewPrompt = r.prompt
    root.viewPlaceholder = r.placeholder
    root.viewEmptyIcon = r.emptyIcon || "󰍉"
    root.viewEmptyTitle = r.emptyTitle || "No items"
    root.viewEmptySubtitle = r.emptySubtitle || ""
    root.viewWidth = r.width
    root.viewLines = r.lines
    root.viewRowHeight = r.rowHeight

    root.viewShowSearch = r.showSearch
    root.viewShowNumbers = r.showNumbers
    root.viewShowIcons = r.showIcons
    root.viewShowSubtext = r.showSubtext
    root.viewShowPrompt = r.showPrompt
    root.viewShowFooter = r.showFooter
    root.viewDynamicHeight = r.dynamicHeight
    root.viewCenterText = r.centerText

    root.viewAllowCustomInput = r.allowCustomInput
    root.viewOnlyMatch = r.onlyMatch
    root.viewKeyBinds = r.keyBinds || ""
    root.viewResultFormat = r.resultFormat
    root.viewBenchAutoAck = r.benchAutoAck

    root.viewAnchor = r.anchor
    root.viewXOffset = r.xOffset
    root.viewYOffset = r.yOffset
    root.viewMargin = r.margin

    cppModel.matchingMode = r.matchingMode
    cppModel.caseSensitive = r.caseSensitive
    cppModel.sortEnabled = r.sortEnabled
  }

  function dismiss(): void {
    if (cppModel.hasActiveIpc()) cppModel.replyIpc("CANCEL\n")
    root.closeAndFree()
  }

  function closeAndFree() {
    root.open = false
    root.viewBenchAutoAck = false
    root.viewRenderItemFontPreview = false
    root.viewRenderItemIconPreview = false
    root.viewRenderItemCursorPreview = false
    root._pickCallback = null
    if (SettingsService.fontPickerOpen) SettingsService.fontPickerOpen = false
    if (SettingsService.iconPickerOpen) SettingsService.iconPickerOpen = false
    if (SettingsService.cursorPickerOpen) SettingsService.cursorPickerOpen = false
    Qt.callLater(function() {
      if (!root.open && !cppModel.hasActiveIpc()) {
        cppModel.clear()
        gc()
        SystemCore.trimMemory()
      }
    })
  }

  function openFontPicker(title, families, currentFamily, onPicked) {
    if (cppModel.hasActiveIpc()) cppModel.replyIpc("CANCEL\n")
    if (SettingsService.iconPickerOpen) SettingsService.iconPickerOpen = false
    if (SettingsService.cursorPickerOpen) SettingsService.cursorPickerOpen = false
    root.applyPreset("fonts", {
      prompt: "󰛖 ",
      placeholder: "Filter fonts for " + String(title || "role") + "..."
    })
    root._pickCallback = onPicked || null
    var cur = String(currentFamily || "").trim()
    var list = (families && families.length > 0) ? families : ["JetBrainsMono Nerd Font"]
    var items = []
    var initialIdx = 0
    var seenActive = false
    for (var i = 0; i < list.length; ++i) {
      var fam = String(list[i] || "").trim()
      if (!fam) continue
      var active = cur !== "" && fam === cur
      if (active) {
        initialIdx = items.length
        seenActive = true
      }
      items.push({
        label: fam,
        subtext: active ? "Active · AaBb 0123" : "AaBb 0123 Telemetry",
        icon: "",
        actionValue: fam,
        isActive: active,
        keywords: fam
      })
    }
    if (cur !== "" && !seenActive) {
      initialIdx = 0
      items.unshift({
        label: cur,
        subtext: "Active · AaBb 0123",
        icon: "",
        actionValue: cur,
        isActive: true,
        keywords: cur
      })
    }
    cppModel.query = ""
    cppModel.loadItems(items)
    root.viewInitialRow = initialIdx
    SettingsService.fontPickerOpen = true
    var wasOpen = root.open
    root.open = true
    if (wasOpen && overlayLoader.item) overlayLoader.item.prepareOpen()
  }

  function openIconPicker(title, packs, currentPack, onPicked) {
    if (cppModel.hasActiveIpc()) cppModel.replyIpc("CANCEL\n")
    if (SettingsService.fontPickerOpen) SettingsService.fontPickerOpen = false
    if (SettingsService.cursorPickerOpen) SettingsService.cursorPickerOpen = false
    root.applyPreset("icons", {
      prompt: "󰀻 ",
      placeholder: "Filter icon packs (" + String(title || "Icon pack") + ")..."
    })
    root._pickCallback = onPicked || null
    var cur = String(currentPack || "Adwaita").trim() || "Adwaita"
    var items = SystemCore.listIconPackPickerItems(cur)
    if ((!items || items.length === 0) && packs && packs.length > 0) {
      items = []
      for (var i = 0; i < packs.length; ++i) {
        var pk = String(packs[i] || "").trim()
        if (!pk) continue
        items.push({
          label: pk,
          subtext: pk === cur ? "Active · Stock icon theme" : "Stock icon theme",
          icon: "",
          actionValue: pk,
          isActive: pk === cur,
          keywords: pk
        })
      }
    }
    var initialIdx = 0
    for (var j = 0; j < items.length; ++j) {
      if (items[j].isActive) { initialIdx = j; break }
    }
    cppModel.query = ""
    cppModel.loadItems(items)
    root.viewInitialRow = initialIdx
    SettingsService.iconPickerOpen = true
    var wasOpen = root.open
    root.open = true
    if (wasOpen && overlayLoader.item) overlayLoader.item.prepareOpen()
  }

  function openCursorPicker(title, cursorThemes, currentCursor, onPicked) {
    if (cppModel.hasActiveIpc()) cppModel.replyIpc("CANCEL\n")
    if (SettingsService.fontPickerOpen) SettingsService.fontPickerOpen = false
    if (SettingsService.iconPickerOpen) SettingsService.iconPickerOpen = false
    root.applyPreset("cursors", {
      prompt: " ",
      placeholder: "Filter cursor themes (" + String(title || "Cursor theme") + ")..."
    })
    root._pickCallback = onPicked || null
    var cur = String(currentCursor || "Simp1e").trim() || "Simp1e"
    var items = SystemCore.listCursorThemePickerItems(cur)
    if ((!items || items.length === 0) && cursorThemes && cursorThemes.length > 0) {
      items = []
      for (var i = 0; i < cursorThemes.length; ++i) {
        var ct = String(cursorThemes[i] || "").trim()
        if (!ct) continue
        items.push({
          label: ct,
          subtext: ct === cur ? "Active · XCursor theme" : "XCursor theme",
          icon: "",
          actionValue: ct,
          isActive: ct === cur,
          keywords: ct
        })
      }
    }
    var initialIdx = 0
    for (var j = 0; j < items.length; ++j) {
      if (items[j].isActive) { initialIdx = j; break }
    }
    cppModel.query = ""
    cppModel.loadItems(items)
    root.viewInitialRow = initialIdx
    SettingsService.cursorPickerOpen = true
    var wasOpen = root.open
    root.open = true
    if (wasOpen && overlayLoader.item) overlayLoader.item.prepareOpen()
  }

  function loadDesktopEntries(queryStr) {
    var apps = []
    var entries = DesktopEntries.applications.values
    for (var i = 0; i < entries.length; ++i) {
      var d = entries[i]
      if (!d || d.noDisplay) continue
      var idStem = String(d.id || "").replace(/\.desktop$/i, "")
      apps.push({
        label: d.name || d.id,
        subtext: d.genericName || d.comment || "",
        icon: d.icon || "",
        actionValue: d.id,
        keywords: ((d.keywords ? d.keywords.join(" ") : "") + " " + (d.categories ? d.categories.join(" ") : "") + " " + idStem).trim()
      })
    }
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
    if (SettingsService.fontPickerOpen) SettingsService.fontPickerOpen = false
    if (SettingsService.iconPickerOpen) SettingsService.iconPickerOpen = false
    if (SettingsService.cursorPickerOpen) SettingsService.cursorPickerOpen = false
    root.applyPreset(target, null)
    root.viewInitialRow = 0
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
      if (SettingsService.fontPickerOpen) SettingsService.fontPickerOpen = false
      if (SettingsService.iconPickerOpen) SettingsService.iconPickerOpen = false
      if (SettingsService.cursorPickerOpen) SettingsService.cursorPickerOpen = false
      root.applyPreset(preset, req)
      if (req.itemCount > 0 || req.dmenu) {
        if (req.selectRow !== undefined && req.selectRow >= 0) {
          root.viewInitialRow = Math.min(Math.max(0, Number(req.selectRow)), Math.max(0, cppModel.count - 1))
        } else {
          root.viewInitialRow = Math.max(0, req.activeRow !== undefined ? req.activeRow : 0)
        }
      } else {
        root.loadDesktopEntries(req.query ? String(req.query) : "")
        root.viewInitialRow = (req.selectRow !== undefined && req.selectRow >= 0)
                              ? Math.min(Number(req.selectRow), Math.max(0, cppModel.count - 1))
                              : 0
      }
      var wasOpen = root.open
      root.open = true
      if (wasOpen && overlayLoader.item) overlayLoader.item.prepareOpen()
    }

    onIpcClientCancelled: root.closeAndFree()
  }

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
          const animate = Style.effects.animations && root.viewAnimMs > 0
          backdropScrim.opacity = animate ? 0.0 : 1.0
          launcherView.opacity = animate ? 0.0 : 1.0
          launcherView.scale = animate ? 0.96 : 1.0
          Qt.callLater(function() {
            if (root.open && overlayLoader.item === self) {
              launcherView.prepareOpen(false)
              if (animate) openSequence.restart()
            }
          })
          root.focusOverlay()
        }

        // Single snappy parallel fade+pop (<= 90ms) when animations enabled; instant 0ms when off.
        ParallelAnimation {
          id: openSequence
          NumberAnimation {
            target: backdropScrim
            property: "opacity"
            from: 0.0
            to: 1.0
            duration: Math.min(80, Math.max(40, root.viewAnimMs))
            easing.type: Easing.OutQuad
          }
          NumberAnimation {
            target: launcherView
            property: "opacity"
            from: 0.0
            to: 1.0
            duration: Math.min(90, Math.max(45, root.viewAnimMs))
            easing.type: Easing.OutCubic
          }
          NumberAnimation {
            target: launcherView
            property: "scale"
            from: 0.96
            to: 1.0
            duration: Math.min(90, Math.max(45, root.viewAnimMs))
            easing.type: Easing.OutCubic
          }
        }

        function focusView() {
          launcherView.focusDefault()
        }

        readonly property string anc: LauncherStyle.normalizeAnchor(root.viewAnchor)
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

        // Full-screen translucent dark backdrop scrim (fades in before launcher pops from center).
        Rectangle {
          id: backdropScrim
          anchors.fill: parent
          opacity: 0.0
          color: Qt.rgba(root.palette.dark_background.r, root.palette.dark_background.g, root.palette.dark_background.b, 0.58)
        }

        // Full-screen click/hover catcher prevents follow_mouse focus leak
        // to windows below and enables outside click-to-exit.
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
              ? root.viewMargin
              : (overlayWin.ancRight
                ? Math.max(0, overlayWin.width - width - root.viewMargin)
                : (overlayWin.width - width) / 2)
            return Math.round(Math.max(0, Math.min(Math.max(0, overlayWin.width - width), base + root.viewXOffset)))
          }
          y: {
            var base = overlayWin.ancTop
              ? root.viewMargin
              : (overlayWin.ancBottom
                ? Math.max(0, overlayWin.height - height - root.viewMargin)
                : (overlayWin.height - height) / 2)
            return Math.round(Math.max(0, Math.min(Math.max(0, overlayWin.height - height), base + root.viewYOffset)))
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
            uiScale: root.viewUiScale
            fontFamily: root.viewFontFamily
            headingFontFamily: root.viewHeadingFontFamily
            monoFontFamily: root.viewMonoFontFamily
            iconFontFamily: root.viewIconFontFamily
            renderItemFontPreview: root.viewRenderItemFontPreview
            renderItemIconPreview: root.viewRenderItemIconPreview
            renderItemCursorPreview: root.viewRenderItemCursorPreview
            fontBaseSize: root.viewFontSize
            borderWidth: root.viewBorderWidth
            borderRadius: root.viewBorderRadius
            animationStyle: root.viewAnimStyle
            animationDurationMs: root.viewAnimMs
            presetName: root.activePreset
            showSearch: root.viewShowSearch
            showNumbers: root.viewShowNumbers
            showIcons: root.viewShowIcons
            showSubtext: root.viewShowSubtext
            showPrompt: root.viewShowPrompt
            showFooter: root.viewShowFooter
            centerText: root.viewCenterText
            allowCustomInput: root.viewAllowCustomInput
            onlyMatch: root.viewOnlyMatch
            keyBinds: root.viewKeyBinds
            dynamicHeight: root.viewDynamicHeight
            resultFormat: root.viewResultFormat
            promptText: root.viewPrompt
            placeholderText: root.viewPlaceholder
            emptyIcon: root.viewEmptyIcon
            emptyTitle: root.viewEmptyTitle
            emptySubtitle: root.viewEmptySubtitle
            cardWidth: root.viewWidth
            visibleLines: root.viewLines
            rowHeight: root.viewRowHeight
            initialRow: root.viewInitialRow
            benchAutoAck: root.viewBenchAutoAck

            onViewReadyForBench: {
              if (cppModel.hasActiveIpc()) {
                cppModel.replyIpc("OK\tBENCH_ACK\t" + cppModel.count + "\t" + cppModel.lastFilterUs
                                  + "\t" + launcherView.width + "x" + launcherView.height + "\n")
              }
              root.closeAndFree()
            }

            onAccepted: (actionValue, label, rowIndex) => {
              var shouldLaunchApp = (root.activePreset === "drun" && !root.viewPrintOnly)
              var pickCb = (root.activePreset === "fonts" || root.activePreset === "icons" || root.activePreset === "cursors") ? root._pickCallback : null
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
              if (cppModel.hasActiveIpc()) {
                cppModel.replyIpc("CANCEL\n")
              }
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
    model: root.open ? Quickshell.screens : []

    delegate: Component {
      PanelWindow {
        required property var modelData
        screen: modelData
        visible: root.open && !!root.overlayWindow && modelData.name !== root.overlayWindow.screen.name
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

    function ping(): string {
      return "ok"
    }

    function isOpen(): string {
      return root.open ? "true" : "false"
    }

    function drun(): string {
      root.openPreset("drun", false)
      return "ok"
    }

    function open(preset: string): string {
      root.openPreset(preset || "drun", false)
      return "ok"
    }

    function toggle(preset: string): string {
      root.openPreset(preset || "drun", true)
      return "ok"
    }

    function close(): void {
      root.dismiss()
    }
  }

  Component.onCompleted: {
    cppModel.startIpcServer(root.socketPath)
  }
}

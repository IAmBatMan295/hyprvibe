import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui
import "Sections"

// Responsive Settings overlay with enclosed navigation & content chambers,
// strict Global vs Per-Theme groups, and a footer Target Scope selector (active theme, any theme, or All Themes).
Item {
  id: root

  property bool open: false
  property string activeTab: "global_theme"
  property bool showingPending: false
  property bool scopeMenuOpen: false
  property string pendingScopePick: ""

  signal closeRequested()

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

  readonly property var navGroups: [
    {
      id: "global",
      title: "GLOBAL",
      items: [
        { id: "global_theme", label: "Theme", icon: "", fullTitle: "GLOBAL / Theme" },
        { id: "global_display", label: "Display & Input", icon: "󰍽", fullTitle: "GLOBAL / Display & Input" },
        { id: "global_bar", label: "Bar Layout", icon: "󰕮", fullTitle: "GLOBAL / Bar Layout" },
        { id: "global_launcher", label: "Launcher", icon: "", fullTitle: "GLOBAL / Launcher" },
        { id: "global_screensaver", label: "Screensaver", icon: "󰍹", fullTitle: "GLOBAL / Screensaver" }
      ]
    },
    {
      id: "theme_scoped",
      title: "PER-THEME",
      items: [
        { id: "theme_fonts", label: "Fonts", icon: "󰛖", fullTitle: "PER-THEME / Fonts" },
        { id: "theme_surfaces", label: "Bar & Panels", icon: "󰍜", fullTitle: "PER-THEME / Bar & Panels" },
        { id: "theme_hyprland", label: "Hyprland & Effects", icon: "", fullTitle: "PER-THEME / Hyprland & Effects" }
      ]
    }
  ]

  function _findNavItem(secId) {
    var target = SettingsService.normalizeSectionId(secId)
    for (var gi = 0; gi < navGroups.length; gi++) {
      var items = navGroups[gi].items || []
      for (var ii = 0; ii < items.length; ii++) {
        if (items[ii].id === target) return items[ii]
      }
    }
    return navGroups[0].items[0]
  }

  function currentSectionLabel() {
    if (showingPending) return "Pending Changes"
    var item = _findNavItem(root.activeTab)
    var title = item ? item.fullTitle : "Settings"
    if (SettingsService.activeSectionIsThemed) {
      title += "  [" + SettingsService.targetScopeLabel(SettingsService.targetScope) + "]"
    }
    return title
  }

  function currentSectionIcon() {
    if (showingPending) return "󰄬"
    var item = _findNavItem(root.activeTab)
    return item ? item.icon : ""
  }

  function focusOverlay() {
    if (!root.open) return
    keyRoot.forceActiveFocus()
    Qt.callLater(function() {
      if (root.open) keyRoot.forceActiveFocus()
    })
  }

  function selectSection(secId) {
    var normalized = SettingsService.normalizeSectionId(secId)
    root.scopeMenuOpen = false
    root.pendingScopePick = ""
    root.showingPending = false
    root.activeTab = normalized
    SettingsService.enterSection(normalized)
    if (scrollArea.contentItem) scrollArea.contentItem.contentY = 0
  }

  function stepTab(delta) {
    var flat = []
    for (var gi = 0; gi < navGroups.length; gi++) {
      var items = navGroups[gi].items || []
      for (var ii = 0; ii < items.length; ii++) flat.push(items[ii].id)
    }
    var cur = SettingsService.normalizeSectionId(root.activeTab)
    var idx = flat.indexOf(cur)
    if (idx < 0) idx = 0
    var next = (idx + delta + flat.length) % flat.length
    root.selectSection(flat[next])
  }

  function scopeOptionsList() {
    var out = [{ value: SettingsService.allThemesToken, label: "All Themes (Broadcast)", isAll: true }]
    var list = SettingsService.themes || []
    for (var i = 0; i < list.length; i++) {
      out.push({ value: list[i], label: SettingsService.targetScopeLabel(list[i]), isAll: false })
    }
    return out
  }

  function cycleTargetScope() {
    var opts = scopeOptionsList()
    if (opts.length === 0) return
    var cur = SettingsService.targetScope || SettingsService.currentTheme
    var idx = -1
    for (var i = 0; i < opts.length; i++) {
      if (opts[i].value === cur) { idx = i; break }
    }
    var next = opts[(idx + 1 + opts.length) % opts.length].value
    requestScopeChange(next)
  }

  function requestScopeChange(nextScope) {
    if (!nextScope) return
    if (nextScope === SettingsService.targetScope) {
      root.pendingScopePick = ""
      root.scopeMenuOpen = false
      return
    }
    if (SettingsService.activeSectionIsThemed && SettingsService.sectionDraftDirty(root.activeTab)) {
      root.pendingScopePick = nextScope
      root.scopeMenuOpen = true
      return
    }
    root.pendingScopePick = ""
    root.scopeMenuOpen = false
    SettingsService.setTargetScope(nextScope)
    if (scrollArea.contentItem) scrollArea.contentItem.contentY = 0
  }

  function confirmScopeSwitch(saveFirst) {
    var nextScope = root.pendingScopePick
    if (!nextScope) return
    if (saveFirst) SettingsService.saveSectionDraft(root.activeTab)
    root.pendingScopePick = ""
    root.scopeMenuOpen = false
    SettingsService.setTargetScope(nextScope)
    if (scrollArea.contentItem) scrollArea.contentItem.contentY = 0
  }

  onActiveTabChanged: {
    var normalized = SettingsService.normalizeSectionId(root.activeTab)
    if (normalized !== root.activeTab) {
      root.activeTab = normalized
      return
    }
    if (!root.showingPending) SettingsService.enterSection(normalized)
  }

  onOpenChanged: {
    if (open) {
      var normalized = SettingsService.normalizeSectionId(root.activeTab)
      root.activeTab = normalized
      root.showingPending = false
      root.scopeMenuOpen = false
      root.pendingScopePick = ""
      SettingsService.refreshEnvironment()
      if (SettingsService.currentTheme) SettingsService.setTargetScope(SettingsService.currentTheme)
      SettingsService.enterSection(normalized)
      focusOverlay()
    } else {
      SettingsService.discardSectionDraft(root.activeTab)
      root.showingPending = false
      root.scopeMenuOpen = false
      root.pendingScopePick = ""
    }
  }

  PanelWindow {
    id: overlayWin

    screen: root.activeScreen
    visible: root.open
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "hyprvibe-settings"
    WlrLayershell.layer: SettingsService.overlaySuppressed ? WlrLayer.Top : WlrLayer.Overlay
    WlrLayershell.keyboardFocus: (root.open && !SettingsService.overlaySuppressed)
      ? WlrKeyboardFocus.Exclusive
      : WlrKeyboardFocus.None

    Connections {
      target: SettingsService
      function onOverlaySuppressedChanged() {
        if (!SettingsService.overlaySuppressed && root.open) {
          root.focusOverlay()
        }
      }
    }

    anchors {
      top: true
      bottom: true
      left: true
      right: true
    }

    onVisibleChanged: if (visible) root.focusOverlay()
    onBackingWindowVisibleChanged: if (backingWindowVisible && root.open) root.focusOverlay()

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.AllButtons
      hoverEnabled: true
      onPressed: root.closeRequested()
    }

    FocusScope {
      id: keyRoot
      focus: true
      anchors.centerIn: parent

      readonly property int outerPad: Style.space(28)
      readonly property int maxWinW: Math.max(340, overlayWin.width - outerPad * 2)
      readonly property int maxWinH: Math.max(300, overlayWin.height - outerPad * 2)
      width: Math.min(maxWinW, Math.max(Math.min(maxWinW, Style.space(700)), Math.round(overlayWin.width * 0.68), Style.space(940)))
      height: Math.min(maxWinH, Math.max(Math.min(maxWinH, Style.space(480)), Math.round(overlayWin.height * 0.74), Style.space(650)))

      readonly property int sidebarWidth: Math.max(Style.space(164), Math.min(Style.space(212), Math.round(width * 0.22)))

      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Escape) {
          event.accepted = true
          if (root.scopeMenuOpen) {
            root.pendingScopePick = ""
            root.scopeMenuOpen = false
          } else {
            root.closeRequested()
          }
        } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_Tab) {
          event.accepted = true
          root.stepTab(1)
        } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_Backtab) {
          event.accepted = true
          root.stepTab(-1)
        }
      }

      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        onPressed: function(mouse) {
          mouse.accepted = true
          root.scopeMenuOpen = false
          root.pendingScopePick = ""
          keyRoot.forceActiveFocus()
        }
      }

      BorderSurface {
        id: settingsCard
        anchors.fill: parent
        color: PanelStyle.background
        borderSpec: Border.panelsOrPopupSpec(PanelStyle.border, ThemeStore.popups.border, Math.max(3, Style.borderSize + 1))
        radius: PanelStyle.cornerRadius
        padding: Math.max(Style.space(16), PanelStyle.padding)

        Item {
          id: contentBox
          anchors.fill: parent
          anchors.topMargin: settingsCard.contentTopInset
          anchors.rightMargin: settingsCard.contentRightInset
          anchors.bottomMargin: settingsCard.contentBottomInset
          anchors.leftMargin: settingsCard.contentLeftInset

          readonly property int colGap: Style.space(12)
          readonly property int rowGap: Style.space(10)
          readonly property int innerRadius: PanelStyle.cornerRadius > 0
            ? Math.max(2, PanelStyle.cornerRadius - 4)
            : 0
          readonly property color navChamberFill: Qt.rgba(PanelStyle.darkBackground.r, PanelStyle.darkBackground.g, PanelStyle.darkBackground.b, 0.56)
          readonly property color bodyChamberFill: Qt.rgba(PanelStyle.darkBackground.r, PanelStyle.darkBackground.g, PanelStyle.darkBackground.b, 0.28)
          readonly property color chamberBorder: Qt.rgba(PanelStyle.accent.r, PanelStyle.accent.g, PanelStyle.accent.b, 0.24)

          ColumnLayout {
            id: mainGrid
            anchors.fill: parent
            spacing: contentBox.rowGap

            // 1. Symmetric Header Row
            RowLayout {
              id: headerRow
              Layout.fillWidth: true
              spacing: contentBox.colGap

              readonly property int headerH: Math.max(sideHeader.implicitHeight, mainHeader.implicitHeight)

              PanelHeaderBar {
                id: sideHeader
                Layout.preferredWidth: keyRoot.sidebarWidth
                Layout.minimumWidth: keyRoot.sidebarWidth
                Layout.maximumWidth: keyRoot.sidebarWidth
                Layout.preferredHeight: headerRow.headerH
                height: headerRow.headerH
                iconText: ""
                titleText: "Settings"
              }

              PanelHeaderBar {
                id: mainHeader
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.preferredHeight: headerRow.headerH
                height: headerRow.headerH
                iconText: root.currentSectionIcon()
                titleText: root.currentSectionLabel()

                Text {
                  visible: !root.showingPending && SettingsService.sectionDraftDirty(root.activeTab)
                  textFormat: Text.PlainText
                  text: "UNSAVED"
                  color: PanelStyle.accent
                  font.family: PanelStyle.fontFamily
                  font.pixelSize: PanelStyle.captionSize
                  font.bold: true
                }

                PanelActionButton {
                  iconText: "󰅖"
                  tooltipText: "Close (Esc)"
                  foreground: PanelStyle.foreground
                  fontFamily: PanelStyle.fontFamily
                  onClicked: root.closeRequested()
                }
              }
            }

            // 2. Enclosed Split Chambers
            RowLayout {
              id: bodyRow
              Layout.fillWidth: true
              Layout.fillHeight: true
              spacing: contentBox.colGap

              Rectangle {
                id: navChamber
                Layout.preferredWidth: keyRoot.sidebarWidth
                Layout.minimumWidth: keyRoot.sidebarWidth
                Layout.maximumWidth: keyRoot.sidebarWidth
                Layout.fillHeight: true
                radius: contentBox.innerRadius
                color: contentBox.navChamberFill
                border.width: 1
                border.color: contentBox.chamberBorder

                Flickable {
                  id: navFlick
                  anchors.fill: parent
                  anchors.margins: Style.space(8)
                  contentWidth: width
                  contentHeight: navCol.implicitHeight
                  clip: true
                  boundsBehavior: Flickable.StopAtBounds

                  ScrollBar.vertical: PanelScrollBar {
                    id: navScroll
                    parent: navFlick
                    policy: navCol.implicitHeight > navFlick.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                  }

                  SmoothWheelScroller {
                    parent: navFlick
                    z: 5
                    target: navFlick
                    scrollBar: navScroll
                    wheelStepPx: Style.space(44)
                  }

                  Column {
                    id: navCol
                    width: navFlick.width - (navScroll.visible ? navScroll.width + Style.space(10) : 0)
                    spacing: Style.space(14)

                    Repeater {
                      model: root.navGroups

                      delegate: Column {
                        required property var modelData
                        width: navCol.width
                        spacing: Style.space(4)

                        PanelSectionHeader {
                          width: parent.width
                          text: modelData.title
                          foreground: PanelStyle.foreground
                        }

                        Repeater {
                          model: modelData.items

                          delegate: Button {
                            required property var modelData
                            readonly property bool isCurrent: !root.showingPending && root.activeTab === modelData.id

                            width: parent.width
                            leftAlign: true
                            text: modelData.label
                            iconText: modelData.icon
                            bordered: true
                            active: isCurrent
                            selected: isCurrent
                            foreground: isCurrent ? PanelStyle.accent : PanelStyle.foreground
                            fontFamily: PanelStyle.fontFamily
                            fontSize: PanelStyle.smallSize
                            verticalPadding: Style.space(6)
                            onClicked: root.selectSection(modelData.id)
                          }
                        }
                      }
                    }
                  }
                }
              }

              Rectangle {
                id: bodyChamber
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: contentBox.innerRadius
                color: contentBox.bodyChamberFill
                border.width: 1
                border.color: contentBox.chamberBorder

                ScrollView {
                  id: scrollArea
                  anchors.fill: parent
                  anchors.margins: Style.space(10)
                  padding: 0
                  clip: true
                  ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                  ScrollBar.vertical: PanelScrollBar {
                    id: settingsScroll
                    parent: scrollArea
                    policy: sectionHost.implicitHeight > scrollArea.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                  }
                  Binding {
                    target: scrollArea.contentItem
                    property: "interactive"
                    value: sectionHost.implicitHeight > scrollArea.height
                  }
                  Binding {
                    target: scrollArea.contentItem
                    property: "boundsBehavior"
                    value: Flickable.StopAtBounds
                  }

                  SmoothWheelScroller {
                    parent: scrollArea
                    z: 5
                    target: scrollArea.contentItem
                    scrollBar: settingsScroll
                    wheelStepPx: Style.space(56)
                  }

                  Item {
                    id: sectionHost
                    width: scrollArea.width - (settingsScroll.visible ? settingsScroll.width + Style.space(10) : 0)
                    implicitHeight: currentLoader.item ? currentLoader.item.implicitHeight : 0

                    Loader {
                      id: currentLoader
                      width: parent.width
                      source: {
                        if (root.showingPending) return "Sections/PendingSection.qml"
                        switch (SettingsService.normalizeSectionId(root.activeTab)) {
                          case "global_display": return "Sections/GlobalDisplaySection.qml"
                          case "global_bar": return "Sections/GlobalBarSection.qml"
                          case "global_launcher": return "Sections/GlobalLauncherSection.qml"
                          case "global_screensaver": return "Sections/GlobalScreensaverSection.qml"
                          case "theme_fonts": return "Sections/ThemeFontsSection.qml"
                          case "theme_surfaces": return "Sections/ThemeSurfacesSection.qml"
                          case "theme_hyprland": return "Sections/ThemeHyprlandSection.qml"
                          default: return "Sections/GlobalThemeSection.qml"
                        }
                      }
                    }
                  }
                }
              }
            }

            // 3. Pinned Footer Row (Reset All left | Pending + Target Scope + Reset/Save right)
            RowLayout {
              id: footerRow
              Layout.fillWidth: true
              spacing: contentBox.colGap

              readonly property int footerBtnH: Math.max(
                resetAllBtn.implicitHeight,
                showPendingBtn.implicitHeight,
                backBtn.implicitHeight,
                scopeBtn.implicitHeight,
                resetSecBtn.implicitHeight,
                saveSecBtn.implicitHeight,
                discardAllBtn.implicitHeight,
                applyBtn.implicitHeight
              )

              Button {
                id: resetAllBtn
                Layout.preferredWidth: keyRoot.sidebarWidth
                Layout.minimumWidth: keyRoot.sidebarWidth
                Layout.maximumWidth: keyRoot.sidebarWidth
                Layout.preferredHeight: footerRow.footerBtnH
                iconText: "󰜉"
                text: "Reset All"
                tooltipText: "Stage factory defaults across Global and every Theme (review before Apply)"
                bordered: true
                enabled: !SettingsService.applying
                foreground: PanelStyle.urgent
                fontFamily: PanelStyle.fontFamily
                fontSize: PanelStyle.smallSize
                opacity: enabled ? 1.0 : 0.45
                onClicked: {
                  root.scopeMenuOpen = false
                  root.pendingScopePick = ""
                  SettingsService.stageResetAllDefaults()
                  root.showingPending = true
                  if (scrollArea.contentItem) scrollArea.contentItem.contentY = 0
                }
              }

              RowLayout {
                id: rightFooter
                Layout.fillWidth: true
                spacing: Style.space(8)

                Button {
                  id: showPendingBtn
                  visible: !root.showingPending
                  readonly property string baseLbl: rightFooter.width < Style.space(560) ? "Pending" : "Show Pending"
                  text: baseLbl + (SettingsService.pendingCount > 0 ? " (" + SettingsService.pendingCount + ")" : "")
                  Layout.preferredHeight: footerRow.footerBtnH
                  bordered: true
                  active: SettingsService.hasPendingChanges
                  selected: SettingsService.hasPendingChanges
                  foreground: SettingsService.hasPendingChanges ? PanelStyle.accent : PanelStyle.foreground
                  fontFamily: PanelStyle.fontFamily
                  fontSize: PanelStyle.smallSize
                  onClicked: {
                    root.scopeMenuOpen = false
                    root.pendingScopePick = ""
                    SettingsService.discardSectionDraft(root.activeTab)
                    root.showingPending = true
                    if (scrollArea.contentItem) scrollArea.contentItem.contentY = 0
                  }
                }

                Button {
                  id: backBtn
                  visible: root.showingPending
                  text: "Back"
                  Layout.preferredHeight: footerRow.footerBtnH
                  bordered: true
                  enabled: !SettingsService.applying
                  foreground: PanelStyle.foreground
                  fontFamily: PanelStyle.fontFamily
                  fontSize: PanelStyle.smallSize
                  opacity: enabled ? 1.0 : 0.45
                  onClicked: root.selectSection(root.activeTab)
                }

                Item { Layout.fillWidth: true }

                // Contextual Target Scope Selector (Locked to Global on global tabs, selectable on PER-THEME tabs)
                Button {
                  id: scopeBtn
                  visible: !root.showingPending
                  readonly property bool isThemed: SettingsService.activeSectionIsThemed
                  readonly property bool isAll: SettingsService.targetScope === SettingsService.allThemesToken
                  text: !isThemed
                    ? "Target: Global"
                    : ((isAll ? "Target: All Themes" : ("Theme: " + SettingsService.targetScopeLabel(SettingsService.targetScope)))
                        + (root.scopeMenuOpen ? "  ▴" : "  ▾"))
                  tooltipText: !isThemed
                    ? "Global settings apply regardless of active theme"
                    : "Choose which theme receives changes (defaults to active theme, or pick All Themes)"
                  Layout.preferredHeight: footerRow.footerBtnH
                  bordered: true
                  enabled: !SettingsService.applying && isThemed
                  active: isThemed && (root.scopeMenuOpen || isAll)
                  selected: isThemed && isAll
                  foreground: !isThemed ? PanelStyle.mutedText : (isAll || root.scopeMenuOpen ? PanelStyle.accent : PanelStyle.foreground)
                  fontFamily: PanelStyle.fontFamily
                  fontSize: PanelStyle.captionSize
                  opacity: isThemed ? 1.0 : 0.65
                  onClicked: {
                    root.pendingScopePick = ""
                    root.scopeMenuOpen = !root.scopeMenuOpen
                  }
                }

                Button {
                  id: resetSecBtn
                  visible: !root.showingPending
                  text: "Reset"
                  tooltipText: SettingsService.activeSectionIsThemed && SettingsService.targetScope === SettingsService.allThemesToken
                    ? "Stage factory defaults for this section across all themes"
                    : "Restore this section to defaults"
                  Layout.preferredHeight: footerRow.footerBtnH
                  bordered: true
                  enabled: !SettingsService.applying
                  foreground: PanelStyle.urgent
                  fontFamily: PanelStyle.fontFamily
                  fontSize: PanelStyle.smallSize
                  opacity: enabled ? 1.0 : 0.45
                  onClicked: SettingsService.resetSectionDraftToDefaults(root.activeTab)
                }

                Button {
                  id: saveSecBtn
                  visible: !root.showingPending
                  readonly property bool isDirty: SettingsService.sectionDraftDirty(root.activeTab)
                  text: "Save"
                  Layout.preferredHeight: footerRow.footerBtnH
                  bordered: true
                  enabled: !SettingsService.applying && isDirty
                  active: enabled
                  selected: enabled
                  foreground: enabled ? PanelStyle.accent : PanelStyle.mutedText
                  fontFamily: PanelStyle.fontFamily
                  fontSize: PanelStyle.smallSize
                  opacity: enabled ? 1.0 : 0.45
                  onClicked: SettingsService.saveSectionDraft(root.activeTab)
                }

                Button {
                  id: discardAllBtn
                  visible: root.showingPending
                  text: "Discard All"
                  Layout.preferredHeight: footerRow.footerBtnH
                  bordered: true
                  enabled: !SettingsService.applying && SettingsService.hasPendingChanges
                  foreground: PanelStyle.mutedText
                  fontFamily: PanelStyle.fontFamily
                  fontSize: PanelStyle.smallSize
                  opacity: enabled ? 1.0 : 0.45
                  onClicked: SettingsService.discardAllPending()
                }

                Button {
                  id: applyBtn
                  visible: root.showingPending
                  text: SettingsService.applying
                    ? "Applying..."
                    : ("Apply Changes" + (SettingsService.pendingCount > 0 ? " (" + SettingsService.pendingCount + ")" : ""))
                  Layout.preferredHeight: footerRow.footerBtnH
                  bordered: true
                  enabled: !SettingsService.applying && SettingsService.hasPendingChanges
                  active: enabled
                  selected: enabled
                  foreground: enabled ? PanelStyle.accent : PanelStyle.mutedText
                  fontFamily: PanelStyle.fontFamily
                  fontSize: PanelStyle.smallSize
                  opacity: enabled ? 1.0 : 0.45
                  onClicked: SettingsService.applyPendingChanges()
                }
              }
            }
          }

          // Floating Target Scope Popup (anchored right above scopeBtn, contained cleanly inside contentBox)
          BorderSurface {
            id: scopeMenu
            visible: root.scopeMenuOpen && !root.showingPending && SettingsService.activeSectionIsThemed
            z: 30
            width: Math.max(Style.space(260), scopeBtn.width)
            implicitHeight: scopeCol.implicitHeight + contentTopInset + contentBottomInset
            height: Math.min(contentBox.height - footerRow.height - Style.space(24), implicitHeight)
            x: Math.max(0, Math.min(contentBox.width - width, rightFooter.x + scopeBtn.x + scopeBtn.width - width))
            y: Math.max(0, footerRow.y - height - Style.space(8))
            color: PanelStyle.darkBackground
            borderSpec: Border.panelsOrPopupSpec(PanelStyle.border, ThemeStore.popups.border, Math.max(1, Style.normalBorderWidth))
            radius: contentBox.innerRadius
            padding: Style.space(10)

            Column {
              id: scopeCol
              x: scopeMenu.contentLeftInset
              y: scopeMenu.contentTopInset
              width: Math.max(0, scopeMenu.width - scopeMenu.contentLeftInset - scopeMenu.contentRightInset)
              spacing: Style.space(6)

              PanelSectionHeader {
                width: parent.width
                text: "EDIT TARGET THEME"
                foreground: PanelStyle.foreground
              }

              // Inline confirmation prompt if user attempts switching target with unsaved edits
              Column {
                visible: root.pendingScopePick !== ""
                width: parent.width
                spacing: Style.space(6)

                Text {
                  width: parent.width
                  wrapMode: Text.WordWrap
                  textFormat: Text.PlainText
                  text: "Save edits for \"" + SettingsService.targetScopeLabel(SettingsService.targetScope)
                    + "\" before switching to \"" + SettingsService.targetScopeLabel(root.pendingScopePick) + "\"?"
                  color: PanelStyle.accent
                  font.family: PanelStyle.fontFamily
                  font.pixelSize: PanelStyle.captionSize
                }

                Row {
                  width: parent.width
                  spacing: Style.space(6)

                  Button {
                    text: "Save & Switch"
                    bordered: true
                    active: true
                    foreground: PanelStyle.accent
                    fontFamily: PanelStyle.fontFamily
                    fontSize: PanelStyle.captionSize
                    onClicked: root.confirmScopeSwitch(true)
                  }

                  Button {
                    text: "Discard & Switch"
                    bordered: true
                    foreground: PanelStyle.urgent
                    fontFamily: PanelStyle.fontFamily
                    fontSize: PanelStyle.captionSize
                    onClicked: root.confirmScopeSwitch(false)
                  }
                }
              }

              Repeater {
                model: root.pendingScopePick === "" ? root.scopeOptionsList() : []

                delegate: Button {
                  required property var modelData
                  readonly property bool isChosen: modelData.value === SettingsService.targetScope
                  width: scopeCol.width
                  leftAlign: true
                  text: modelData.label
                  iconText: modelData.isAll ? "󰕮" : ""
                  bordered: true
                  selected: isChosen
                  active: isChosen
                  foreground: isChosen ? PanelStyle.accent : (modelData.isAll ? PanelStyle.lightForeground : PanelStyle.foreground)
                  fontFamily: PanelStyle.fontFamily
                  fontSize: PanelStyle.captionSize
                  verticalPadding: Style.space(5)
                  onClicked: root.requestScopeChange(modelData.value)
                }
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
        visible: root.open && !SettingsService.fontPickerOpen && !!overlayWin.screen && modelData.name !== overlayWin.screen.name
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "hyprvibe-settings-dismiss"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        anchors { top: true; bottom: true; left: true; right: true }

        MouseArea {
          anchors.fill: parent
          acceptedButtons: Qt.AllButtons
          onPressed: root.closeRequested()
        }
      }
    }
  }
}

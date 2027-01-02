import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import Quickshell.Wayland
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui
import "Sections"

// Floating Settings window aligned with HyprVibe's Split Ledger language
// (Panels, Launchers, Polkit, and SDDM): single outer frame, split header,
// edge-to-edge muted@0.34 hairlines, borderless wash-only sidebar rows,
// and a flat text action footer with contextual Target Scope selector.
Item {
  id: root

  property bool open: false
  property string activeTab: "global_theme"
  property bool showingPending: false
  property bool scopeMenuOpen: false
  property string pendingScopePick: ""
  property bool confirmGlobalEnableOpen: false

  signal closeRequested()

  readonly property var activeScreen: ScreenHelper.activeScreen
  readonly property bool activeSectionDirty: SettingsService.sectionDraftDirty(root.activeTab)

  readonly property var navGroups: SettingsService.navGroups()

  function currentSectionGroup() {
    if (showingPending) return "QUEUE"
    return SettingsService.sectionMeta(root.activeTab).groupTitle
  }

  function currentSectionLabel() {
    if (showingPending) return "Pending Changes"
    return SettingsService.sectionMeta(root.activeTab).fullTitle || "Settings"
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
    root.confirmGlobalEnableOpen = false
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
    var out = []
    var list = SettingsService.themes || []
    for (var i = 0; i < list.length; i++) {
      out.push({ value: list[i], label: SettingsService.targetScopeLabel(list[i]) })
    }
    return out
  }

  function requestScopeChange(nextScope) {
    if (!nextScope) return
    root.confirmGlobalEnableOpen = false
    if (nextScope === SettingsService.targetScope) {
      root.pendingScopePick = ""
      root.scopeMenuOpen = false
      return
    }
    if (SettingsService.activeSectionIsThemed && root.activeSectionDirty) {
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
    root.confirmGlobalEnableOpen = false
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
      root.confirmGlobalEnableOpen = false
      SettingsService.refreshEnvironment()
      if (SettingsService.currentTheme) SettingsService.setTargetScope(SettingsService.currentTheme)
      SettingsService.enterSection(normalized)
      focusOverlay()
    } else {
      SettingsService.discardSectionDraft(root.activeTab)
      root.showingPending = false
      root.scopeMenuOpen = false
      root.pendingScopePick = ""
      root.confirmGlobalEnableOpen = false
    }
  }

  Connections {
    target: SettingsService
    function onActiveSectionIsGlobalChanged() { root.confirmGlobalEnableOpen = false }
    function onEffectiveTargetThemeChanged() { root.confirmGlobalEnableOpen = false }
  }

  component FooterAction: Item {
    id: actRoot
    property string text: ""
    property string tooltipText: ""
    property color textColor: PanelStyle.mutedText
    property color hoverColor: PanelStyle.lightForeground
    property real padX: Style.space(14)
    signal clicked()

    readonly property bool hot: actMouse.containsMouse
    implicitWidth: actLabel.implicitWidth + (padX * 2)
    implicitHeight: Style.space(34)

    Text {
      id: actLabel
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: actRoot.text
      color: !actRoot.enabled
        ? PanelStyle.disabledText
        : (actRoot.hot ? actRoot.hoverColor : actRoot.textColor)
      font.family: PanelStyle.fontFamily
      font.pixelSize: PanelStyle.captionSize
      font.bold: true
      font.letterSpacing: 1.1
    }

    PanelToolTip {
      visible: actMouse.containsMouse && actRoot.tooltipText !== ""
      text: actRoot.tooltipText
      delay: 420
      fontFamily: PanelStyle.fontFamily
    }

    MouseArea {
      id: actMouse
      anchors.fill: parent
      hoverEnabled: true
      enabled: actRoot.enabled
      cursorShape: actRoot.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: actRoot.clicked()
    }
  }

  FloatingWindow {
    id: overlayWin

    visible: root.open
    title: "Settings"
    color: "transparent"
    readonly property int _scrW: root.activeScreen ? root.activeScreen.width : 1440
    readonly property int _scrH: root.activeScreen ? root.activeScreen.height : 900
    readonly property int _defaultW: Math.max(Style.space(720), Math.min(Math.round(_scrW * 0.68), Style.space(960)))
    readonly property int _defaultH: Math.max(Style.space(500), Math.min(Math.round(_scrH * 0.74), Style.space(660)))
    implicitWidth: _defaultW
    implicitHeight: _defaultH
    minimumSize: Qt.size(Math.min(_defaultW, Style.space(640)), Math.min(_defaultH, Style.space(440)))

    onVisibleChanged: {
      if (visible) root.focusOverlay()
      else if (root.open) root.closeRequested()
    }

    FocusScope {
      id: keyRoot
      focus: true
      anchors.fill: parent

      readonly property int sidebarWidth: Math.max(Style.space(184), Math.min(Style.space(226), Math.round(width * 0.24)))

      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Escape) {
          event.accepted = true
          if (root.scopeMenuOpen) {
            root.pendingScopePick = ""
            root.scopeMenuOpen = false
          } else if (root.confirmGlobalEnableOpen) {
            root.confirmGlobalEnableOpen = false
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
        borderSpec: Border.none()
        radius: PanelStyle.cornerRadius

        readonly property int dividerThickness: Math.max(1, Style.borderSize)
        readonly property color dividerColor: PanelStyle.dividerColor
        readonly property int headerHeight: Math.max(Style.space(46), PanelStyle.headingSize + Style.space(22))
        readonly property int footerHeight: Style.space(44)
        readonly property int padX: Style.space(18)

        ColumnLayout {
          id: mainGrid
          anchors.fill: parent
          spacing: 0

          // 1. Split Ledger Header (Settings | Section + Scope tag + Unsaved + Close)
          Item {
            id: headerBar
            Layout.fillWidth: true
            Layout.preferredHeight: settingsCard.headerHeight

            RowLayout {
              anchors.fill: parent
              anchors.bottomMargin: settingsCard.dividerThickness
              spacing: 0

              // Left header cell (matches sidebar width)
              Item {
                Layout.preferredWidth: keyRoot.sidebarWidth
                Layout.minimumWidth: keyRoot.sidebarWidth
                Layout.maximumWidth: keyRoot.sidebarWidth
                Layout.fillHeight: true

                Text {
                  anchors.left: parent.left
                  anchors.leftMargin: settingsCard.padX
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(12)
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: "Settings"
                  color: PanelStyle.lightForeground
                  font.family: PanelStyle.headingFontFamily
                  font.pixelSize: PanelStyle.headingSize
                  font.weight: PanelStyle.headingWeight > 0 ? PanelStyle.headingWeight : Font.Bold
                  elide: Text.ElideRight
                }
              }

              // Vertical header splitter
              Rectangle {
                Layout.fillHeight: true
                Layout.preferredWidth: settingsCard.dividerThickness
                antialiasing: false
                color: settingsCard.dividerColor
              }

              // Right header cell
              Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                RowLayout {
                  anchors.fill: parent
                  anchors.leftMargin: settingsCard.padX
                  anchors.rightMargin: Style.space(12)
                  spacing: Style.space(8)

                  Text {
                    textFormat: Text.PlainText
                    text: root.currentSectionGroup()
                    color: PanelStyle.mutedText
                    font.family: PanelStyle.headingFontFamily
                    font.pixelSize: PanelStyle.captionSize
                    font.bold: true
                    font.letterSpacing: 1.0
                  }

                  Text {
                    textFormat: Text.PlainText
                    text: "/"
                    color: Qt.rgba(PanelStyle.mutedText.r, PanelStyle.mutedText.g, PanelStyle.mutedText.b, 0.55)
                    font.family: PanelStyle.monoFontFamily
                    font.pixelSize: PanelStyle.smallSize
                  }

                  Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: root.currentSectionLabel()
                    color: PanelStyle.lightForeground
                    font.family: PanelStyle.headingFontFamily
                    font.pixelSize: PanelStyle.headingSize
                    font.weight: PanelStyle.headingWeight > 0 ? PanelStyle.headingWeight : Font.Bold
                    elide: Text.ElideRight
                  }

                  Text {
                    visible: !root.showingPending && SettingsService.activeSectionIsThemed && !SettingsService.activeSectionIsGlobal
                    textFormat: Text.PlainText
                    text: SettingsService.effectiveTargetTheme === SettingsService.currentTheme
                      ? SettingsService.targetScopeLabel(SettingsService.targetScope)
                      : (SettingsService.targetScopeLabel(SettingsService.targetScope) + " (inactive)")
                    color: PanelStyle.mutedText
                    font.family: PanelStyle.monoFontFamily
                    font.pixelSize: PanelStyle.captionSize
                  }

                  Button {
                    id: headerGlobalToggleBtn
                    visible: !root.showingPending && SettingsService.activeSectionIsThemed
                    Layout.alignment: Qt.AlignVCenter
                    text: SettingsService.activeSectionIsGlobal ? "GLOBAL: ON" : "GLOBAL: OFF"
                    tooltipText: SettingsService.activeSectionIsGlobal
                      ? "Global mode ON — applies to all themes including future ones. Click to switch to per-theme."
                      : "Per-theme mode — click to apply this theme's settings globally to all themes."
                    bordered: true
                    active: SettingsService.activeSectionIsGlobal
                    selected: SettingsService.activeSectionIsGlobal
                    foreground: SettingsService.activeSectionIsGlobal ? PanelStyle.accent : PanelStyle.mutedText
                    fontFamily: PanelStyle.monoFontFamily
                    fontSize: PanelStyle.captionSize
                    horizontalPadding: Style.space(10)
                    verticalPadding: Style.space(4)
                    enabled: !SettingsService.applying
                    onClicked: {
                      if (SettingsService.activeSectionIsGlobal) {
                        root.confirmGlobalEnableOpen = false
                        SettingsService.disableGlobalForSection(root.activeTab)
                      } else {
                        root.scopeMenuOpen = false
                        root.pendingScopePick = ""
                        root.confirmGlobalEnableOpen = !root.confirmGlobalEnableOpen
                      }
                    }
                  }

                  Text {
                    visible: !root.showingPending && root.activeSectionDirty
                    textFormat: Text.PlainText
                    text: "UNSAVED"
                    color: PanelStyle.accent
                    font.family: PanelStyle.fontFamily
                    font.pixelSize: PanelStyle.captionSize
                    font.bold: true
                    font.letterSpacing: 0.9
                  }

                  Button {
                    iconText: "󰅖"
                    tooltipText: "Close (Esc)"
                    foreground: PanelStyle.mutedText
                    hoverColor: PanelStyle.mutedText
                    iconFontFamily: PanelStyle.iconFontFamily
                    fontFamily: PanelStyle.fontFamily
                    onClicked: root.closeRequested()
                  }
                }
              }
            }

            // Edge-to-edge header splitter
            Rectangle {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              height: settingsCard.dividerThickness
              antialiasing: false
              color: settingsCard.dividerColor
            }
          }

          // 2. Split Ledger Body (Borderless flush nav rail | Vertical hairline | Scrollable ledger)
          RowLayout {
            id: bodyRow
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            // Left sidebar rail (flush edge-to-edge wash rows, zero inner card border)
            Item {
              id: navPane
              Layout.preferredWidth: keyRoot.sidebarWidth
              Layout.minimumWidth: keyRoot.sidebarWidth
              Layout.maximumWidth: keyRoot.sidebarWidth
              Layout.fillHeight: true

              Rectangle {
                anchors.fill: parent
                color: Qt.rgba(PanelStyle.darkBackground.r, PanelStyle.darkBackground.g, PanelStyle.darkBackground.b, 0.24)
              }

              Flickable {
                id: navFlick
                anchors.fill: parent
                anchors.topMargin: Style.space(10)
                anchors.bottomMargin: Style.space(10)
                contentWidth: width
                contentHeight: navCol.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                ScrollBar.vertical: PanelScrollBar {
                  id: navScroll
                  parent: navFlick
                  edgeGap: Style.space(4)
                  verticalGap: Style.space(6)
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
                  width: navFlick.width
                  spacing: Style.space(12)

                  Repeater {
                    model: root.navGroups

                    delegate: Column {
                      id: navGroupCol
                      required property var modelData
                      required property int index
                      width: navCol.width
                      spacing: 0

                      PanelSeparator {
                        visible: navGroupCol.index > 0
                        width: navGroupCol.width
                        foreground: PanelStyle.foreground
                      }

                      Item {
                        width: navGroupCol.width
                        height: Style.space(28) + (navGroupCol.index > 0 ? Style.space(8) : 0)

                        PanelSectionHeader {
                          anchors.left: parent.left
                          anchors.leftMargin: settingsCard.padX
                          anchors.bottom: parent.bottom
                          anchors.bottomMargin: Style.space(6)
                          topPad: 0
                          bottomPad: 0
                          text: navGroupCol.modelData.title
                          foreground: PanelStyle.foreground
                        }
                      }

                      Repeater {
                        model: navGroupCol.modelData.items

                        delegate: CursorSurface {
                          id: navItem
                          required property var modelData
                          readonly property bool isCurrent: !root.showingPending && root.activeTab === modelData.id

                          width: navGroupCol.width
                          height: Style.space(34)
                          current: isCurrent
                          hasCursor: navMouse.containsMouse
                          pressed: navMouse.pressed
                          accent: PanelStyle.accent

                          RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: settingsCard.padX
                            anchors.rightMargin: Style.space(12)
                            spacing: Style.space(10)

                            Text {
                              textFormat: Text.PlainText
                              text: navItem.modelData.icon
                              color: navItem.isCurrent ? PanelStyle.accent : PanelStyle.mutedText
                              font.family: PanelStyle.iconFontFamily
                              font.pixelSize: PanelStyle.iconSize
                              Layout.preferredWidth: Style.space(18)
                              horizontalAlignment: Text.AlignHCenter
                              Layout.alignment: Qt.AlignVCenter
                            }

                            Text {
                              Layout.fillWidth: true
                              textFormat: Text.PlainText
                              text: navItem.modelData.label
                              color: navItem.isCurrent ? PanelStyle.lightForeground : PanelStyle.mutedText
                              font.family: PanelStyle.fontFamily
                              font.pixelSize: PanelStyle.smallSize
                              font.bold: navItem.isCurrent
                              elide: Text.ElideRight
                              Layout.alignment: Qt.AlignVCenter
                            }
                          }

                          MouseArea {
                            id: navMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.selectSection(navItem.modelData.id)
                          }
                        }
                      }
                    }
                  }
                }
              }
            }

            // Continuous vertical hairline between sidebar and main content
            Rectangle {
              Layout.fillHeight: true
              Layout.preferredWidth: settingsCard.dividerThickness
              antialiasing: false
              color: settingsCard.dividerColor
            }

            // Right content ledger
            ColumnLayout {
              id: bodyPane
              Layout.fillWidth: true
              Layout.fillHeight: true
              spacing: 0

              ThemeScopeNotice {
                id: scopeConfirmStrip
                Layout.fillWidth: true
                visible: root.confirmGlobalEnableOpen && !root.showingPending && SettingsService.activeSectionIsThemed && !SettingsService.activeSectionIsGlobal
                onConfirmed: {
                  root.confirmGlobalEnableOpen = false
                  SettingsService.enableGlobalForSection(root.activeTab)
                }
                onCancelled: root.confirmGlobalEnableOpen = false
              }

              ScrollView {
                id: scrollArea
                Layout.fillWidth: true
                Layout.fillHeight: true
                padding: 0
                clip: true
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                ScrollBar.vertical: PanelScrollBar {
                  id: settingsScroll
                  parent: scrollArea
                  edgeGap: Style.space(6)
                  verticalGap: Style.space(8)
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
                  readonly property real topPad: Style.space(16)
                  width: scrollArea.width - (settingsScroll.visible ? settingsScroll.width + settingsScroll.edgeGap + Style.space(8) : 0)
                  implicitHeight: (currentLoader.item ? currentLoader.item.implicitHeight : 0) + topPad + Style.space(18)

                  Loader {
                    id: currentLoader
                    x: settingsCard.padX
                    y: sectionHost.topPad
                    width: Math.max(0, sectionHost.width - (settingsCard.padX * 2))
                    readonly property string resolvedSectionId: SettingsService.normalizeSectionId(root.activeTab)
                    source: root.showingPending
                      ? "Sections/PendingSection.qml"
                      : SettingsService.sectionMeta(resolvedSectionId).source
                    onLoaded: {
                      if (item && "sectionId" in item) item.sectionId = currentLoader.resolvedSectionId
                    }
                    onResolvedSectionIdChanged: {
                      if (item && "sectionId" in item) item.sectionId = currentLoader.resolvedSectionId
                    }
                  }
                }
              }
            }
          }

          // 3. Edge-to-edge Split Ledger Footer (RESET ALL | PENDING | TARGET | RESET / SAVE)
          Item {
            id: footerBar
            Layout.fillWidth: true
            Layout.preferredHeight: settingsCard.footerHeight

            // Top footer splitter
            Rectangle {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              height: settingsCard.dividerThickness
              antialiasing: false
              color: settingsCard.dividerColor
            }

            RowLayout {
              id: footerRow
              anchors.fill: parent
              anchors.topMargin: settingsCard.dividerThickness
              spacing: 0

              // Left footer cell: Reset All
              FooterAction {
                id: resetAllBtn
                Layout.preferredWidth: keyRoot.sidebarWidth
                Layout.minimumWidth: keyRoot.sidebarWidth
                Layout.maximumWidth: keyRoot.sidebarWidth
                Layout.fillHeight: true
                text: "RESET ALL"
                tooltipText: "Stage factory defaults across Global and every Theme (review before Apply)"
                textColor: PanelStyle.mutedText
                hoverColor: PanelStyle.urgent
                enabled: !SettingsService.applying
                onClicked: {
                  root.scopeMenuOpen = false
                  root.pendingScopePick = ""
                  root.confirmGlobalEnableOpen = false
                  SettingsService.stageResetAllDefaults()
                  root.showingPending = true
                  if (scrollArea.contentItem) scrollArea.contentItem.contentY = 0
                }
              }

              // Vertical footer splitter
              Rectangle {
                Layout.fillHeight: true
                Layout.preferredWidth: settingsCard.dividerThickness
                antialiasing: false
                color: settingsCard.dividerColor
              }

              // Right footer action strip (calm flat ledger text + full-height hairline separator)
              RowLayout {
                id: rightFooter
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.leftMargin: Style.space(4)
                Layout.rightMargin: Style.space(6)
                spacing: 0

                FooterAction {
                  id: showPendingBtn
                  visible: !root.showingPending
                  Layout.fillHeight: true
                  text: (SettingsService.pendingCount > 0 ? "PENDING (" + SettingsService.pendingCount + ")" : "PENDING")
                  textColor: SettingsService.hasPendingChanges ? PanelStyle.accent : PanelStyle.mutedText
                  hoverColor: SettingsService.hasPendingChanges ? PanelStyle.accent : PanelStyle.lightForeground
                  onClicked: {
                    root.scopeMenuOpen = false
                    root.pendingScopePick = ""
                    root.confirmGlobalEnableOpen = false
                    SettingsService.discardSectionDraft(root.activeTab)
                    root.showingPending = true
                    if (scrollArea.contentItem) scrollArea.contentItem.contentY = 0
                  }
                }

                FooterAction {
                  id: backBtn
                  visible: root.showingPending
                  Layout.fillHeight: true
                  text: "BACK"
                  enabled: !SettingsService.applying
                  textColor: PanelStyle.mutedText
                  hoverColor: PanelStyle.lightForeground
                  onClicked: root.selectSection(root.activeTab)
                }

                Item { Layout.fillWidth: true }

                FooterAction {
                  id: scopeBtn
                  visible: !root.showingPending
                  readonly property bool isThemed: SettingsService.activeSectionIsThemed
                  readonly property bool isGlobal: !isThemed || SettingsService.activeSectionIsGlobal
                  Layout.fillHeight: true
                  text: isGlobal
                    ? "TARGET: GLOBAL"
                    : ("TARGET: " + SettingsService.targetScopeLabel(SettingsService.targetScope).toUpperCase()
                        + (root.scopeMenuOpen ? "  ▴" : "  ▾"))
                  tooltipText: isGlobal
                    ? (isThemed
                      ? "Global mode is ON for this tab — applies to all themes"
                      : "Global settings apply regardless of active theme")
                    : "Choose which theme receives changes (defaults to active theme)"
                  enabled: !SettingsService.applying && !isGlobal
                  textColor: isGlobal
                    ? PanelStyle.mutedText
                    : (root.scopeMenuOpen ? PanelStyle.accent : PanelStyle.foreground)
                  hoverColor: PanelStyle.accent
                  onClicked: {
                    root.pendingScopePick = ""
                    root.scopeMenuOpen = !root.scopeMenuOpen
                  }
                }

                Rectangle {
                  visible: !root.showingPending
                  Layout.fillHeight: true
                  Layout.preferredWidth: settingsCard.dividerThickness
                  antialiasing: false
                  color: settingsCard.dividerColor
                }

                FooterAction {
                  id: resetSecBtn
                  visible: !root.showingPending
                  Layout.fillHeight: true
                  text: "RESET"
                  tooltipText: SettingsService.activeSectionIsGlobal
                    ? "Reset global overrides for this tab to built-in defaults (Global stays ON)"
                    : "Restore this section to defaults"
                  enabled: !SettingsService.applying
                  textColor: PanelStyle.mutedText
                  hoverColor: PanelStyle.urgent
                  onClicked: SettingsService.resetSectionDraftToDefaults(root.activeTab)
                }

                FooterAction {
                  id: saveSecBtn
                  visible: !root.showingPending
                  Layout.fillHeight: true
                  text: "SAVE"
                  enabled: !SettingsService.applying && root.activeSectionDirty
                  textColor: enabled ? PanelStyle.accent : PanelStyle.mutedText
                  hoverColor: PanelStyle.accent
                  onClicked: SettingsService.saveSectionDraft(root.activeTab)
                }

                FooterAction {
                  id: discardAllBtn
                  visible: root.showingPending
                  Layout.fillHeight: true
                  text: "DISCARD ALL"
                  enabled: !SettingsService.applying && SettingsService.hasPendingChanges
                  textColor: PanelStyle.mutedText
                  hoverColor: PanelStyle.urgent
                  onClicked: SettingsService.discardAllPending()
                }

                FooterAction {
                  id: applyBtn
                  visible: root.showingPending
                  Layout.fillHeight: true
                  text: SettingsService.applying
                    ? "APPLYING..."
                    : ("APPLY" + (SettingsService.pendingCount > 0 ? " (" + SettingsService.pendingCount + ")" : ""))
                  enabled: !SettingsService.applying && SettingsService.hasPendingChanges
                  textColor: enabled ? PanelStyle.accent : PanelStyle.mutedText
                  hoverColor: PanelStyle.accent
                  onClicked: SettingsService.applyPendingChanges()
                }
              }
            }
          }
        }

        // Floating Target Scope Popup (Split Ledger style, anchored flush above footer splitter)
        ScopeMenuPopup {
          id: scopeMenu
          visible: root.scopeMenuOpen && !root.showingPending && SettingsService.activeSectionIsThemed && !SettingsService.activeSectionIsGlobal
          z: 30
          width: Math.max(Style.space(260), scopeBtn.implicitWidth + Style.space(24))
          height: Math.min(settingsCard.height - settingsCard.footerHeight - Style.space(24), implicitHeight)
          x: Math.max(Style.space(8), Math.min(settingsCard.width - width - Style.space(8), settingsCard.width - width - Style.space(12)))
          y: Math.max(Style.space(8), settingsCard.height - settingsCard.footerHeight - height - Style.space(6))
          options: root.scopeOptionsList()
          targetScope: SettingsService.targetScope
          pendingScopePick: root.pendingScopePick
          dividerThickness: settingsCard.dividerThickness
          dividerColor: settingsCard.dividerColor
          onScopePicked: function(scope) { root.requestScopeChange(scope) }
          onConfirmSwitch: function(saveFirst) { root.confirmScopeSwitch(saveFirst) }
        }
      }
    }
  }
}

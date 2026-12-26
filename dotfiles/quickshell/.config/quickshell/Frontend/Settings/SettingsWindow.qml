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
        { id: "global_theme", label: "Theme & Icons", icon: "", fullTitle: "Theme & Icons" },
        { id: "global_display", label: "Display & Geometry", icon: "󰍽", fullTitle: "Display & Geometry" },
        { id: "global_bar", label: "Bar Layout", icon: "󰕮", fullTitle: "Bar Layout" },
        { id: "global_launcher", label: "Launcher", icon: "", fullTitle: "Launcher" },
        { id: "global_screensaver", label: "Screensaver", icon: "󰍹", fullTitle: "Screensaver" }
      ]
    },
    {
      id: "theme_scoped",
      title: "PER-THEME",
      items: [
        { id: "theme_fonts", label: "Fonts", icon: "󰛖", fullTitle: "Fonts" },
        { id: "theme_surfaces", label: "Surfaces", icon: "󰍜", fullTitle: "Surfaces & Transparency" },
        { id: "theme_hyprland", label: "Hyprland & Effects", icon: "", fullTitle: "Hyprland & Effects" }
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

  function currentSectionGroup() {
    if (showingPending) return "QUEUE"
    return SettingsService.activeSectionIsThemed ? "PER-THEME" : "GLOBAL"
  }

  function currentSectionLabel() {
    if (showingPending) return "Pending Changes"
    var item = _findNavItem(root.activeTab)
    return item ? item.fullTitle : "Settings"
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

  component FooterAction: Item {
    id: actRoot
    property string text: ""
    property string tooltipText: ""
    property color textColor: PanelStyle.mutedText
    property color hoverColor: PanelStyle.lightForeground
    property bool active: false
    property bool danger: false
    property bool fullCell: false
    property real padX: Style.space(14)
    signal clicked()

    readonly property bool hot: actMouse.containsMouse
    readonly property var _tooltipBorderSpec: Border.localOrSurfaceSpec(
      "tooltip", "border", ThemeStore.tooltip.border, ThemeStore.tooltip.border, Math.max(1, Style.normalBorderWidth)
    )
    implicitWidth: actLabel.implicitWidth + (padX * 2)
    implicitHeight: Style.space(34)

    Text {
      id: actLabel
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: actRoot.text
      color: !actRoot.enabled
        ? Qt.rgba(PanelStyle.mutedText.r, PanelStyle.mutedText.g, PanelStyle.mutedText.b, 0.42)
        : (actRoot.hot ? actRoot.hoverColor : actRoot.textColor)
      font.family: PanelStyle.fontFamily
      font.pixelSize: PanelStyle.captionSize
      font.bold: true
      font.letterSpacing: 1.1
    }

    ToolTip {
      visible: actMouse.containsMouse && actRoot.tooltipText !== ""
      text: actRoot.tooltipText
      delay: 420
      padding: 0
      background: BorderSurface {
        color: ThemeStore.tooltip.background
        borderSpec: actRoot._tooltipBorderSpec
        radius: 0
      }
      contentItem: Text {
        textFormat: Text.PlainText
        text: actRoot.tooltipText
        color: ThemeStore.tooltip.text
        font.family: PanelStyle.fontFamily
        font.pixelSize: Style.font.bodySmall
        leftPadding: Border.left(actRoot._tooltipBorderSpec) + Style.spacing.controlPaddingX
        rightPadding: Border.right(actRoot._tooltipBorderSpec) + Style.spacing.controlPaddingX
        topPadding: Border.top(actRoot._tooltipBorderSpec) + Style.spacing.controlPaddingY
        bottomPadding: Border.bottom(actRoot._tooltipBorderSpec) + Style.spacing.controlPaddingY
      }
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
    title: "HyprVibe Settings"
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
        readonly property color dividerColor: Qt.rgba(PanelStyle.mutedText.r, PanelStyle.mutedText.g, PanelStyle.mutedText.b, 0.34)
        readonly property int headerHeight: Style.space(46)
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
                  font.pixelSize: PanelStyle.subtitleSize
                  font.bold: true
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
                    font.pixelSize: PanelStyle.subtitleSize
                    font.bold: true
                    elide: Text.ElideRight
                  }

                  Text {
                    visible: !root.showingPending && SettingsService.activeSectionIsThemed
                    textFormat: Text.PlainText
                    text: SettingsService.targetScopeLabel(SettingsService.targetScope)
                    color: SettingsService.targetScope === SettingsService.allThemesToken
                      ? PanelStyle.accent
                      : PanelStyle.mutedText
                    font.family: PanelStyle.monoFontFamily
                    font.pixelSize: PanelStyle.captionSize
                  }

                  Text {
                    visible: !root.showingPending && SettingsService.sectionDraftDirty(root.activeTab)
                    textFormat: Text.PlainText
                    text: "UNSAVED"
                    color: PanelStyle.accent
                    font.family: PanelStyle.fontFamily
                    font.pixelSize: PanelStyle.captionSize
                    font.bold: true
                    font.letterSpacing: 0.9
                  }

                  PanelActionButton {
                    iconText: "󰅖"
                    tooltipText: "Close (Esc)"
                    foreground: PanelStyle.mutedText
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
                          foreground: PanelStyle.foreground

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
            Item {
              id: bodyPane
              Layout.fillWidth: true
              Layout.fillHeight: true

              ScrollView {
                id: scrollArea
                anchors.fill: parent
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
                  readonly property real topPad: (!root.showingPending && SettingsService.activeSectionIsThemed) ? 0 : Style.space(16)
                  width: scrollArea.width - (settingsScroll.visible ? settingsScroll.width + settingsScroll.edgeGap + Style.space(8) : 0)
                  implicitHeight: (currentLoader.item ? currentLoader.item.implicitHeight : 0) + topPad + Style.space(18)

                  Loader {
                    id: currentLoader
                    x: settingsCard.padX
                    y: sectionHost.topPad
                    width: Math.max(0, sectionHost.width - (settingsCard.padX * 2))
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
                danger: true
                fullCell: true
                textColor: PanelStyle.mutedText
                hoverColor: PanelStyle.urgent
                enabled: !SettingsService.applying
                onClicked: {
                  root.scopeMenuOpen = false
                  root.pendingScopePick = ""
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
                  active: SettingsService.hasPendingChanges
                  textColor: SettingsService.hasPendingChanges ? PanelStyle.accent : PanelStyle.mutedText
                  hoverColor: SettingsService.hasPendingChanges ? PanelStyle.accent : PanelStyle.lightForeground
                  onClicked: {
                    root.scopeMenuOpen = false
                    root.pendingScopePick = ""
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
                  readonly property bool isAll: SettingsService.targetScope === SettingsService.allThemesToken
                  Layout.fillHeight: true
                  text: !isThemed
                    ? "TARGET: GLOBAL"
                    : ((isAll ? "ALL THEMES" : SettingsService.targetScopeLabel(SettingsService.targetScope).toUpperCase())
                        + (root.scopeMenuOpen ? "  ▴" : "  ▾"))
                  tooltipText: !isThemed
                    ? "Global settings apply regardless of active theme"
                    : "Choose which theme receives changes (defaults to active theme, or pick All Themes)"
                  enabled: !SettingsService.applying && isThemed
                  active: isThemed && (root.scopeMenuOpen || isAll)
                  textColor: !isThemed
                    ? PanelStyle.mutedText
                    : (isAll || root.scopeMenuOpen ? PanelStyle.accent : PanelStyle.foreground)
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
                  tooltipText: SettingsService.activeSectionIsThemed && SettingsService.targetScope === SettingsService.allThemesToken
                    ? "Stage factory defaults for this section across all themes"
                    : "Restore this section to defaults"
                  danger: true
                  enabled: !SettingsService.applying
                  textColor: PanelStyle.mutedText
                  hoverColor: PanelStyle.urgent
                  onClicked: SettingsService.resetSectionDraftToDefaults(root.activeTab)
                }

                FooterAction {
                  id: saveSecBtn
                  visible: !root.showingPending
                  readonly property bool isDirty: SettingsService.sectionDraftDirty(root.activeTab)
                  Layout.fillHeight: true
                  text: "SAVE"
                  enabled: !SettingsService.applying && isDirty
                  active: enabled
                  textColor: enabled ? PanelStyle.accent : PanelStyle.mutedText
                  hoverColor: PanelStyle.accent
                  onClicked: SettingsService.saveSectionDraft(root.activeTab)
                }

                FooterAction {
                  id: discardAllBtn
                  visible: root.showingPending
                  Layout.fillHeight: true
                  text: "DISCARD ALL"
                  danger: true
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
                  active: enabled
                  textColor: enabled ? PanelStyle.accent : PanelStyle.mutedText
                  hoverColor: PanelStyle.accent
                  onClicked: SettingsService.applyPendingChanges()
                }
              }
            }
          }
        }

        // Floating Target Scope Popup (Split Ledger style, anchored flush above footer splitter)
        BorderSurface {
          id: scopeMenu
          visible: root.scopeMenuOpen && !root.showingPending && SettingsService.activeSectionIsThemed
          z: 30
          width: Math.max(Style.space(260), scopeBtn.implicitWidth + Style.space(24))
          implicitHeight: scopeCol.implicitHeight
          height: Math.min(settingsCard.height - settingsCard.footerHeight - Style.space(24), implicitHeight)
          x: Math.max(Style.space(8), Math.min(settingsCard.width - width - Style.space(8), settingsCard.width - width - Style.space(12)))
          y: Math.max(Style.space(8), settingsCard.height - settingsCard.footerHeight - height - Style.space(6))
          color: PanelStyle.darkBackground
          borderSpec: Border.panelsOrPopupSpec(PanelStyle.border, ThemeStore.popups.border, Math.max(1, Style.normalBorderWidth))
          radius: Style.innerRadius(PanelStyle.cornerRadius, 2)

          Column {
            id: scopeCol
            width: scopeMenu.width
            spacing: 0

            Item {
              width: parent.width
              height: Style.space(34)

              PanelSectionHeader {
                anchors.left: parent.left
                anchors.leftMargin: Style.space(14)
                anchors.verticalCenter: parent.verticalCenter
                topPad: 0
                bottomPad: 0
                text: "EDIT TARGET THEME"
                foreground: PanelStyle.foreground
              }

              Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: settingsCard.dividerThickness
                antialiasing: false
                color: settingsCard.dividerColor
              }
            }

            // Inline confirmation prompt when switching scope with unsaved edits
            Column {
              visible: root.pendingScopePick !== ""
              width: parent.width
              spacing: Style.space(10)
              topPadding: Style.space(10)
              bottomPadding: Style.space(10)
              leftPadding: Style.space(14)
              rightPadding: Style.space(14)

              Text {
                width: parent.width - Style.space(28)
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
                text: "Save edits for \"" + SettingsService.targetScopeLabel(SettingsService.targetScope)
                  + "\" before switching to \"" + SettingsService.targetScopeLabel(root.pendingScopePick) + "\"?"
                color: PanelStyle.accent
                font.family: PanelStyle.fontFamily
                font.pixelSize: PanelStyle.captionSize
              }

              Row {
                spacing: Style.space(14)

                FooterAction {
                  text: "SAVE & SWITCH"
                  padX: Style.space(6)
                  active: true
                  textColor: PanelStyle.accent
                  hoverColor: PanelStyle.accent
                  onClicked: root.confirmScopeSwitch(true)
                }

                FooterAction {
                  text: "DISCARD"
                  padX: Style.space(6)
                  danger: true
                  textColor: PanelStyle.mutedText
                  hoverColor: PanelStyle.urgent
                  onClicked: root.confirmScopeSwitch(false)
                }
              }
            }

            Repeater {
              model: root.pendingScopePick === "" ? root.scopeOptionsList() : []

              delegate: CursorSurface {
                id: scopeRow
                required property var modelData
                readonly property bool isChosen: modelData.value === SettingsService.targetScope

                width: scopeCol.width
                height: Style.space(34)
                current: isChosen
                hasCursor: scopeRowMouse.containsMouse
                pressed: scopeRowMouse.pressed
                accent: PanelStyle.accent
                foreground: PanelStyle.foreground

                RowLayout {
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(14)
                  anchors.rightMargin: Style.space(14)
                  spacing: Style.space(8)

                  Text {
                    textFormat: Text.PlainText
                    text: scopeRow.modelData.isAll ? "󰕮" : ""
                    color: scopeRow.isChosen ? PanelStyle.accent : PanelStyle.mutedText
                    font.family: PanelStyle.iconFontFamily
                    font.pixelSize: PanelStyle.smallSize
                    Layout.alignment: Qt.AlignVCenter
                  }

                  Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: scopeRow.modelData.label
                    color: scopeRow.isChosen
                      ? PanelStyle.lightForeground
                      : (scopeRow.modelData.isAll ? PanelStyle.accent : PanelStyle.mutedText)
                    font.family: PanelStyle.fontFamily
                    font.pixelSize: PanelStyle.captionSize
                    font.bold: scopeRow.isChosen
                    elide: Text.ElideRight
                    Layout.alignment: Qt.AlignVCenter
                  }
                }

                MouseArea {
                  id: scopeRowMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.requestScopeChange(scopeRow.modelData.value)
                }
              }
            }
          }
        }
      }
    }
  }
}

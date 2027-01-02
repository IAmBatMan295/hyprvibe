import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import HyprVibeLauncher
import qs.Backend.Config
import qs.Frontend.Styles
import qs.Frontend.Ui

// Unified, modular capability-driven launcher card (sleek 1px border, full-screen scrim in LauncherHost):
//   - Search mode (showSearch: true): split header (search glyph + input + count), NO footer
//     (except font/icon previews), straight-line uniform rowHeight rows (zero clipping!),
//     fluid hover/selection icon & text grow animation inside the fixed slot, natural scrolling
//     + top-snap when actively typing a query, dynamic theme colors (colFg / colMuted / colAccent).
//   - Fixed-list mode (showSearch: false): clean centered Minimal Ledger (bold centered title,
//     NO header right icon, NO footer, centered item labels only, hairline dividers, identical
//     edge-to-edge highlight band with NO left vertical accent bar).
//   - Hard stop at top and bottom (no wrap, no jump-to-top, no bounce).
BorderSurface {
  id: root

  required property var model
  property var palette: LauncherStyle.palette
  // Optional resolved preset config from LauncherStyle.resolve(); individual properties remain directly overridable.
  property var config: null

  property real uiScale: root.config && root.config.uiScale !== undefined ? root.config.uiScale : 1.0
  property string fontFamily: root.config && root.config.fontFamily ? root.config.fontFamily : "JetBrainsMono Nerd Font"
  property string headingFontFamily: root.config && root.config.headingFontFamily ? root.config.headingFontFamily : fontFamily
  property string monoFontFamily: root.config && root.config.monoFontFamily ? root.config.monoFontFamily : fontFamily
  property string iconFontFamily: root.config && root.config.iconFontFamily ? root.config.iconFontFamily : fontFamily
  property bool renderItemFontPreview: root.config ? !!root.config.renderItemFontPreview : false
  property bool renderItemIconPreview: root.config ? !!root.config.renderItemIconPreview : false
  property bool renderItemCursorPreview: root.config ? !!root.config.renderItemCursorPreview : false
  property int fontBaseSize: root.config && root.config.fontSize !== undefined ? root.config.fontSize : 14
  property int headingFontSize: root.config && root.config.headingFontSize !== undefined ? root.config.headingFontSize : fontBaseSize + 4
  property int monoFontSize: root.config && root.config.monoFontSize !== undefined ? root.config.monoFontSize : fontBaseSize
  property int borderWidth: root.config && root.config.borderWidth !== undefined ? root.config.borderWidth : 1
  property int borderRadius: root.config && root.config.borderRadius !== undefined ? root.config.borderRadius : 0
  property int animationDurationMs: root.config && root.config.animMs !== undefined ? root.config.animMs : 110

  // Toggleable modular layout flags
  property string presetName: root.config && root.config.presetName ? root.config.presetName : "drun"
  property bool showSearch: root.config && root.config.showSearch !== undefined ? !!root.config.showSearch : true
  property bool showHeader: true
  property bool showNumbers: root.config && root.config.showNumbers !== undefined ? !!root.config.showNumbers : true
  property bool showIcons: root.config && root.config.showIcons !== undefined ? !!root.config.showIcons : true
  property bool showSubtext: root.config && root.config.showSubtext !== undefined ? !!root.config.showSubtext : true
  property bool showPrompt: root.config && root.config.showPrompt !== undefined ? !!root.config.showPrompt : true
  property bool centerText: root.config ? !!root.config.centerText : false
  property bool allowCustomInput: root.config ? !!root.config.allowCustomInput : false
  property bool onlyMatch: root.config ? !!root.config.onlyMatch : false
  property bool dynamicHeight: root.config ? !!root.config.dynamicHeight : false
  property bool showFooter: root.config && root.config.showFooter !== undefined ? !!root.config.showFooter : true
  property string tabBarPosition: root.config && root.config.tabBarPosition ? root.config.tabBarPosition : "none"
  property var tabs: []
  property string activeTabId: ""
  property string resultFormat: root.config && root.config.resultFormat ? root.config.resultFormat : "s"
  property string keyBinds: root.config && root.config.keyBinds ? root.config.keyBinds : ""

  property string promptText: root.config && root.config.prompt !== undefined ? root.config.prompt : ""
  property string placeholderText: root.config && root.config.placeholder !== undefined ? root.config.placeholder : "Type to filter..."
  property string emptyIcon: root.config && root.config.emptyIcon ? root.config.emptyIcon : "󰍉"
  property string emptyTitle: root.config && root.config.emptyTitle ? root.config.emptyTitle : "No items"
  property int cardWidth: root.config && root.config.width !== undefined ? root.config.width : 520
  property int visibleLines: root.config && root.config.lines !== undefined ? root.config.lines : 7
  property int rowHeight: root.config && root.config.rowHeight !== undefined ? root.config.rowHeight : 48
  property int initialRow: 0
  property bool benchAutoAck: root.config ? !!root.config.benchAutoAck : false
  property int selectedRow: 0
  property real _hoverAnchorX: -1
  property real _hoverAnchorY: -1
  property bool _hoverMoved: false
  property bool _animatingScroll: false

  signal accepted(string actionValue, string label, int rowIndex)
  signal cancelled()
  signal clearRequested()
  signal actionTriggered(int exitCode, string actionValue)
  signal tabSelected(string tabId)
  signal viewReadyForBench()

  readonly property color colBg: palette.background
  readonly property color colDark: palette.dark_background
  readonly property color colLightBg: palette.lighter_background
  readonly property color colAccent: palette.accent
  readonly property color colSelection: palette.selection
  readonly property color colMuted: palette.muted
  readonly property color colDivider: palette.divider !== undefined ? palette.divider : Qt.rgba(colMuted.r, colMuted.g, colMuted.b, 0.34)
  readonly property color colTitle: palette.light_foreground !== undefined ? palette.light_foreground : palette.foreground
  readonly property color colFg: palette.foreground
  readonly property color colRed: palette.red
  readonly property color colYellow: palette.yellow

  readonly property bool isFixedList: !root.showSearch
  readonly property bool hasQuery: root.model.query.trim().length > 0

  function uiPx(v) { return Math.max(1, Math.round(Number(v) * root.uiScale)) }

  readonly property int listPadX: root.uiPx(18)
  readonly property int listPadY: root.isFixedList ? 0 : root.uiPx(8)
  readonly property int highlightPadX: root.isFixedList ? 0 : root.uiPx(8)
  readonly property bool hasHeader: root.showHeader && (root.showSearch || (root.showPrompt && root.promptText.length > 0))
  readonly property int headerH: root.hasHeader ? Math.max(root.uiPx(50), (root.isFixedList ? root.headingFontSize : root.fontBaseSize) + root.uiPx(32)) : 0
  readonly property int rowSlots: root.dynamicHeight
    ? Math.max(1, Math.min(root.visibleLines, Math.max(1, root.model.count)))
    : Math.max(1, root.visibleLines)
  // Exact multiple of uniform rowHeight inside listPadY top/bottom padding => ZERO clipping!
  readonly property int viewportH: (root.rowSlots * root.rowHeight) + (root.listPadY * 2)

  property int _modelRev: 0

  readonly property string rawPreviewAction: {
    if ((!root.renderItemFontPreview && !root.renderItemIconPreview && !root.renderItemCursorPreview) || root.model.count <= 0) return ""
    void root._modelRev
    void root.model.count
    void root.model.totalCount
    void root.model.query
    void root.model.categoryFilter
    const idx = (root.selectedRow >= 0 && root.selectedRow < root.model.count) ? root.selectedRow : 0
    return String(root.model.actionAt(idx) || "").trim()
  }
  property string focusedPreviewAction: ""

  function _flushPreviewAction(): void {
    previewDebounceTimer.stop()
    root.focusedPreviewAction = root.rawPreviewAction
  }

  onRawPreviewActionChanged: {
    if (root.rawPreviewAction === "" || root.focusedPreviewAction === "") {
      root._flushPreviewAction()
    } else {
      previewDebounceTimer.restart()
    }
  }
  onRenderItemFontPreviewChanged: root._flushPreviewAction()
  onRenderItemIconPreviewChanged: root._flushPreviewAction()
  onRenderItemCursorPreviewChanged: root._flushPreviewAction()

  Timer {
    id: previewDebounceTimer
    interval: 45
    repeat: false
    onTriggered: root.focusedPreviewAction = root.rawPreviewAction
  }
  readonly property string focusedPreviewFamily: root.renderItemFontPreview ? root.focusedPreviewAction : ""
  readonly property string focusedPreviewIconPack: root.renderItemIconPreview ? root.focusedPreviewAction : ""
  readonly property string focusedPreviewCursorTheme: root.renderItemCursorPreview ? root.focusedPreviewAction : ""
  readonly property bool hasGridPreview: root.renderItemIconPreview || root.renderItemCursorPreview
  readonly property var gridPreviewItems: root.renderItemCursorPreview && root.focusedPreviewCursorTheme.length > 0
    ? SystemCore.resolveCursorThemePreview(root.focusedPreviewCursorTheme)
    : (root.renderItemIconPreview && root.focusedPreviewIconPack.length > 0
      ? SystemCore.resolveIconPackPreview(root.focusedPreviewIconPack)
      : [])
  readonly property bool hasFooterPreviewCard: root.renderItemFontPreview || root.hasGridPreview
  readonly property int staticFontPreviewHeight: Math.max(root.uiPx(156), Math.round(root.fontBaseSize * 9.5 + root.uiPx(28)))
  readonly property int staticIconPreviewHeight: Math.max(root.uiPx(186), Math.round(root.uiPx(156) + root.fontBaseSize * 3))
  readonly property int footerContentHeight: root.hasGridPreview
    ? root.staticIconPreviewHeight
    : (root.renderItemFontPreview ? root.staticFontPreviewHeight : root.uiPx(18))
  readonly property int dividerHeight: 1
  readonly property bool hasTabBar: root.tabBarPosition !== "none" && root.tabs && root.tabs.length > 0
  readonly property bool hasHeaderTabBar: root.hasTabBar && root.tabBarPosition === "header"
  readonly property bool hasFooterTabBar: root.hasTabBar && root.tabBarPosition === "footer"
  readonly property int tabBarHeight: root.uiPx(36)
  readonly property int tabBarAreaHeight: root.hasTabBar ? (root.dividerHeight + root.tabBarHeight) : 0
  readonly property int footerAreaHeight: (root.showFooter
    ? (root.dividerHeight + root.footerContentHeight + root.uiPx(20))
    : 0) + (root.hasFooterTabBar ? root.tabBarAreaHeight : 0)

  component HorizontalDivider: Rectangle {
    property bool shown: true
    property color lineColor: root.colDivider
    visible: shown
    Layout.fillWidth: true
    Layout.preferredHeight: shown ? root.dividerHeight : 0
    antialiasing: false
    color: lineColor
  }

  component LauncherHeader: Item {
    visible: root.hasHeader
    Layout.fillWidth: true
    Layout.preferredHeight: root.hasHeader ? root.headerH : 0

    // Fixed-list header: centered bold title in dynamic theme foreground (no right-side icon!)
    Text {
      visible: root.isFixedList && root.showPrompt && root.promptText.length > 0
      anchors.centerIn: parent
      width: parent.width - (root.listPadX * 2)
      horizontalAlignment: Text.AlignHCenter
      text: root.promptText
      textFormat: Text.PlainText
      color: root.colTitle
      font.family: root.headingFontFamily
      font.pixelSize: root.headingFontSize
      font.weight: Style.font.headingWeight > 0 ? Style.font.headingWeight : Font.Bold
      elide: Text.ElideRight
    }

    // Search header: search glyph + input + selected/total
    RowLayout {
      visible: !root.isFixedList
      anchors.fill: parent
      anchors.leftMargin: root.listPadX
      anchors.rightMargin: root.listPadX
      spacing: root.uiPx(12)

      Text {
        visible: root.showSearch
        Layout.alignment: Qt.AlignVCenter
        text: "\uf002"
        textFormat: Text.PlainText
        color: root.colAccent
        font.family: root.iconFontFamily
        font.pixelSize: Math.max(14, root.fontBaseSize + 2)
      }

      TextInput {
        id: searchInputInner
        objectName: "searchInput"
        visible: root.showSearch
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignVCenter
        color: root.colFg
        selectionColor: root.colSelection
        selectedTextColor: root.colFg
        font.family: root.fontFamily
        font.pixelSize: Math.max(14, root.fontBaseSize + 1)
        rightPadding: 12
        clip: true
        verticalAlignment: TextInput.AlignVCenter

        onTextChanged: root.model.query = text
        Keys.priority: Keys.BeforeItem
        Keys.onPressed: event => root.handleKey(event)

        Text {
          anchors.fill: parent
          verticalAlignment: TextInput.AlignVCenter
          text: root.placeholderText
          textFormat: Text.PlainText
          color: root.colMuted
          font: searchInputInner.font
          visible: searchInputInner.text.length === 0
          opacity: searchInputInner.activeFocus ? 0.65 : 0.90
        }
      }

      Text {
        visible: root.showSearch
        Layout.alignment: Qt.AlignVCenter
        text: (root.model.count > 0 && root.selectedRow >= 0 ? (root.selectedRow + 1) : 0) + "/" + root.model.count
        textFormat: Text.PlainText
        color: root.colMuted
        font.family: root.monoFontFamily
        font.pixelSize: Math.max(10, root.monoFontSize - 2)
      }
    }

    property alias inputItem: searchInputInner
  }

  component LauncherTabBar: Item {
    property bool shown: false
    visible: shown
    Layout.fillWidth: true
    Layout.preferredHeight: shown ? root.tabBarHeight : 0

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: root.listPadX
      anchors.rightMargin: root.listPadX
      spacing: root.uiPx(6)

      Row {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignVCenter
        clip: true
        spacing: root.uiPx(6)

        Repeater {
          model: root.tabs || []
          delegate: Rectangle {
            required property var modelData
            readonly property bool isTabActive: String(modelData.id) === root.activeTabId
            height: root.uiPx(24)
            width: tabLbl.implicitWidth + root.uiPx(18)
            radius: Math.min(Style.innerRadius(root.borderRadius, root.borderWidth), Math.floor(height / 2))
            color: isTabActive
              ? Qt.rgba(root.colAccent.r, root.colAccent.g, root.colAccent.b, 0.22)
              : Qt.rgba(root.colFg.r, root.colFg.g, root.colFg.b, 0.04)
            border.width: 1
            border.color: isTabActive
              ? Qt.rgba(root.colAccent.r, root.colAccent.g, root.colAccent.b, 0.78)
              : Qt.rgba(root.colMuted.r, root.colMuted.g, root.colMuted.b, 0.28)
            antialiasing: true

            Text {
              id: tabLbl
              anchors.centerIn: parent
              text: String(modelData.label || modelData.id)
              textFormat: Text.PlainText
              color: isTabActive ? root.colFg : root.colMuted
              font.family: root.monoFontFamily
              font.pixelSize: Math.max(9, root.monoFontSize - 3)
              font.bold: isTabActive
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                root.tabSelected(String(modelData.id))
                root.focusDefault()
              }
            }
          }
        }
      }

      Text {
        visible: root.tabs && root.tabs.length > 1
        Layout.alignment: Qt.AlignVCenter
        text: "TAB"
        textFormat: Text.PlainText
        color: root.colMuted
        opacity: 0.75
        font.family: root.monoFontFamily
        font.pixelSize: Math.max(8, root.monoFontSize - 4)
        font.bold: true
      }
    }
  }

  component LauncherFooter: Item {
    visible: root.showFooter
    Layout.fillWidth: true
    Layout.preferredHeight: root.showFooter
      ? (root.footerContentHeight + root.uiPx(20))
      : 0

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: root.listPadX
      anchors.rightMargin: root.listPadX
      visible: !root.hasFooterPreviewCard
      spacing: 8
      Text {
        text: root.presetName.toUpperCase() + "  " + root.model.count + "/" + root.model.totalCount
        textFormat: Text.PlainText
        color: root.colMuted
        font.family: root.monoFontFamily
        font.pixelSize: Math.max(9, root.monoFontSize - 3)
      }
    }

    BorderSurface {
      id: previewFrame
      anchors.fill: parent
      anchors.leftMargin: root.uiPx(12)
      anchors.rightMargin: root.uiPx(12)
      anchors.topMargin: root.uiPx(10)
      anchors.bottomMargin: root.uiPx(10)
      visible: root.hasFooterPreviewCard
      radius: Style.innerRadius(root.borderRadius, root.borderWidth)
      color: root.colDark
      borderSpec: Border.flat(Qt.rgba(root.colAccent.r, root.colAccent.g, root.colAccent.b, 0.38), 1)

      Column {
        id: previewCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: root.uiPx(10)
        anchors.leftMargin: root.uiPx(12)
        anchors.rightMargin: root.uiPx(12)
        spacing: root.uiPx(root.hasGridPreview ? 8 : 4)

        RowLayout {
          width: parent.width
          spacing: 8
          Text {
            Layout.fillWidth: true
            text: root.renderItemCursorPreview
              ? ("PREVIEW  ·  " + (root.focusedPreviewCursorTheme.length > 0 ? root.focusedPreviewCursorTheme : "None"))
              : (root.renderItemIconPreview
                ? ("PREVIEW  ·  " + (root.focusedPreviewIconPack.length > 0 ? root.focusedPreviewIconPack : "None"))
                : ("PREVIEW  ·  " + (root.focusedPreviewFamily.length > 0 ? root.focusedPreviewFamily : "None")))
            textFormat: Text.PlainText
            color: root.colAccent
            elide: Text.ElideRight
            font.family: root.monoFontFamily
            font.pixelSize: Math.max(9, root.monoFontSize - 3)
            font.bold: true
          }
          Text {
            text: root.presetName.toUpperCase() + "  " + root.model.count + "/" + root.model.totalCount
            textFormat: Text.PlainText
            color: root.colMuted
            font.family: root.monoFontFamily
            font.pixelSize: Math.max(9, root.monoFontSize - 3)
          }
        }

        Repeater {
          model: root.renderItemFontPreview ? [
            { txt: "THE QUICK BROWN FOX JUMPS OVER THE LAZY DOG", tint: root.colFg },
            { txt: "the quick brown fox jumps over the lazy dog", tint: root.colFg },
            { txt: "0123456789", tint: root.colFg },
            { txt: "~!@#$%^&*()-_=+[]{};:'\",.<>/?\\|", tint: root.colMuted }
          ] : []
          delegate: Text {
            required property var modelData
            width: Math.max(200, root.cardWidth - root.uiPx(56))
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: modelData.txt
            color: modelData.tint
            font.family: root.focusedPreviewFamily || root.fontFamily
            font.pixelSize: root.fontBaseSize
          }
        }

        Grid {
          visible: root.hasGridPreview
          width: parent.width
          columns: 6
          columnSpacing: root.uiPx(8)
          rowSpacing: root.uiPx(8)
          Repeater {
            model: root.gridPreviewItems
            delegate: BorderSurface {
              id: previewTile
              required property var modelData
              readonly property int tileW: Math.max(root.uiPx(72), Math.floor((previewCol.width - (5 * root.uiPx(8))) / 6))
              readonly property string rawPath: (modelData.path && String(modelData.path).length > 0) ? String(modelData.path) : ""
              width: tileW
              height: root.uiPx(54) + Math.max(8, root.fontBaseSize - 3)
              radius: Style.innerRadius(root.borderRadius, root.borderWidth + 2)
              color: Qt.rgba(root.colBg.r, root.colBg.g, root.colBg.b, 0.55)
              borderSpec: Border.flat(
                modelData.fromPack
                  ? Qt.rgba(root.colAccent.r, root.colAccent.g, root.colAccent.b, 0.35)
                  : Qt.rgba(root.colMuted.r, root.colMuted.g, root.colMuted.b, 0.22),
                1
              )
              Column {
                anchors.centerIn: parent
                width: parent.width - root.uiPx(8)
                spacing: root.uiPx(4)
                Item {
                  anchors.horizontalCenter: parent.horizontalCenter
                  width: root.uiPx(30); height: root.uiPx(30)
                  Image {
                    anchors.fill: parent
                    visible: previewTile.rawPath.length > 0
                    asynchronous: true; cache: false; smooth: true; fillMode: Image.PreserveAspectFit
                    sourceSize.width: root.uiPx(30); sourceSize.height: root.uiPx(30)
                    source: {
                      var p = previewTile.rawPath
                      if (p.length === 0) return ""
                      return p.indexOf("data:") === 0 ? p : ("file://" + p)
                    }
                  }
                  Text {
                    anchors.centerIn: parent
                    visible: previewTile.rawPath.length === 0
                    text: root.renderItemCursorPreview ? "" : "󰀻"; textFormat: Text.PlainText; color: root.colMuted
                    font.family: root.iconFontFamily; font.pixelSize: root.uiPx(18)
                  }
                }
                Text {
                  width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                  text: modelData.label || ""; textFormat: Text.PlainText
                  color: modelData.fromPack ? root.colFg : root.colMuted
                  font.family: root.monoFontFamily; font.pixelSize: Math.max(8, root.monoFontSize - 4)
                }
              }
            }
          }
        }
      }
    }
  }

  width: root.cardWidth
  height: (root.borderWidth * 2)
          + (root.hasHeader ? (root.headerH + root.dividerHeight) : 0)
          + (root.hasHeaderTabBar ? root.tabBarAreaHeight : 0)
          + root.viewportH
          + root.footerAreaHeight
  radius: root.borderRadius
  color: root.colBg
  borderSpec: Border.flat(root.colAccent, root.borderWidth)
  focus: true
  transformOrigin: Item.Center

  NumberAnimation {
    id: smoothScrollAnim
    target: listView
    property: "contentY"
    duration: 150
    easing.type: Easing.OutCubic
    onRunningChanged: {
      root._animatingScroll = running
      if (!running && scroller) scroller.sync()
    }
  }

  function animateListTo(targetY: real, instant: bool): void {
    const minY = listView.originY
    const maxY = listView.originY + listView.maxScrollY
    const clamped = Math.max(minY, Math.min(maxY, targetY))
    if (instant) {
      smoothScrollAnim.stop()
      listView.contentY = clamped
      if (scroller) scroller.sync()
      return
    }
    if (Math.abs(listView.contentY - clamped) < 0.5) return
    smoothScrollAnim.stop()
    smoothScrollAnim.from = listView.contentY
    smoothScrollAnim.to = clamped
    smoothScrollAnim.start()
  }

  // Exact zero-clip visibility guarantee: uniform rowHeight means rowTop/rowBot are exact.
  function ensureRowVisible(rowIdx: int, instant: bool): void {
    if (listView.maxScrollY <= 0) return
    const rowTop = listView.originY + rowIdx * root.rowHeight
    const rowBot = rowTop + root.rowHeight
    const viewTop = listView.contentY
    const viewBot = viewTop + listView.height
    if (rowTop < viewTop) {
      root.animateListTo(rowTop, instant)
    } else if (rowBot > viewBot) {
      root.animateListTo(rowBot - listView.height, instant)
    }
  }

  function matchCustomBind(key, ctrl, shift, alt): int {
    if (!root.keyBinds || root.keyBinds.length === 0) return -1
    var specs = root.keyBinds.split(",")
    for (var i = 0; i < specs.length; ++i) {
      var parts = specs[i].trim().split(":")
      if (parts.length !== 2) continue
      var combo = parts[0].trim().toLowerCase()
      var code = parseInt(parts[1].trim(), 10)
      if (!isFinite(code) || code <= 0) continue
      var tokens = combo.split("+")
      var wantCtrl = false, wantShift = false, wantAlt = false, keyTok = ""
      for (var t = 0; t < tokens.length; ++t) {
        var tok = tokens[t].trim()
        if (tok === "ctrl" || tok === "control") wantCtrl = true
        else if (tok === "shift") wantShift = true
        else if (tok === "alt") wantAlt = true
        else keyTok = tok
      }
      if (wantCtrl !== ctrl || wantShift !== shift || wantAlt !== alt) continue
      if (keyTok === "return" || keyTok === "enter") {
        if (key === Qt.Key_Return || key === Qt.Key_Enter) return code
      } else if (keyTok === "delete" || keyTok === "del") {
        if (key === Qt.Key_Delete) return code
      } else if (keyTok === "backspace") {
        if (key === Qt.Key_Backspace) return code
      } else if (keyTok.length === 1) {
        if (key === keyTok.toUpperCase().charCodeAt(0)) return code
      }
    }
    return -1
  }

  function focusDefault(): void {
    if (root.showSearch) {
      headerComp.inputItem.focus = true
      headerComp.inputItem.forceActiveFocus()
    } else {
      listView.focus = true
      listView.forceActiveFocus()
    }
  }

  function disarmHover(): void {
    root._hoverMoved = false
    root._hoverAnchorX = listHover.point.scenePosition.x
    root._hoverAnchorY = listHover.point.scenePosition.y
  }

  // Strict hard stop at top (0) and bottom (n - 1): no wrap, no jump, no bounce.
  function moveSelection(delta: int): void {
    root.disarmHover()
    const n = root.model.count
    if (n <= 0) return
    const next = Math.max(0, Math.min(n - 1, root.selectedRow + delta))
    if (next === root.selectedRow) return
    root.selectedRow = next
    root.ensureRowVisible(next, false)
  }

  function triggerRow(row: int): void {
    if (row >= 0 && row < root.model.count) {
      const info = root.model.rowAt(row)
      const formatted = root.model.formatSelection(row, root.resultFormat)
      root.accepted(formatted, info.label, row)
      return
    }
    if (!root.onlyMatch && root.allowCustomInput && root.showSearch && headerComp.inputItem.text.length > 0) {
      root.accepted(headerComp.inputItem.text, headerComp.inputItem.text, -1)
    }
  }

  function handleKey(event): void {
    const k = event.key
    const ctrl = (event.modifiers & Qt.ControlModifier) !== 0
    const shift = (event.modifiers & Qt.ShiftModifier) !== 0
    const alt = (event.modifiers & Qt.AltModifier) !== 0

    const customCode = root.matchCustomBind(k, ctrl, shift, alt)
    if (customCode > 0) {
      event.accepted = true
      const selVal = (root.selectedRow >= 0 && root.selectedRow < root.model.count)
        ? root.model.formatSelection(root.selectedRow, root.resultFormat)
        : ""
      root.actionTriggered(customCode, selVal)
      return
    }

    if (k === Qt.Key_Escape || (ctrl && k === Qt.Key_G)) {
      event.accepted = true
      root.cancelled()
    } else if (ctrl && k === Qt.Key_C && root.presetName === "clipboard") {
      event.accepted = true
      root.clearRequested()
    } else if (k === Qt.Key_Return || k === Qt.Key_Enter) {
      event.accepted = true
      if (shift && !root.onlyMatch && root.showSearch && headerComp.inputItem.text.length > 0) {
        root.accepted(headerComp.inputItem.text, headerComp.inputItem.text, -1)
      } else {
        root.triggerRow(root.selectedRow)
      }
    } else if ((k === Qt.Key_Tab || k === Qt.Key_Backtab) && root.tabs && root.tabs.length > 1) {
      event.accepted = true
      const dir = (k === Qt.Key_Backtab || shift) ? -1 : 1
      let curIdx = 0
      for (let ti = 0; ti < root.tabs.length; ++ti) {
        if (String(root.tabs[ti].id) === root.activeTabId) { curIdx = ti; break }
      }
      const nextIdx = (curIdx + dir + root.tabs.length) % root.tabs.length
      root.tabSelected(String(root.tabs[nextIdx].id))
    } else if (k === Qt.Key_Tab && root.showSearch && root.selectedRow >= 0) {
      event.accepted = true
      const lbl = root.model.labelAt(root.selectedRow)
      if (lbl.length > 0) {
        headerComp.inputItem.text = lbl
        headerComp.inputItem.cursorPosition = lbl.length
      }
    } else if (k === Qt.Key_Down || (ctrl && (k === Qt.Key_N || k === Qt.Key_J)) || (root.isFixedList && !ctrl && !shift && !alt && k === Qt.Key_J)) {
      event.accepted = true
      root.moveSelection(1)
    } else if (k === Qt.Key_Up || (ctrl && (k === Qt.Key_P || k === Qt.Key_K)) || (root.isFixedList && !ctrl && !shift && !alt && k === Qt.Key_K)) {
      event.accepted = true
      root.moveSelection(-1)
    } else if (k === Qt.Key_PageDown) {
      event.accepted = true
      root.moveSelection(Math.max(1, root.visibleLines - 1))
    } else if (k === Qt.Key_PageUp) {
      event.accepted = true
      root.moveSelection(-Math.max(1, root.visibleLines - 1))
    } else if (k === Qt.Key_Home && (!root.showSearch || ctrl)) {
      event.accepted = true
      if (root.selectedRow !== 0) {
        root.selectedRow = 0
        root.animateListTo(listView.originY, false)
      }
    } else if (k === Qt.Key_End && (!root.showSearch || ctrl)) {
      event.accepted = true
      if (root.model.count > 0 && root.selectedRow !== root.model.count - 1) {
        root.selectedRow = root.model.count - 1
        root.ensureRowVisible(root.selectedRow, false)
      }
    } else if (alt && root.showNumbers && k >= Qt.Key_1 && k <= Qt.Key_9) {
      event.accepted = true
      const idx = k - Qt.Key_1
      if (idx < root.model.count) root.triggerRow(idx)
    }
  }

  function prepareOpen(): void {
    const startIdx = root.model.count > 0 ? Math.max(0, Math.min(root.initialRow, root.model.count - 1)) : -1
    root.disarmHover()
    root.selectedRow = startIdx
    root._flushPreviewAction()
    if (startIdx > 0) root.ensureRowVisible(startIdx, true)
    else root.animateListTo(listView.originY, true)
    if (root.model.query !== headerComp.inputItem.text) headerComp.inputItem.text = root.model.query
    root.focusDefault()
    if (root.benchAutoAck) Qt.callLater(root.viewReadyForBench)
  }

  Component.onCompleted: root.prepareOpen()

  Connections {
    target: root.model
    function onModelReset(): void {
      root._modelRev += 1
      root.disarmHover()
      if (root.model.count <= 0) {
        root.selectedRow = -1
      } else if (root.model.query.length > 0) {
        root.selectedRow = 0
        root.animateListTo(listView.originY, true)
      } else {
        root.selectedRow = Math.max(0, Math.min(root.initialRow, root.model.count - 1))
        root.ensureRowVisible(root.selectedRow, true)
      }
    }
  }

  Keys.onPressed: event => root.handleKey(event)

  ColumnLayout {
    id: rootColumn
    anchors.fill: parent
    anchors.margins: root.borderWidth
    spacing: 0

    LauncherHeader { id: headerComp }

    HorizontalDivider {
      shown: root.hasHeader
      lineColor: (root.isFixedList && root.selectedRow === 0)
        ? Qt.rgba(root.colAccent.r, root.colAccent.g, root.colAccent.b, 0.68)
        : root.colDivider
    }

    LauncherTabBar { shown: root.hasHeaderTabBar }
    HorizontalDivider { shown: root.hasHeaderTabBar }

    Item {
      id: listBox
      Layout.fillWidth: true
      Layout.fillHeight: true

      ListView {
        id: listView
        readonly property real totalContentH: root.model.count * root.rowHeight
        readonly property real maxScrollY: Math.max(0, totalContentH - height)
        readonly property bool hasScroll: totalContentH > height
        readonly property real scrollGap: root.uiPx(6)
        // Margin inside listView so rows/highlight clear the scrollbar with zero binding loop
        readonly property real scrollRailW: hasScroll
          ? (launcherScroll.width + scrollGap)
          : 0

        anchors.fill: parent
        anchors.topMargin: root.listPadY
        anchors.bottomMargin: root.listPadY
        anchors.rightMargin: hasScroll ? scrollGap : 0
        clip: true
        interactive: false
        focus: !root.showSearch
        reuseItems: true
        cacheBuffer: root.rowHeight * 2
        boundsBehavior: Flickable.StopAtBounds
        currentIndex: -1
        highlightFollowsCurrentItem: false
        model: root.model
        Keys.onPressed: event => root.handleKey(event)

        ScrollBar.vertical: PanelScrollBar {
          id: launcherScroll
          edgeGap: 0
          verticalGap: 0
          policy: listView.hasScroll ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
        }

        delegate: (root.isFixedList && root.centerText) ? fixedRowComp : searchRowComp

        Component {
          id: fixedRowComp
          Item {
            id: rowDelegate
            required property int index
            required property string label
            required property bool isActive

            readonly property bool isCurrent: rowDelegate.index === root.selectedRow

            width: listView.width
            height: root.rowHeight

            Item {
              visible: rowDelegate.isCurrent
              anchors.fill: parent
              z: -1

              Rectangle {
                anchors.fill: parent
                color: Qt.rgba(root.colAccent.r, root.colAccent.g, root.colAccent.b, 0.16)
              }
              Rectangle {
                // Skip on row 0 so it never doubles up with the header splitter
                visible: rowDelegate.index > 0
                anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                height: 1; antialiasing: false
                color: Qt.rgba(root.colAccent.r, root.colAccent.g, root.colAccent.b, 0.68)
              }
              Rectangle {
                // Skip on the last row so it never doubles up with the outer card border
                visible: rowDelegate.index < root.model.count - 1
                anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                height: 1; antialiasing: false
                color: Qt.rgba(root.colAccent.r, root.colAccent.g, root.colAccent.b, 0.68)
              }
            }

            // Fixed-list row splitter matching the header splitter's exact thickness & divider color
            Rectangle {
              visible: !rowDelegate.isCurrent
                       && (rowDelegate.index + 1 !== root.selectedRow)
                       && rowDelegate.index < root.model.count - 1
              anchors.bottom: parent.bottom
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.rightMargin: listView.scrollRailW
              height: root.dividerHeight
              antialiasing: false
              color: root.colDivider
            }

            // Fixed-list centered layout (GPU scale transform avoids font.pixelSize flicker)
            Text {
              anchors.verticalCenter: parent.verticalCenter
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.leftMargin: root.listPadX
              anchors.rightMargin: root.listPadX + listView.scrollRailW
              horizontalAlignment: Text.AlignHCenter
              elide: Text.ElideRight
              text: rowDelegate.label
              textFormat: Text.PlainText
              renderType: Text.QtRendering
              color: (rowDelegate.isCurrent || rowDelegate.isActive) ? root.colTitle : root.colMuted
              font.family: root.fontFamily
              font.pixelSize: Math.max(13, root.fontBaseSize + 2)
              font.bold: rowDelegate.isCurrent || rowDelegate.isActive
              transformOrigin: Item.Center
              scale: rowDelegate.isCurrent ? 1.0 : (root.fontBaseSize / Math.max(13, root.fontBaseSize + 2))
              Behavior on scale { NumberAnimation { duration: 135; easing.type: Easing.OutCubic } }
            }

            MouseArea {
              anchors.fill: parent
              onClicked: root.triggerRow(rowDelegate.index)
            }
          }
        }

        Component {
          id: searchRowComp
          Item {
            id: rowDelegate
            required property int index
            required property var model
            required property string label
            required property string subtext
            required property string icon
            required property string actionValue
            required property bool isActive
            required property int rowNumber

            readonly property bool isCurrent: rowDelegate.index === root.selectedRow

            width: listView.width
            height: root.rowHeight

            // Highlight band: full 4-sided crisp rectangle with left/right padding on search menus
            // (no overlap with scrollbar, no vertical splitter, radius 0).
            Rectangle {
              visible: rowDelegate.isCurrent
              anchors.fill: parent
              anchors.leftMargin: root.highlightPadX
              anchors.rightMargin: listView.hasScroll ? listView.scrollRailW : root.highlightPadX
              z: -1
              color: Qt.rgba(root.colAccent.r, root.colAccent.g, root.colAccent.b, 0.16)
              border.width: 1
              border.color: Qt.rgba(root.colAccent.r, root.colAccent.g, root.colAccent.b, 0.68)
              antialiasing: false
            }

            // Search mode straight-line layout with jitter-free GPU scale grow inside fixed slots
            RowLayout {
              anchors.verticalCenter: parent.verticalCenter
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.leftMargin: root.listPadX
              anchors.rightMargin: root.listPadX + listView.scrollRailW
              spacing: root.uiPx(12)

              Text {
                visible: root.showNumbers
                Layout.preferredWidth: root.uiPx(22)
                Layout.alignment: Qt.AlignVCenter
                horizontalAlignment: Text.AlignLeft
                text: String(rowDelegate.rowNumber).padStart(2, "0")
                textFormat: Text.PlainText
                color: rowDelegate.isCurrent ? root.colFg : root.colMuted
                font.family: root.monoFontFamily
                font.pixelSize: Math.max(10, root.monoFontSize - 2)
                font.bold: rowDelegate.isCurrent
              }

              // Fixed 28px slot so label column NEVER shifts horizontally; only Image.scale animates.
              Item {
                visible: root.showIcons
                Layout.preferredWidth: root.uiPx(28)
                Layout.preferredHeight: root.uiPx(28)
                Layout.alignment: Qt.AlignVCenter

                Image {
                  anchors.fill: parent
                  visible: source.toString().length > 0
                  asynchronous: true; cache: true; smooth: true; fillMode: Image.PreserveAspectFit
                  sourceSize.width: root.uiPx(28); sourceSize.height: root.uiPx(28)
                  transformOrigin: Item.Center
                  scale: rowDelegate.isCurrent ? 1.0 : (20.0 / 28.0)
                  Behavior on scale { enabled: root.showIcons; NumberAnimation { duration: 135; easing.type: Easing.OutCubic } }
                  source: {
                    void LauncherStyle.iconThemeGeneration
                    if (!root.showIcons || rowDelegate.icon.length === 0) return ""
                    if (rowDelegate.icon.indexOf("data:") === 0) return rowDelegate.icon
                    if (rowDelegate.icon.indexOf("/") === 0) return "file://" + rowDelegate.icon
                    if (Quickshell.hasThemeIcon(rowDelegate.icon)) return Quickshell.iconPath(rowDelegate.icon)
                    return Quickshell.hasThemeIcon("application-x-executable") ? Quickshell.iconPath("application-x-executable") : ""
                  }
                }
              }

              // Dynamic theme colors: colFg active, colMuted inactive & while typing.
              // Lazy highlightedLabel lookup avoids HTML escaping when query is empty.
              Text {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                elide: Text.ElideRight
                text: root.hasQuery ? rowDelegate.model.highlightedLabel : rowDelegate.label
                textFormat: root.hasQuery ? Text.StyledText : Text.PlainText
                renderType: Text.QtRendering
                color: (!root.hasQuery && (rowDelegate.isCurrent || rowDelegate.isActive)) ? root.colFg : root.colMuted
                font.family: root.fontFamily
                font.pixelSize: Math.max(14, root.fontBaseSize + 3)
                font.bold: rowDelegate.isCurrent || rowDelegate.isActive
                transformOrigin: Item.Left
                scale: rowDelegate.isCurrent ? 1.0 : (root.fontBaseSize / Math.max(14, root.fontBaseSize + 3))
                Behavior on scale { NumberAnimation { duration: 135; easing.type: Easing.OutCubic } }
              }

              Text {
                visible: !root.isFixedList && root.showSubtext && rowDelegate.subtext.length > 0
                Layout.maximumWidth: root.cardWidth * 0.36
                Layout.alignment: Qt.AlignVCenter
                elide: Text.ElideRight
                text: rowDelegate.subtext
                textFormat: Text.PlainText
                color: rowDelegate.isCurrent ? root.colFg : root.colMuted
                font.family: (root.renderItemFontPreview && rowDelegate.actionValue.length > 0) ? rowDelegate.actionValue : root.fontFamily
                font.pixelSize: root.renderItemFontPreview ? Math.max(9, root.fontBaseSize - 1) : Math.max(9, root.fontBaseSize - 3)
              }
            }

            MouseArea {
              anchors.fill: parent
              onClicked: root.triggerRow(rowDelegate.index)
            }
          }
        }

        Row {
          id: emptyStateBox
          anchors.centerIn: parent
          visible: root.model.count === 0
          spacing: root.uiPx(8)

          readonly property bool isFilterEmpty: root.model.totalCount > 0

          Text {
            anchors.verticalCenter: parent.verticalCenter
            text: emptyStateBox.isFilterEmpty ? "󰍉" : root.emptyIcon
            textFormat: Text.PlainText
            color: root.colMuted
            font.family: root.iconFontFamily
            font.pixelSize: Math.max(13, root.fontBaseSize + 1)
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            text: emptyStateBox.isFilterEmpty ? "No matching items" : root.emptyTitle
            textFormat: Text.PlainText
            color: root.colMuted
            font.family: root.fontFamily
            font.pixelSize: Math.max(12, root.fontBaseSize)
          }
        }
      }

      SmoothWheelScroller {
        id: scroller
        target: listView
        scrollBar: launcherScroll
        wheelStepPx: root.rowHeight
        customMaxScrollY: listView.maxScrollY
        onScrolled: root.disarmHover()
      }

      HoverHandler {
        id: listHover
        onHoveredChanged: {
          root._hoverMoved = false
          if (hovered) {
            root._hoverAnchorX = point.scenePosition.x
            root._hoverAnchorY = point.scenePosition.y
          }
        }
        onPointChanged: {
          if (!hovered || root._animatingScroll) return
          const sx = point.scenePosition.x
          const sy = point.scenePosition.y
          if (!root._hoverMoved) {
            if (Math.abs(sx - root._hoverAnchorX) < 3 && Math.abs(sy - root._hoverAnchorY) < 3) return
            root._hoverMoved = true
          }
          const localX = point.position.x - listView.x
          const localY = point.position.y - listView.y
          if (localX < 0 || localX >= listView.width || localY < 0 || localY >= listView.height) return
          if (listView.hasScroll && localX >= listView.width - listView.scrollRailW) return
          const idx = listView.indexAt(localX, localY + listView.contentY)
          if (idx >= 0 && idx < root.model.count) root.selectedRow = idx
        }
      }
    }

    HorizontalDivider { shown: root.hasFooterTabBar }
    LauncherTabBar { shown: root.hasFooterTabBar }
    HorizontalDivider { id: footerDivider; shown: root.showFooter }
    LauncherFooter { id: footerComp }
  }
}

import QtQuick
import QtQuick.Layouts
import qs.Backend.Config
import qs.Frontend.Styles

// Shared bar popout host unifying PanelShell, BarIconButton, lazy KeyboardPanel,
// PanelKeyCatcher, PanelHeaderBar, service consumer refcounting, and cursor state.
PanelShell {
  id: root

  panelItem: panelLoader.item

  property string titleText: ""
  property string iconText: ""
  property string iconTooltip: ""
  property real preferredWidth: Style.space(390)
  property var service: null
  property bool preventAutoClose: false
  property bool keysBlocked: false
  property bool autoToggleLeftClick: true
  property Component headerActions: null
  property Component body: null

  // Unified 2D keyboard cursor state driven by PanelCursorModel.js
  property string focusSection: "header"
  property int selectedIndex: 0
  property int headerIndex: 0
  property bool actionFocused: false
  property bool cursorActive: false

  readonly property real barEdgeInset: button.barEdgeInset
  readonly property int panelPadding: panelItem ? panelItem.padding : PanelStyle.padding
  readonly property var bodyItem: panelItem ? panelItem.bodyItem : null

  signal buttonPressed(int button)
  signal buttonWheelMoved(int delta)
  signal moveRequested(int dx, int dy)
  signal activateRequested()
  signal keyCloseRequested()
  signal deleteRequested()
  signal keyText(string text)

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  function cursorState() {
    return {
      section: focusSection,
      index: selectedIndex,
      headerIndex: headerIndex,
      actionFocused: actionFocused,
      active: cursorActive
    }
  }

  function applyCursorState(next) {
    if (!next) return
    if (focusSection !== next.section) focusSection = next.section
    if (selectedIndex !== next.index) selectedIndex = next.index
    if (headerIndex !== next.headerIndex) headerIndex = next.headerIndex
    if (actionFocused !== next.actionFocused) actionFocused = next.actionFocused
    if (next.active !== undefined && cursorActive !== next.active) cursorActive = next.active
  }

  function setHeaderCursor(index) {
    cursorActive = true
    focusSection = "header"
    actionFocused = false
    headerIndex = (index !== undefined) ? index : 0
  }

  function setCursor(section, index, action) {
    cursorActive = true
    focusSection = section
    selectedIndex = index
    actionFocused = !!action
  }

  function registerPopupInteraction() {
    if (panelItem) panelItem.registerPopupInteraction()
  }

  function refocusKeyCatcher() {
    Qt.callLater(function() {
      var k = root.panelItem ? root.panelItem.keyCatcher : null
      if (k) k.forceActiveFocus()
    })
  }

  function maxListViewportHeight(bodyContainer, scrollTarget) {
    if (!panelItem) return Style.space(80)
    var headerH = panelItem.headerBar ? (panelItem.headerBar.implicitHeight + panelItem.outerSpacing) : 0
    return panelItem.maxListViewportHeight(headerH + panelItem.nonScrollChildrenHeight(bodyContainer, scrollTarget))
  }

  onOpenedChanged: {
    if (opened) {
      if (service && typeof service.acquireConsumer === "function") service.acquireConsumer()
    } else {
      if (service && typeof service.releaseConsumer === "function") service.releaseConsumer()
    }
  }

  Component.onDestruction: {
    if (opened && service && typeof service.releaseConsumer === "function") service.releaseConsumer()
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.iconText
    tooltipText: root.iconTooltip
    onPressed: function(b) {
      root.buttonPressed(b)
      if (root.autoToggleLeftClick && b === Qt.LeftButton) root.toggle()
    }
    onWheelMoved: function(delta) {
      root.buttonWheelMoved(delta)
    }
  }

  Loader {
    id: panelLoader
    active: root.panelLoadedActive
    asynchronous: false
    onLoaded: root.attachPanelLoader(panelLoader)

    sourceComponent: Component {
      KeyboardPanel {
        id: panel
        property alias keyCatcher: keyCatcher
        property alias headerBar: headerBar
        property alias bodyItem: bodyLoader.item
        readonly property real outerSpacing: outerColumn.spacing

        anchorItem: button
        owner: root
        bar: root.bar
        open: root.opened
        focusTarget: keyCatcher
        preventAutoClose: root.preventAutoClose
        contentWidth: panel.fittedContentWidth(root.preferredWidth)
        contentHeight: panel.fittedContentHeight(outerColumn.implicitHeight, panel.maxPanelContentHeight)

        PanelKeyCatcher {
          id: keyCatcher
          anchors.fill: parent
          blocked: root.keysBlocked
          onInteraction: panel.registerPopupInteraction()
          onMoveRequested: function(dx, dy) { root.moveRequested(dx, dy) }
          onActivateRequested: root.activateRequested()
          onCloseRequested: root.keyCloseRequested()
          onTabRequested: function(direction) { root.switchPanel(direction) }
          onDeleteRequested: root.deleteRequested()
          onTextKey: function(t) { root.keyText(t) }

          Column {
            id: outerColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            spacing: Style.space(6)

            PanelHeaderBar {
              id: headerBar
              bleedX: panel.padding
              titleText: root.titleText

              Loader {
                Layout.alignment: Qt.AlignVCenter
                active: root.headerActions !== null
                visible: active
                sourceComponent: root.headerActions
              }
            }

            Loader {
              id: bodyLoader
              width: parent.width
              active: root.body !== null
              sourceComponent: root.body
            }
          }
        }
      }
    }
  }
}

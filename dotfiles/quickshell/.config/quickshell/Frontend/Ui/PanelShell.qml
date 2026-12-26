import QtQuick
import qs.Backend.Config
import qs.Frontend.Styles

// Base item for bar popup widgets; owns open/close coordination cleanly without per-monitor IPC dupes.
Item {
  id: root

  property QtObject bar: null
  property string moduleName: ""
  property var settings: ({})
  property alias controller: panelController
  property bool popoutSwitchClosing: false

  readonly property bool opened: panelController.open
  readonly property color barForeground: bar ? bar.barForeground : PanelStyle.foreground
  property bool panelActiveGuard: true
  property bool _panelHold: false
  readonly property bool panelLoadedActive: (opened && panelActiveGuard) || _panelHold
  property var panelItem: null

  function handlePanelVisibility(panelObj) {
    if (!opened && (!panelObj || !panelObj.visible) && _panelHold) {
      _panelHold = false
      Qt.callLater(gc)
    }
  }

  function attachPanelLoader(loader) {
    if (!loader || !loader.item) return
    loader.item.visibleChanged.connect(function() { root.handlePanelVisibility(loader.item) })
    handlePanelVisibility(loader.item)
  }

  function open() { panelController.show() }
  function close() { panelController.hide() }
  function closeForPopoutSwitch() {
    popoutSwitchClosing = true
    close()
    Qt.callLater(function() { popoutSwitchClosing = false })
  }
  function toggle() { opened ? close() : open() }
  function switchPanel(direction) {
    if (bar && typeof bar.switchPanelFrom === "function") return bar.switchPanelFrom(root, direction)
    return false
  }

  function setting(name, fallback) {
    var value = settings ? settings[name] : undefined
    return value === undefined || value === null ? fallback : value
  }

  PanelController {
    id: panelController
  }

  Connections {
    target: panelController
    function onOpenChanged() {
      if (panelController.open && root.panelActiveGuard) root._panelHold = true
    }
  }
}

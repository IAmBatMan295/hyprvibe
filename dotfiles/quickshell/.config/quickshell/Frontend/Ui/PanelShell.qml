import QtQuick
import qs.Backend.Config
import qs.Frontend.Styles

// Base item for bar popup widgets; owns open/close coordination cleanly without per-monitor IPC dupes.
Item {
  id: root

  property QtObject bar: null
  property string moduleName: ""
  property var settings: ({})
  property bool popoutSwitchClosing: false

  property bool _opened: false
  readonly property bool opened: _opened
  readonly property color barForeground: bar ? bar.barForeground : PanelStyle.foreground
  property bool _panelHold: false
  readonly property bool panelLoadedActive: opened || _panelHold
  property var panelItem: null

  function handlePanelVisibility(panelObj) {
    if (!opened && (!panelObj || !panelObj.visible) && _panelHold) {
      Qt.callLater(function() {
        var cur = root.panelItem
        if (!root.opened && (!cur || !cur.visible) && root._panelHold) {
          root._panelHold = false
          gc()
        }
      })
    }
  }

  function attachPanelLoader(loader) {
    if (!loader || !loader.item) return
    loader.item.visibleChanged.connect(function() { root.handlePanelVisibility(loader.item) })
    handlePanelVisibility(loader.item)
  }

  function open() {
    if (!_opened) _opened = true
  }
  function close() {
    if (_opened) _opened = false
  }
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

  on_OpenedChanged: {
    if (_opened) root._panelHold = true
  }
}

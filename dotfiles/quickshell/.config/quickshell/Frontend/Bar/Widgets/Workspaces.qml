import QtQuick
import QtQuick.Layouts
import Quickshell.Hyprland
import qs.Backend.Config
import qs.Frontend.Styles
import qs.Frontend.Ui
import "../../../Backend/Models/BarModel.js" as BarModel

BarWidget {
  id: root
  moduleName: "hyprvibe.workspaces"

  property var workspacesSource: Hyprland.workspaces
  property var focusedWorkspaceOverride: null

  readonly property int maxVisible: Math.max(1, Number(root.setting("maxVisible", 5)) || 5)
  readonly property real trailingGap: root.vertical ? 0 : Style.spaceReal(1.5)
  readonly property real _cellSpacing: Style.space(2)
  readonly property real _maxExtent: root.maxVisible * root.barSize + Math.max(0, root.maxVisible - 1) * _cellSpacing

  readonly property var _workspaceValues: {
    if (!workspacesSource) return []
    if (Array.isArray(workspacesSource)) return workspacesSource
    if (workspacesSource.values !== undefined && typeof workspacesSource.values !== "function") return workspacesSource.values
    if (workspacesSource.length !== undefined) return workspacesSource
    return []
  }
  readonly property var _focusedWs: focusedWorkspaceOverride !== null ? focusedWorkspaceOverride : Hyprland.focusedWorkspace
  readonly property int _focusedId: (_focusedWs && _focusedWs.id > 0) ? _focusedWs.id : 0
  readonly property var _allIds: workspaceIds()

  property int _windowStartId: 1
  property var visibleWorkspaceIds: [1]

  function workspaceById(id) {
    var values = root._workspaceValues
    for (var i = 0; i < values.length; i++) {
      if (values[i] && values[i].id === id) return values[i]
    }
    return null
  }

  function workspaceIds() {
    var ids = []
    var values = root._workspaceValues
    for (var i = 0; i < values.length; i++) {
      if (!values[i]) continue
      var id = values[i].id
      if (id > 0 && ids.indexOf(id) === -1) ids.push(id)
    }
    if (root._focusedId > 0 && ids.indexOf(root._focusedId) === -1) {
      ids.push(root._focusedId)
    }
    ids.sort(function(left, right) { return left - right })
    if (ids.length === 0) ids = [1]
    return ids
  }

  function syncWorkspaceWindow() {
    var ids = root._allIds
    var fid = root._focusedId > 0 ? root._focusedId : ids[0]
    var res = BarModel.computeWorkspaceWindow(ids, fid, root._windowStartId, root.maxVisible)
    if (root._windowStartId !== res.startId) root._windowStartId = res.startId
    var next = res.visible
    var prev = root.visibleWorkspaceIds
    var same = Array.isArray(prev) && prev.length === next.length
    if (same) {
      for (var i = 0; i < next.length; i++) {
        if (prev[i] !== next[i]) { same = false; break }
      }
    }
    if (!same) root.visibleWorkspaceIds = next
  }

  function focusWorkspace(id) {
    if (!root.bar) return
    root.bar.run("hyprctl dispatch " + Util.shellQuote("hl.dsp.focus({ workspace = \"" + id + "\" })"))
  }

  on_AllIdsChanged: syncWorkspaceWindow()
  on_FocusedIdChanged: syncWorkspaceWindow()
  onMaxVisibleChanged: syncWorkspaceWindow()
  Component.onCompleted: syncWorkspaceWindow()

  implicitWidth: Math.min(grid.implicitWidth, root.vertical ? root.barSize : _maxExtent) + trailingGap
  implicitHeight: Math.min(grid.implicitHeight, root.vertical ? _maxExtent : root.barSize)

  GridLayout {
    id: grid
    anchors.fill: parent
    anchors.rightMargin: root.trailingGap
    columns: root.vertical ? 1 : Math.max(1, root.visibleWorkspaceIds.length)
    columnSpacing: root.vertical ? 0 : root._cellSpacing
    rowSpacing: root.vertical ? root._cellSpacing : 0

    Repeater {
      model: root.visibleWorkspaceIds

      WidgetButton {
        required property int modelData

        readonly property var workspace: root.workspaceById(modelData)
        readonly property bool occupied: !!(workspace && workspace.toplevels && workspace.toplevels.values && workspace.toplevels.values.length > 0)
        readonly property bool focused: root._focusedId === modelData

        bar: root.bar
        fontFamily: root.bar ? root.bar.monoFontFamily : BarStyle.monoFontFamily
        text: modelData === 10 ? "0" : String(modelData)
        fontBold: focused
        foreground: focused ? BarStyle.background : BarStyle.muted
        highlightOnHover: !focused
        opacity: focused ? 1.0 : (occupied ? 0.8 : 0.5)
        horizontalMargin: 0
        verticalPadding: 0
        fontSize: BarStyle.fontSize
        fixedWidth: root.barSize
        fixedHeight: root.barSize
        onPressed: function() { root.focusWorkspace(modelData) }

        Rectangle {
          z: -1
          visible: focused
          anchors.centerIn: parent
          readonly property real squareSide: Math.max(1, Math.min(parent.width, parent.height) - 4)
          width: squareSide
          height: squareSide
          color: BarStyle.accent
          radius: 0
        }
      }
    }
  }
}

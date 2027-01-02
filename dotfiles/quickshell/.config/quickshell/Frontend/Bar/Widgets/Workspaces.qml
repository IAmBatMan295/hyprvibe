import QtQuick
import Quickshell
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
  readonly property real trailingGap: root.vertical ? 0 : Style.spaceReal(4)
  // Stride = barSize - 1 so adjacent barSize x barSize squares share the exact same 1px border line.
  readonly property real _cellStride: Math.max(1, root.barSize - 1)
  readonly property int _visibleCount: Math.max(1, root.visibleWorkspaceIds.length)
  readonly property real _stripExtent: _visibleCount * _cellStride + 1
  readonly property real _maxExtent: root.maxVisible * _cellStride + 1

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

  readonly property int _focusedIndex: {
    var idx = visibleWorkspaceIds.indexOf(_focusedId)
    return idx >= 0 ? idx : 0
  }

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
    var wsId = parseInt(id, 10)
    if (!isFinite(wsId) || wsId <= 0) return
    Quickshell.execDetached(["hyprctl", "dispatch", 'hl.dsp.focus({ workspace = "' + wsId + '" })'])
  }

  on_AllIdsChanged: syncWorkspaceWindow()
  on_FocusedIdChanged: syncWorkspaceWindow()
  onMaxVisibleChanged: syncWorkspaceWindow()
  Component.onCompleted: syncWorkspaceWindow()

  implicitWidth: (root.vertical ? root.barSize : Math.min(_stripExtent, _maxExtent)) + trailingGap
  implicitHeight: root.vertical ? Math.min(_stripExtent, _maxExtent) : root.barSize

  Item {
    id: strip
    anchors.left: parent.left
    anchors.top: parent.top
    width: root.vertical ? root.barSize : root._stripExtent
    height: root.vertical ? root._stripExtent : root.barSize

    // Single sliding barSize x barSize square indicator — numbers never move!
    Rectangle {
      id: activeIndicator
      z: 0
      width: root.barSize
      height: root.barSize
      x: root.vertical ? 0 : root._focusedIndex * root._cellStride
      y: root.vertical ? root._focusedIndex * root._cellStride : 0
      radius: 0
      color: BarStyle.accent
      border.width: 0
      visible: root.visibleWorkspaceIds.length > 0

      Behavior on x {
        enabled: !root.vertical && Style.effects.animations
        NumberAnimation { duration: 45; easing.type: Easing.Linear }
      }
      Behavior on y {
        enabled: root.vertical && Style.effects.animations
        NumberAnimation { duration: 45; easing.type: Easing.Linear }
      }
    }

    Repeater {
      model: root.visibleWorkspaceIds

      Item {
        id: wsCell
        required property int modelData
        required property int index

        readonly property var workspace: root.workspaceById(modelData)
        readonly property bool occupied: !!(workspace && workspace.toplevels && workspace.toplevels.values && workspace.toplevels.values.length > 0)
        readonly property bool focused: root._focusedId === modelData
        readonly property string wsLabel: modelData === 10 ? "0" : String(modelData)

        z: 1
        x: root.vertical ? 0 : index * root._cellStride
        y: root.vertical ? index * root._cellStride : 0
        width: root.barSize
        height: root.barSize

        Text {
          anchors.centerIn: parent
          text: wsCell.wsLabel
          textFormat: Text.PlainText
          color: wsCell.focused
            ? ThemeStore.background
            : (wsMouse.containsMouse ? BarStyle.accent : (wsCell.occupied ? BarStyle.foreground : BarStyle.muted))
          opacity: wsCell.focused ? 1.0 : (wsMouse.containsMouse ? 1.0 : (wsCell.occupied ? 0.72 : 0.42))
          font.family: root.bar ? root.bar.monoFontFamily : BarStyle.monoFontFamily
          font.pixelSize: BarStyle.monoFontSize
          font.weight: BarStyle.monoWeight > 0 ? BarStyle.monoWeight : (wsCell.focused ? Font.Bold : Font.Normal)
          renderType: Text.NativeRendering
        }

        MouseArea {
          id: wsMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.focusWorkspace(wsCell.modelData)
        }
      }
    }
  }
}

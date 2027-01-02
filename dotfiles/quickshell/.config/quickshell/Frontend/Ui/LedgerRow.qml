import QtQuick
import qs.Backend.Config
import qs.Frontend.Styles

// Flat Split-Ledger panel row (plain Item via CursorSurface, never BorderSurface):
// edge-to-edge wash + 1px hairlines, animated leading icon, title + optional mono
// status subtitle, right-slot actions, and a Loader-gated expandable drawer.
CursorSurface {
  id: root

  property string iconText: ""
  property color iconColor: PanelStyle.mutedText
  property real iconSize: Math.max(15, PanelStyle.titleSize + 2)
  property real iconIdleSize: PanelStyle.titleSize
  property bool animateIcon: true

  property string titleText: ""
  property color titleColor: (current || hasCursor) ? PanelStyle.lightForeground : PanelStyle.mutedText
  property bool titleBold: current || hasCursor
  property real titleSize: Math.max(13, PanelStyle.bodySize + 2)
  property real titleIdleSize: PanelStyle.bodySize
  property bool animateTitle: true

  property string statusText: ""
  property color statusColor: PanelStyle.mutedText

  property bool interactive: true
  property bool rowEnabled: true
  property int rowCursorShape: Qt.PointingHandCursor
  readonly property bool rowHovered: rowMouse.containsMouse

  property bool drawerOpen: false
  property Component drawerComponent: null
  property real drawerGap: Style.space(4)
  property real drawerBottomPad: Style.space(8)
  property real drawerSideMargin: Style.space(4)
  readonly property alias drawerItem: drawerLoader.item

  property alias rightActions: rightActionsRow.data
  property real rightActionsSpacing: Style.space(10)

  readonly property real baseRowHeight: statusText !== "" ? PanelStyle.rowHeightDouble : PanelStyle.rowHeightSingle

  signal rowHover(bool hovered)
  signal rowClicked()
  signal drawerLoaded(Item item)

  pressed: root.interactive && rowMouse.pressed
  implicitHeight: root.baseRowHeight + (drawerHost.height > 0 ? (drawerHost.height + root.drawerBottomPad) : 0)

  MouseArea {
    id: rowMouse
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    height: root.baseRowHeight
    hoverEnabled: root.interactive
    acceptedButtons: root.interactive ? Qt.LeftButton : Qt.NoButton
    enabled: root.interactive && root.rowEnabled
    cursorShape: root.interactive ? root.rowCursorShape : Qt.ArrowCursor

    onContainsMouseChanged: root.rowHover(containsMouse)
    onClicked: root.rowClicked()
  }

  Item {
    id: rowBody
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    height: root.baseRowHeight

    Item {
      id: iconBox
      width: Style.space(22)
      height: Style.space(22)
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: root.iconText
        color: root.iconColor
        font.family: PanelStyle.iconFontFamily
        font.pixelSize: root.iconSize
        renderType: Text.QtRendering
        transformOrigin: Item.Center
        scale: (!root.animateIcon || root.hasCursor) ? 1.0 : (root.iconIdleSize / Math.max(1, root.iconSize))

        Behavior on scale {
          enabled: root.animateIcon && PanelStyle.rowScaleAnimMs > 0
          NumberAnimation { duration: PanelStyle.rowScaleAnimMs; easing.type: Easing.OutCubic }
        }
        Behavior on color {
          enabled: root.animateIcon && PanelStyle.hoverColorAnimMs > 0
          ColorAnimation { duration: PanelStyle.hoverColorAnimMs; easing.type: Easing.OutCubic }
        }
      }
    }

    Row {
      id: rightActionsRow
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: root.rightActionsSpacing
    }

    Column {
      id: infoCol
      spacing: Style.space(1)
      anchors.left: iconBox.right
      anchors.leftMargin: Style.space(10)
      anchors.right: rightActionsRow.visible && rightActionsRow.width > 0 ? rightActionsRow.left : parent.right
      anchors.rightMargin: rightActionsRow.visible && rightActionsRow.width > 0 ? Style.space(8) : 0
      anchors.verticalCenter: parent.verticalCenter

      Text {
        textFormat: Text.PlainText
        text: root.titleText
        color: root.titleColor
        font.family: PanelStyle.fontFamily
        font.pixelSize: root.titleSize
        font.bold: root.titleBold
        elide: Text.ElideRight
        width: parent.width
        renderType: Text.QtRendering
        transformOrigin: Item.Left
        scale: (!root.animateTitle || root.hasCursor) ? 1.0 : (root.titleIdleSize / Math.max(1, root.titleSize))

        Behavior on scale {
          enabled: root.animateTitle && PanelStyle.rowScaleAnimMs > 0
          NumberAnimation { duration: PanelStyle.rowScaleAnimMs; easing.type: Easing.OutCubic }
        }
        Behavior on color {
          enabled: root.animateTitle && PanelStyle.hoverColorAnimMs > 0
          ColorAnimation { duration: PanelStyle.hoverColorAnimMs; easing.type: Easing.OutCubic }
        }
      }

      Text {
        textFormat: Text.PlainText
        visible: root.statusText !== ""
        text: root.statusText
        color: root.statusColor
        font.family: PanelStyle.monoFontFamily
        font.pixelSize: PanelStyle.captionSize
        elide: Text.ElideRight
        width: parent.width
      }
    }
  }

  Item {
    id: drawerHost
    visible: root.drawerComponent !== null && (root.drawerOpen || height > 0)
    clip: true
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: rowBody.bottom
    anchors.topMargin: height > 0 ? root.drawerGap : 0
    anchors.leftMargin: root.drawerSideMargin
    anchors.rightMargin: root.drawerSideMargin
    readonly property real targetHeight: drawerLoader.item ? drawerLoader.item.implicitHeight : 0
    implicitHeight: targetHeight
    height: root.drawerOpen ? targetHeight : 0
    opacity: root.drawerOpen ? 1.0 : 0.0

    Behavior on height {
      enabled: PanelStyle.drawerAnimMs > 0
      NumberAnimation { duration: PanelStyle.drawerAnimMs; easing.type: Easing.OutCubic }
    }
    Behavior on opacity {
      enabled: PanelStyle.drawerAnimMs > 0
      NumberAnimation { duration: PanelStyle.drawerAnimMs; easing.type: Easing.OutCubic }
    }

    Loader {
      id: drawerLoader
      anchors.left: parent.left
      anchors.right: parent.right
      active: root.drawerComponent !== null && (root.drawerOpen || drawerHost.height > 0)
      asynchronous: false
      sourceComponent: root.drawerComponent
      onLoaded: if (item) root.drawerLoaded(item)
    }
  }
}

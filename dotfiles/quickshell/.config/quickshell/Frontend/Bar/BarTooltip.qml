import QtQuick
import Quickshell
import qs.Backend.Config
import qs.Frontend.Styles
import qs.Frontend.Ui

// Positioned popup tooltip window anchored to a hovered bar widget.
PopupWindow {
  id: tooltipWindow

  required property QtObject bar
  required property PanelWindow barWindow

  visible: bar.tooltipShown
    && bar.tooltipTarget !== null
    && bar.tooltipText !== ""
    && bar.targetBelongsToWindow(bar.tooltipTarget, barWindow)
  color: "transparent"
  implicitWidth: Math.ceil(tooltipBubble.implicitWidth)
  implicitHeight: Math.ceil(tooltipBubble.implicitHeight)

  anchor {
    id: tooltipAnchor
    window: barWindow
    adjustment: PopupAdjustment.Slide
    edges: Edges.Top | Edges.Left
    gravity: Edges.Bottom | Edges.Right
    rect.width: 1
    rect.height: 1
    onAnchoring: {
      var target = bar.tooltipTarget
      if (!bar.targetBelongsToWindow(target, barWindow)) return
      var popupWidth = tooltipWindow.implicitWidth
      var popupHeight = tooltipWindow.implicitHeight
      if (bar.position === "left" || bar.position === "right") {
        var localX = bar.position === "left" ? barWindow.width + 10 : -popupWidth - 10
        var localY = target.height / 2 - popupHeight / 2
        var vPoint = barWindow.contentItem.mapFromItem(target, 0, localY)
        tooltipAnchor.rect.x = Math.round(localX)
        tooltipAnchor.rect.y = Math.round(Math.max(10, Math.min(vPoint.y, barWindow.height - popupHeight - 10)))
      } else {
        var hLocalX = target.width / 2 - popupWidth / 2
        var hLocalY = bar.position === "bottom" ? -popupHeight - 10 : barWindow.height + 10
        var hPoint = barWindow.contentItem.mapFromItem(target, hLocalX, 0)
        tooltipAnchor.rect.x = Math.round(Math.max(10, Math.min(hPoint.x, barWindow.width - popupWidth - 10)))
        tooltipAnchor.rect.y = Math.round(hLocalY)
      }
    }
  }

  BorderSurface {
    id: tooltipBubble
    readonly property int splitIdx: bar.tooltipText.indexOf("\n---\n")
    readonly property bool hasSplit: splitIdx !== -1
    readonly property string headerText: hasSplit ? bar.tooltipText.substring(0, splitIdx) : bar.tooltipText
    readonly property string bodyText: hasSplit ? bar.tooltipText.substring(splitIdx + 5) : ""

    implicitWidth: hasSplit
      ? Math.max(splitHeaderLabel.implicitWidth, splitBodyLabel.implicitWidth) + 24
      : tooltipLabel.implicitWidth + 20
    implicitHeight: hasSplit
      ? splitCol.implicitHeight + 2
      : tooltipLabel.implicitHeight + 14
    color: ThemeStore.tooltip.background
    borderSpec: Border.surfaceSpec("tooltip", "border", ThemeStore.tooltip.border, 1)
    radius: Style.cornerRadius

    Text {
      id: tooltipLabel
      visible: !tooltipBubble.hasSplit
      textFormat: Text.PlainText
      anchors.centerIn: parent
      text: bar.tooltipText
      color: ThemeStore.tooltip.text
      font.family: bar.fontFamily
      font.pixelSize: BarStyle.fontSize
      horizontalAlignment: Text.AlignHCenter
      verticalAlignment: Text.AlignVCenter
    }

    Column {
      id: splitCol
      visible: tooltipBubble.hasSplit
      x: 1
      y: 1
      width: tooltipBubble.width - 2

      Item {
        width: parent.width
        height: splitHeaderLabel.implicitHeight + 12

        Text {
          id: splitHeaderLabel
          textFormat: Text.PlainText
          anchors.centerIn: parent
          text: tooltipBubble.headerText
          color: ThemeStore.tooltip.text
          font.family: bar.fontFamily
          font.pixelSize: BarStyle.fontSize
          horizontalAlignment: Text.AlignHCenter
          verticalAlignment: Text.AlignVCenter
        }
      }

      Rectangle {
        width: parent.width
        height: Math.max(1, Border.top(tooltipBubble.borderSpec))
        antialiasing: false
        color: ThemeStore.tooltip.border
      }

      Item {
        width: parent.width
        height: splitBodyLabel.implicitHeight + 14

        Text {
          id: splitBodyLabel
          textFormat: Text.PlainText
          anchors.left: parent.left
          anchors.leftMargin: 11
          anchors.verticalCenter: parent.verticalCenter
          text: tooltipBubble.bodyText
          color: ThemeStore.tooltip.text
          font.family: bar.fontFamily
          font.pixelSize: BarStyle.fontSize
          lineHeight: 1.2
          horizontalAlignment: Text.AlignLeft
        }
      }
    }
  }
}

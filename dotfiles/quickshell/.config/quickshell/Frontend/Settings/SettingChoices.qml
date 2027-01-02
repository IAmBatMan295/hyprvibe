import QtQuick
import qs.Backend.Config
import qs.Frontend.Styles
import qs.Frontend.Ui

// Multi-option pill selector row keeping natural LeftToRight reading order and flush-right alignment.
SettingRow {
  id: root

  property var options: []
  property var currentValue: ""
  signal selectedValue(var value)

  readonly property int flowBudget: root.stacked
    ? Math.max(Style.space(160), Math.round(root.width))
    : Math.min(Style.space(340), Math.max(Style.space(160), Math.round(root.width * 0.56)))

  readonly property int naturalWidth: {
    var total = 0
    var count = 0
    for (var i = 0; i < flow.children.length; i++) {
      var c = flow.children[i]
      if (c && c.visible && c.implicitWidth > 0) {
        if (count > 0) total += flow.spacing
        total += c.implicitWidth
        count++
      }
    }
    return Math.ceil(total)
  }

  readonly property int resolvedWidth: root.stacked
    ? flowBudget
    : Math.min(flowBudget, Math.max(Style.space(60), naturalWidth))

  controlWidth: resolvedWidth

  Flow {
    id: flow
    width: root.resolvedWidth
    layoutDirection: Qt.LeftToRight
    spacing: Style.space(6)

    Repeater {
      model: root.options

      delegate: Button {
        required property var modelData
        readonly property bool isCurrent: modelData.value === root.currentValue

        text: String(modelData.label || modelData.value || "")
        bordered: true
        selected: isCurrent
        active: isCurrent
        foreground: isCurrent ? PanelStyle.accent : PanelStyle.foreground
        fontFamily: PanelStyle.fontFamily
        fontSize: PanelStyle.captionSize
        horizontalPadding: Style.space(8)
        verticalPadding: Style.space(4)
        onClicked: root.selectedValue(modelData.value)
      }
    }
  }
}

import QtQuick
import Quickshell
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui

BarWidget {
  id: root
  moduleName: "hyprvibe.memory"

  readonly property string memoryText: TelemetryService.memoryText
  readonly property string memoryTooltip: TelemetryService.memoryTooltip

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Component {
    id: siliconDieComponent

    SiliconDieMatrix {
      ratio: TelemetryService.memoryUsageRatio
      normalColor: button.effectiveColor
    }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    fontFamily: root.bar ? root.bar.monoFontFamily : BarStyle.monoFontFamily
    text: root.memoryText
    tooltipText: root.memoryTooltip
    fontBold: false
    fontWeight: BarStyle.monoWeight
    fontSize: BarStyle.monoFontSize
    horizontalMargin: 8
    verticalPadding: 2
    fixedHeight: root.bar ? root.bar.barSize : BarStyle.sizeHorizontal
    leadingComponent: !root.vertical ? siliconDieComponent : null

    onPressed: function() {
      Quickshell.execDetached([Quickshell.env("TERMINAL") || "foot", "-e", "btop"])
    }
  }
}

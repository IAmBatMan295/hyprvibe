import QtQuick
import Quickshell
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui

BarWidget {
  id: root
  moduleName: "hyprvibe.cpu"

  readonly property string cpuFrequency: TelemetryService.cpuFrequency
  readonly property bool _gaugeSuspended: root.surfaceSuspended || !root.visible

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Component {
    id: arcGaugeComponent

    ArcReactorGauge {
      ratio: TelemetryService.cpuSpeedRatio
      suspended: root._gaugeSuspended
      normalColor: button.effectiveColor
      urgentColor: button.activeColor
    }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    fontFamily: root.bar ? root.bar.monoFontFamily : BarStyle.monoFontFamily
    text: root.cpuFrequency
    tooltipText: TelemetryService.cpuTooltip
    fontBold: false
    fontWeight: BarStyle.monoWeight
    fontSize: BarStyle.monoFontSize
    horizontalMargin: 8
    verticalPadding: 2
    fixedHeight: root.bar ? root.bar.barSize : BarStyle.sizeHorizontal
    leadingComponent: !root.vertical ? arcGaugeComponent : null

    onPressed: function() {
      Quickshell.execDetached([Quickshell.env("TERMINAL") || "foot", "-e", "btop"])
    }
  }
}

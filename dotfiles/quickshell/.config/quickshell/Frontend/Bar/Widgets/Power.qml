import QtQuick
import QtQuick.Shapes
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui

// Read-only horizontal segmented Battery bar indicator (foreground-only, no hover highlight):
//   - On Battery: 22x11 framed 5-dash horizontal cell + 2x5 positive nub
//   - Charging:   empty 22x11 framed horizontal cell + crisp centered lightning bolt + 2x5 nub
//   - Plugged AC: 22x11 framed 5-dash horizontal cell + 2 horizontal AC prongs sticking out right
BarWidget {
  id: root
  moduleName: "hyprvibe.power"

  readonly property real barEdgeInset: button.barEdgeInset
  readonly property real level: PowerService.batteryFraction
  readonly property bool charging: PowerService.charging
  readonly property bool pluggedHold: !PowerService.discharging && !PowerService.charging

  visible: PowerService.batteryPresent
  implicitWidth: visible ? button.implicitWidth : 0
  implicitHeight: visible ? button.implicitHeight : 0

  Component {
    id: batteryGlyphComponent

    Item {
      id: cell
      width: root.pluggedHold ? 26 : 24
      height: 11

      readonly property color fgCol: button.foreground
      readonly property color dimCol: Util.alpha(BarStyle.muted, 0.24)

      // 22x11 framed horizontal battery housing
      Rectangle {
        x: 0
        y: 0
        width: 22
        height: 11
        color: "transparent"
        border.width: 1
        border.color: cell.fgCol

        // 5-dash charge level (shown on Battery & Plugged AC; hidden on Charging so bolt is crystal clear)
        Row {
          visible: !root.charging
          anchors.fill: parent
          anchors.margins: 2
          spacing: 1

          Repeater {
            model: 5

            Rectangle {
              required property int index
              readonly property bool lit: root.level >= (index + 0.35) / 5.0
              width: 2.8
              height: parent.height
              color: lit ? cell.fgCol : cell.dimCol
            }
          }
        }

        // Charging: crisp lightning bolt centered inside the empty battery housing
        Shape {
          visible: root.charging
          anchors.fill: parent
          preferredRendererType: Shape.GeometryRenderer

          ShapePath {
            fillColor: cell.fgCol
            strokeColor: "transparent"
            strokeWidth: 0
            startX: 12.2; startY: 2.0
            PathLine { x: 6.4; y: 5.9 }
            PathLine { x: 10.6; y: 5.9 }
            PathLine { x: 9.8; y: 9.0 }
            PathLine { x: 15.6; y: 5.1 }
            PathLine { x: 11.4; y: 5.1 }
            PathLine { x: 12.2; y: 2.0 }
          }
        }
      }

      // Discharging & Charging: standard 2x5 positive battery nub
      Rectangle {
        visible: !root.pluggedHold
        x: 22
        y: 3
        width: 2
        height: 5
        color: cell.fgCol
      }

      // Plugged / AC Hold: twin horizontal AC prongs sticking out the right end
      Rectangle {
        visible: root.pluggedHold
        x: 22
        y: 2
        width: 4
        height: 1.8
        color: cell.fgCol
      }
      Rectangle {
        visible: root.pluggedHold
        x: 22
        y: 7.2
        width: 4
        height: 1.8
        color: cell.fgCol
      }
    }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    pressable: false
    highlightOnHover: false
    text: Math.round(root.level * 100) + "%"
    fontFamily: root.bar ? root.bar.monoFontFamily : BarStyle.monoFontFamily
    fontWeight: BarStyle.monoWeight
    fontSize: BarStyle.monoFontSize
    horizontalMargin: 5
    verticalPadding: 2
    fixedHeight: root.bar ? root.bar.barSize : BarStyle.sizeHorizontal
    trailingSpacing: Style.space(6)
    trailingComponent: batteryGlyphComponent
    tooltipText: PowerService.tooltipText
  }
}

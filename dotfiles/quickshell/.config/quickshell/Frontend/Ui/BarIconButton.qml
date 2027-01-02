import QtQuick
import qs.Backend.Config
import qs.Frontend.Styles

WidgetButton {
  id: root

  fontFamily: Style.font.iconFamily
  property Component iconComponent: null
  property real slotSize: Style.bar.iconSlot
  property real opticalSize: Style.bar.iconCanvas
  property bool debugOpticalBounds: BarStyle.debugBarIcons
  readonly property real opticalCenterErrorX: glyph.visible ? glyph.paintedCenterX - opticalCanvas.width / 2 : 0
  readonly property real glyphPaintedWidth: glyph.visible ? glyph.tightWidth : 0
  readonly property real glyphBaselineY: glyph.visible ? glyph.baselineY : 0
  readonly property int glyphFontSize: glyph.visible ? glyph.renderedFontSize : 0

  labelVisible: false
  hasVisualContent: text !== "" || iconComponent !== null
  fontSize: Style.bar.iconFont
  fixedWidth: vertical ? -1 : slotSize
  fixedHeight: vertical ? slotSize : -1
  // Report true painted glyph/canvas width to WidgetButton.barEdgeInset so
  // Bar.qml aligns outer bar icons cleanly with Hyprland's window border.
  contentVisualWidth: glyphPaintedWidth > 0 ? glyphPaintedWidth : opticalSize

  Item {
    id: opticalCanvas
    anchors.centerIn: parent
    width: root.opticalSize
    height: root.opticalSize

    OpticalGlyph {
      id: glyph
      anchors.fill: parent
      visible: root.iconComponent === null
      text: root.text
      displayText: (root.bar && root.bar.dataEffect && root.bar.dataEffect.active)
        ? root.bar.dataEffect.scrambleGlyph(root.text)
        : root.text
      fontFamily: root.fontFamily
      fontSize: root.fontSize
      color: root.effectiveColor
      rotation: root.textRotation
      debugBounds: root.debugOpticalBounds
    }

    Loader {
      anchors.fill: parent
      active: root.iconComponent !== null
      visible: active
      sourceComponent: root.iconComponent
    }

    Loader {
      anchors.fill: parent
      active: root.debugOpticalBounds && root.iconComponent !== null
      sourceComponent: Component {
        Rectangle {
          color: "transparent"
          border.width: 1
          border.color: "#4488ff"
        }
      }
    }
  }

  Loader {
    anchors.fill: parent
    active: root.debugOpticalBounds
    sourceComponent: Component {
      Rectangle {
        color: "transparent"
        border.width: 1
        border.color: "#ff4455"
      }
    }
  }
}

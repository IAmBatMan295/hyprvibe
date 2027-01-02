import QtQuick
import qs.Backend.Config

// Surface with HyprVibe border specs and true continuous-curvature (squircle)
// corners matching Hyprland's decoration:rounding_power.
// Uses native Rectangle on square themes (radius <= 0) or circular curvature (power <= 2.05)
// for zero GPU shader overhead; switches automatically to SquircleSurface otherwise.
Item {
  id: root

  property color color: "transparent"
  property real radius: 0
  property real roundingPower: Style.roundingPower
  property var borderSpec: Border.none()
  property real padding: 0
  property real topPadding: padding
  property real rightPadding: padding
  property real bottomPadding: padding
  property real leftPadding: padding
  property alias border: nativeRect.border

  readonly property real borderTop: Border.top(borderSpec)
  readonly property real borderRight: Border.right(borderSpec)
  readonly property real borderBottom: Border.bottom(borderSpec)
  readonly property real borderLeft: Border.left(borderSpec)
  readonly property real contentTopInset: borderTop + topPadding
  readonly property real contentRightInset: borderRight + rightPadding
  readonly property real contentBottomInset: borderBottom + bottomPadding
  readonly property real contentLeftInset: borderLeft + leftPadding
  readonly property bool usesOverlayBorder: Border.needsOverlay(borderSpec)
  readonly property bool usesSquircle: root.radius >= 4
    && root.roundingPower > 2.05
    && Border.canUseNative(root.borderSpec)

  Rectangle {
    id: nativeRect
    anchors.fill: parent
    z: -1
    visible: !root.usesSquircle
    color: root.color
    radius: root.radius
    border.color: Border.canUseNative(root.borderSpec) ? Border.color(root.borderSpec) : "transparent"
    border.width: Border.canUseNative(root.borderSpec) ? Border.uniformWidth(root.borderSpec) : 0
  }

  Loader {
    id: squircleLoader
    anchors.fill: parent
    z: -1
    active: root.usesSquircle

    sourceComponent: SquircleSurface {
      fillColor: root.color
      borderColor: Border.color(root.borderSpec)
      borderWidth: Border.uniformWidth(root.borderSpec)
      cornerRadius: root.radius
      roundingPower: root.roundingPower
    }
  }

  Loader {
    anchors.fill: parent
    active: root.usesOverlayBorder

    sourceComponent: BorderOverlay {
      anchors.fill: parent
      radius: root.radius
      borderSpec: root.borderSpec
    }
  }
}

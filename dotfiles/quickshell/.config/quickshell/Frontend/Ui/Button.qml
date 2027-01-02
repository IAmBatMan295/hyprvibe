import QtQuick
import qs.Backend.Config
import qs.Frontend.Styles

// Unified clickable button for Panels and Settings: supports text, icon+text,
// compact square icon-only actions (with `hoverColor`, `borderHoverOnly`, and
// `iconSpinning`), keyboard focus, and shared PanelToolTip.
BorderSurface {
  id: root

  property string text: ""
  property string iconText: ""
  property string tooltipText: ""

  // State flags.
  property bool selected: false
  property bool active: false
  property bool hasCursor: false
  property bool focusable: false
  property bool bordered: false
  property bool borderHoverOnly: false

  // Colors. Defaults track the theme; per-instance overrides are honored.
  property color foreground: ThemeStore.foreground
  property color accent: ThemeStore.accent
  property color hoverColor: accent

  // Sizing & typography.
  property string fontFamily: Style.font.family
  property string iconFontFamily: Style.font.iconFamily
  property real fontSize: Style.font.body
  property int fontWeight: 0
  property real iconSize: Style.font.icon
  property real iconButtonSize: Math.max(Style.space(22), iconSize + Style.spacing.sm * 2)
  property real iconRotation: 0
  property bool iconSpinning: false
  property real horizontalPadding: Style.spacing.controlPaddingX
  property real verticalPadding: Style.spacing.controlPaddingY
  property bool leftAlign: false
  property int elideMode: Text.ElideNone

  leftPadding: horizontalPadding
  rightPadding: horizontalPadding
  topPadding: verticalPadding
  bottomPadding: verticalPadding

  // Tooltip palette. Auto-rendered if tooltipText is set.
  property color tooltipBackground: ThemeStore.tooltip.background
  property color tooltipForeground: ThemeStore.tooltip.text
  property color tooltipBorder: ThemeStore.tooltip.border

  signal clicked()
  signal rightClicked()
  signal hovered(bool isHovered)

  activeFocusOnTab: focusable
  Keys.onReturnPressed: if (focusable && root.enabled) root.clicked()
  Keys.onEnterPressed: if (focusable && root.enabled) root.clicked()
  Keys.onSpacePressed: if (focusable && root.enabled) root.clicked()

  readonly property bool _iconOnly: root.text === "" && root.iconText !== ""
  readonly property real _reservedBorder: 2
  readonly property real _reservedContentLeftInset: _reservedBorder + leftPadding
  readonly property real _naturalRowWidth: (iconLbl.visible ? iconLbl.implicitWidth : 0)
    + (iconLbl.visible && labelLbl.visible ? row.spacing : 0)
    + (labelLbl.visible ? labelLbl.implicitWidth : 0)

  implicitWidth: _iconOnly
    ? iconButtonSize
    : Math.ceil((root.elideMode !== Text.ElideNone ? _naturalRowWidth : row.implicitWidth) + horizontalPadding * 2 + _reservedBorder * 2)
  implicitHeight: _iconOnly
    ? iconButtonSize
    : Math.ceil(row.implicitHeight + verticalPadding * 2 + _reservedBorder * 2)
  radius: Style.cornerRadius

  readonly property bool hot: (mouseArea.containsMouse || hasCursor) && root.enabled
  readonly property bool _showFocusRing: focusable && activeFocus && root.enabled
  readonly property color _chromeColor: _iconOnly ? root.hoverColor : root.accent
  readonly property var _borderSpec: root.borderHoverOnly
    ? ((_showFocusRing || hot) ? Border.flat(ThemeStore.muted, 1) : Border.none())
    : ((_showFocusRing || hot)
      ? Border.flat(_chromeColor, 1)
      : ((selected || active)
        ? Border.flat(Qt.rgba(_chromeColor.r, _chromeColor.g, _chromeColor.b, 0.55), 1)
        : (bordered ? Border.flat(Qt.rgba(_chromeColor.r, _chromeColor.g, _chromeColor.b, 0.28), 1) : Border.none())))

  color: root.borderHoverOnly
    ? "transparent"
    : (mouseArea.pressed && root.enabled
      ? Qt.rgba(_chromeColor.r, _chromeColor.g, _chromeColor.b, _iconOnly ? 0.24 : 0.30)
      : ((_showFocusRing || hot)
        ? Qt.rgba(_chromeColor.r, _chromeColor.g, _chromeColor.b, _iconOnly ? 0.16 : 0.20)
        : ((selected || active)
          ? Qt.rgba(_chromeColor.r, _chromeColor.g, _chromeColor.b, 0.14)
          : (bordered && !_iconOnly ? Qt.rgba(0, 0, 0, 0.28) : "transparent"))))

  borderSpec: _borderSpec

  Behavior on color {
    enabled: root._iconOnly && PanelStyle.hoverColorAnimMs > 0
    ColorAnimation { duration: PanelStyle.hoverColorAnimMs; easing.type: Easing.OutCubic }
  }

  PanelToolTip {
    visible: root.tooltipText !== "" && mouseArea.containsMouse
    text: root.tooltipText
    panelBackground: root.tooltipBackground
    panelForeground: root.tooltipForeground
    panelBorder: root.tooltipBorder
    fontFamily: root.fontFamily
  }

  Row {
    id: row
    anchors.verticalCenter: parent.verticalCenter
    anchors.left: (!root._iconOnly && root.leftAlign) ? parent.left : undefined
    anchors.leftMargin: (!root._iconOnly && root.leftAlign) ? root._reservedContentLeftInset : 0
    anchors.horizontalCenter: (!root._iconOnly && root.leftAlign) ? undefined : parent.horizontalCenter
    spacing: Style.spacing.controlGap

    Text {
      id: iconLbl
      textFormat: Text.PlainText
      visible: root.iconText !== ""
      text: root.iconText
      color: !root.enabled
        ? PanelStyle.mutedText
        : (root._iconOnly
          ? ((!root.borderHoverOnly && (root.hot || root._showFocusRing)) ? root.hoverColor : root.foreground)
          : ((root.hot || root._showFocusRing)
            ? root.accent
            : ((root.selected || root.active)
              ? root.foreground
              : (Qt.colorEqual(root.foreground, ThemeStore.foreground) ? ThemeStore.textSubtle : ThemeStore.dimColor(root.foreground, 1.3)))))
      opacity: root.enabled ? 1.0 : (root.iconSpinning ? 0.62 : 0.40)
      font.family: root.iconFontFamily
      font.pixelSize: root.borderHoverOnly ? Math.max(10, root.iconSize - 2) : root.iconSize
      renderType: root._iconOnly ? Text.QtRendering : Text.NativeRendering
      rotation: root.iconSpinning ? 0 : root.iconRotation
      transformOrigin: Item.Center
      scale: (root._iconOnly && root.hot) ? 1.12 : 1.0
      anchors.verticalCenter: parent.verticalCenter

      RotationAnimation on rotation {
        from: 0
        to: 360
        duration: 900
        loops: Animation.Infinite
        running: root.iconSpinning
        onRunningChanged: if (!running) iconLbl.rotation = root.iconRotation
      }

      Behavior on scale {
        enabled: root._iconOnly && PanelStyle.rowScaleAnimMs > 0
        NumberAnimation { duration: PanelStyle.rowScaleAnimMs; easing.type: Easing.OutCubic }
      }
      Behavior on color {
        enabled: root._iconOnly && PanelStyle.hoverColorAnimMs > 0
        ColorAnimation { duration: PanelStyle.hoverColorAnimMs; easing.type: Easing.OutCubic }
      }
      Behavior on opacity {
        enabled: root._iconOnly && PanelStyle.hoverColorAnimMs > 0
        NumberAnimation { duration: PanelStyle.hoverColorAnimMs; easing.type: Easing.OutCubic }
      }
    }

    Text {
      id: labelLbl
      textFormat: Text.PlainText
      visible: root.text !== ""
      text: root.text
      elide: root.elideMode
      width: (root.elideMode !== Text.ElideNone && root.width > 0)
        ? Math.min(implicitWidth, Math.max(0, root.width - root.horizontalPadding * 2 - root._reservedBorder * 2 - (iconLbl.visible ? iconLbl.implicitWidth + row.spacing : 0)))
        : implicitWidth
      color: !root.enabled
        ? PanelStyle.disabledText
        : ((root.hot || root._showFocusRing)
          ? root.accent
          : ((root.selected || root.active)
            ? root.foreground
            : (Qt.colorEqual(root.foreground, ThemeStore.foreground) ? ThemeStore.textSubtle : ThemeStore.dimColor(root.foreground, 1.3))))
      font.family: root.fontFamily
      font.pixelSize: root.fontSize
      font.weight: root.fontWeight > 0 ? root.fontWeight : ((root.selected || root.active) ? Font.Bold : Font.Normal)
      anchors.verticalCenter: parent.verticalCenter
    }
  }

  MouseArea {
    id: mouseArea
    anchors.fill: parent
    hoverEnabled: true
    enabled: root.enabled
    cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onContainsMouseChanged: root.hovered(containsMouse)
    onClicked: function(mouse) {
      if (root.focusable) root.forceActiveFocus()
      if (mouse.button === Qt.RightButton) root.rightClicked()
      else root.clicked()
    }
  }
}

import QtQuick
import QtQuick.Controls
import qs.Backend.Config

// The button. One component for every clickable thing in the kit.
// States compose independently and are applied in priority order:
//
//   pressed (mouse down)         pressed fill
//   activeFocus (Tab focus)      focus fill + focus border token
//   hasCursor || hover           hover-cursor fill (+ border if `bordered`)
//   selected                     selected fill + optional selected border
//   active                       selected fill
//   idle                         transparent or normal border if `bordered`
//
// All fills/borders come from `qs.Commons.Style` tokens, so themes
// control the look via [controls] in shell.toml.
//
// Emits `hovered(bool)` so panels with their own keyboard cursor model
// can update state on mouse enter/leave.
BorderSurface {
  id: root

  property string text: ""
  property string iconText: ""
  property string tooltipText: ""

  // State flags (see comment above for paint priority).
  property bool selected: false
  property bool active: false
  property bool hasCursor: false
  property bool focusable: false
  property bool bordered: false

  // Colors. Defaults track the theme; per-instance overrides are honored.
  property color foreground: ThemeStore.foreground
  property color background: "transparent"
  property color accent: ThemeStore.accent

  // Sizing.
  property string fontFamily: Style.font.family
  property string iconFontFamily: Style.font.iconFamily
  property real fontSize: Style.font.body
  property real iconSize: Style.font.icon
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

  // Tooltip palette. Auto-rendered if tooltipText is set. Defaults pull
  // from [tooltip] in shell.toml; override per-instance only when a button
  // intentionally wants a tooltip that diverges from the theme.
  property color tooltipBackground: ThemeStore.tooltip.background
  property color tooltipForeground: ThemeStore.tooltip.text
  property color tooltipBorder: ThemeStore.tooltip.border

  signal clicked()
  signal rightClicked()
  signal hovered(bool isHovered)

  activeFocusOnTab: focusable
  Keys.onReturnPressed: if (focusable) root.clicked()
  Keys.onEnterPressed: if (focusable) root.clicked()
  Keys.onSpacePressed: if (focusable) root.clicked()

  // Reserve the largest border any visual state can paint. Otherwise a
  // borderless idle button grows by a pixel per side on hover/focus and
  // relayouts neighboring controls.
  readonly property real _naturalRowWidth: (iconLbl.visible ? iconLbl.implicitWidth : 0)
    + (iconLbl.visible && labelLbl.visible ? row.spacing : 0)
    + (labelLbl.visible ? labelLbl.implicitWidth : 0)
  implicitWidth: (root.elideMode !== Text.ElideNone ? _naturalRowWidth : row.implicitWidth) + horizontalPadding * 2 + _reservedBorderLeft + _reservedBorderRight
  implicitHeight: row.implicitHeight + verticalPadding * 2 + _reservedBorderTop + _reservedBorderBottom
  radius: Style.cornerRadius

  readonly property bool hot: mouseArea.containsMouse || hasCursor
  readonly property bool _showFocusRing: focusable && activeFocus
  readonly property color _selectedColor: Style.selectedStateColor(root.foreground, root.accent)
  readonly property var _tooltipBorderSpec: Border.localOrSurfaceSpec("tooltip", "border", root.tooltipBorder, ThemeStore.tooltip.border, Math.max(1, Style.normalBorderWidth))
  readonly property var _focusBorderSpec: Border.controlSpec("focus", root.foreground, root.accent)
  readonly property var _hoverBorderSpec: Border.controlSpec("hover-cursor", root.foreground, root.accent)
  readonly property var _selectedBorderSpec: Border.controlSpec("selected", root.foreground, root.accent)
  readonly property var _normalBorderSpec: Border.controlSpec("normal", root.foreground, root.accent)
  readonly property real _reservedBorderTop: Math.max(
    2,
    focusable ? Border.top(_focusBorderSpec) : 0,
    Border.top(_hoverBorderSpec),
    Border.top(_selectedBorderSpec),
    bordered ? Border.top(_normalBorderSpec) : 0)
  readonly property real _reservedBorderRight: Math.max(
    2,
    focusable ? Border.right(_focusBorderSpec) : 0,
    Border.right(_hoverBorderSpec),
    Border.right(_selectedBorderSpec),
    bordered ? Border.right(_normalBorderSpec) : 0)
  readonly property real _reservedBorderBottom: Math.max(
    2,
    focusable ? Border.bottom(_focusBorderSpec) : 0,
    Border.bottom(_hoverBorderSpec),
    Border.bottom(_selectedBorderSpec),
    bordered ? Border.bottom(_normalBorderSpec) : 0)
  readonly property real _reservedBorderLeft: Math.max(
    2,
    focusable ? Border.left(_focusBorderSpec) : 0,
    Border.left(_hoverBorderSpec),
    Border.left(_selectedBorderSpec),
    bordered ? Border.left(_normalBorderSpec) : 0)
  readonly property real _reservedContentLeftInset: _reservedBorderLeft + leftPadding
  readonly property var _borderSpec: (_showFocusRing || hot)
    ? Border.flat(root.accent, 1)
    : ((selected || active)
      ? Border.flat(Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.55), 1)
      : (bordered ? Border.flat(Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.28), 1) : Border.none()))

  color: mouseArea.pressed
    ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.30)
    : ((_showFocusRing || hot)
      ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.20)
      : ((selected || active)
        ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.14)
        : (bordered ? Qt.rgba(0, 0, 0, 0.28) : "transparent")))

  // Launcher-aligned selection fill + 1px accent outline on hover/focus/active.
  borderSpec: _borderSpec

  Behavior on color { ColorAnimation { duration: 80 } }

  ToolTip {
    visible: root.tooltipText !== "" && mouseArea.containsMouse
    text: root.tooltipText
    delay: 400
    padding: 0
    background: BorderSurface {
      color: root.tooltipBackground
      borderSpec: root._tooltipBorderSpec
      radius: 0
    }
    contentItem: Text {
      textFormat: Text.PlainText
      text: root.tooltipText
      color: root.tooltipForeground
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      leftPadding: Border.left(root._tooltipBorderSpec) + Style.spacing.controlPaddingX
      rightPadding: Border.right(root._tooltipBorderSpec) + Style.spacing.controlPaddingX
      topPadding: Border.top(root._tooltipBorderSpec) + Style.spacing.controlPaddingY
      bottomPadding: Border.bottom(root._tooltipBorderSpec) + Style.spacing.controlPaddingY
    }
  }

  Row {
    id: row
    anchors.verticalCenter: parent.verticalCenter
    anchors.left: root.leftAlign ? parent.left : undefined
    anchors.leftMargin: root.leftAlign ? root._reservedContentLeftInset : 0
    anchors.horizontalCenter: root.leftAlign ? undefined : parent.horizontalCenter
    spacing: Style.spacing.controlGap

    Text {
      id: iconLbl
      textFormat: Text.PlainText
      visible: root.iconText !== ""
      text: GlitchBus.panelGlyph(root.iconText)
      color: (root.hot || root._showFocusRing)
        ? root.accent
        : ((root.selected || root.active) ? root.foreground : Qt.darker(root.foreground, 1.3))
      Behavior on color { ColorAnimation { duration: 80 } }
      font.family: root.iconFontFamily
      font.pixelSize: root.iconSize
      rotation: root.iconSpinning ? 0 : root.iconRotation
      transformOrigin: Item.Center
      anchors.verticalCenter: parent.verticalCenter

      RotationAnimation on rotation {
        from: 0
        to: 360
        duration: 900
        loops: Animation.Infinite
        running: root.iconSpinning
      }
    }

    Text {
      id: labelLbl
      textFormat: Text.PlainText
      visible: root.text !== ""
      text: GlitchBus.panelText(root.text)
      elide: root.elideMode
      width: (root.elideMode !== Text.ElideNone && root.width > 0)
        ? Math.min(implicitWidth, Math.max(0, root.width - root.horizontalPadding * 2 - root._reservedBorderLeft - root._reservedBorderRight - (iconLbl.visible ? iconLbl.implicitWidth + row.spacing : 0)))
        : implicitWidth
      color: (root.hot || root._showFocusRing)
        ? root.accent
        : ((root.selected || root.active) ? root.foreground : Qt.darker(root.foreground, 1.3))
      Behavior on color { ColorAnimation { duration: 80 } }
      font.family: root.fontFamily
      font.pixelSize: root.fontSize
      font.bold: root.selected || root.active
      anchors.verticalCenter: parent.verticalCenter
    }
  }

  MouseArea {
    id: mouseArea
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onClicked: function(mouse) {
      if (root.focusable) root.forceActiveFocus()
      if (mouse.button === Qt.RightButton) root.rightClicked()
      else root.clicked()
    }
  }

  HoverHandler {
    onHoveredChanged: root.hovered(hovered)
  }
}

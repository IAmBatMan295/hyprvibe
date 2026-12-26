pragma Singleton
import QtQuick
import qs.Backend.Config

// Single shared Split Ledger stylesheet consumed uniformly by all panels & Settings.
// Uses crisp 0.95 opaque fallback (matching Launcher, zero card blur) while still
// honoring explicit user panels.background-alpha overrides from Settings.
QtObject {
  id: root

  readonly property bool _explicitPanelsAlpha: ThemeStore.shellValues["panels.background-alpha"] !== undefined
  readonly property color _rawBackground: ThemeStore.composedFrom(
    ["panels.background", "popups.background"],
    ["panels.background-alpha", "popups.background-alpha"],
    ThemeStore.background, 0.95
  )
  readonly property color background: (_explicitPanelsAlpha || _rawBackground.a < 0.999)
    ? _rawBackground
    : Util.alpha(_rawBackground, 0.95)
  readonly property color _darkBase: Qt.darker(ThemeStore.background, 1.35)
  readonly property color darkBackground: Qt.rgba(
    _darkBase.r, _darkBase.g, _darkBase.b,
    Math.min(0.95, Math.max(0.85, background.a))
  )

  readonly property color foreground: ThemeStore.colorFrom(["panels.text", "popups.text"], ThemeStore.foreground)
  readonly property color lightForeground: ThemeStore.brightForeground
  readonly property color mutedText: ThemeStore.colorFrom(["panels.muted-text"], ThemeStore.muted)
  readonly property color subtleText: ThemeStore.colorFrom(["panels.subtle-text"], Util.alpha(foreground, 0.72))
  readonly property color accent: ThemeStore.colorFrom(["panels.accent"], ThemeStore.accent)
  readonly property color urgent: ThemeStore.colorFrom(["panels.urgent"], ThemeStore.urgent)
  readonly property color border: ThemeStore.composedFrom(
    ["panels.border", "popups.border"],
    ["panels.border-alpha", "popups.border-alpha"],
    ThemeStore.accent, 1.0
  )

  // Split Ledger highlight & divider tokens (matching LauncherView.qml 1:1)
  readonly property color selectionFill: Qt.rgba(accent.r, accent.g, accent.b, 0.24)
  readonly property color highlightFill: Qt.rgba(accent.r, accent.g, accent.b, 0.16)
  readonly property color activeFill: Qt.rgba(accent.r, accent.g, accent.b, 0.08)
  readonly property color highlightBorder: Qt.rgba(accent.r, accent.g, accent.b, 0.68)
  readonly property color subtleBorder: Qt.rgba(accent.r, accent.g, accent.b, 0.35)
  readonly property color dividerColor: Qt.rgba(mutedText.r, mutedText.g, mutedText.b, 0.34)
  readonly property color hairlineColor: Qt.rgba(mutedText.r, mutedText.g, mutedText.b, 0.18)
  readonly property color trackFill: Util.alpha(foreground, 0.14)

  readonly property int cornerRadius: Math.max(0, ThemeStore.valInt(["panels.border-radius", "popups.border-radius"], Style.cornerRadius))
  readonly property int padding: Style.resolveUiScaledInt(ThemeStore.firstSetValue(["panels.padding"]), Style.space(12), 4)
  readonly property int maxContentHeight: Style.resolveUiScaledInt(ThemeStore.firstSetValue(["panels.max-height"]), Style.space(520), 200)

  readonly property string fontFamily: Style.font.bodyFamily
  readonly property string bodyFontFamily: Style.font.bodyFamily
  readonly property string headingFontFamily: Style.font.headingFamily
  readonly property string monoFontFamily: Style.font.monoFamily
  readonly property string iconFontFamily: Style.font.iconFamily
  readonly property int iconSize: Style.font.icon
  readonly property int displayLargeSize: Style.font.displayLarge
  readonly property int displaySize: Style.font.display
  readonly property int headingSize: Math.max(8, ThemeStore.valInt(["panels.heading-size"], Style.font.heading))
  readonly property int titleSize: Math.max(8, ThemeStore.valInt(["panels.title-size"], Style.font.title))
  readonly property int subtitleSize: Math.max(8, ThemeStore.valInt(["panels.subtitle-size"], Style.font.subtitle))
  readonly property int bodySize: Math.max(8, ThemeStore.valInt(["panels.body-size"], Style.font.body))
  readonly property int smallSize: Math.max(8, ThemeStore.valInt(["panels.small-size"], Style.font.bodySmall))
  readonly property int captionSize: Math.max(8, ThemeStore.valInt(["panels.caption-size"], Style.font.caption))

  readonly property int openAnimMs: Style.effects.animations ? 140 : 0
  readonly property int closeAnimMs: Style.effects.animations ? 110 : 0
  readonly property int hoverColorAnimMs: Style.effects.animations ? 120 : 0
  readonly property int rowScaleAnimMs: Style.effects.animations ? 135 : 0
  readonly property int drawerAnimMs: Style.effects.animations ? 150 : 0

  // Categorized uniform row heights across all panels (no font-size reduction)
  readonly property int rowHeightSingle: Style.space(38)
  readonly property int rowHeightDouble: Style.space(48)
  readonly property int rowHeightSlider: Style.space(34)
  readonly property int rowHeightStream: Style.space(56)
}

pragma Singleton
import QtQuick
import qs.Backend.Config

// Single shared Split Ledger stylesheet consumed uniformly by all panels & Settings.
// Uses 0.85 fallback (matching Bar/Launcher/Foot, zero card blur) while still
// honoring explicit user panels.background-alpha overrides from Settings.
QtObject {
  id: root

  readonly property color background: ThemeStore.surfaceBackground(
    ["panels.background", "popups.background"],
    ["panels.background-alpha", "popups.background-alpha"],
    0.85
  )
  readonly property color _darkBase: ThemeStore.surfaceSunken
  readonly property color darkBackground: Qt.rgba(
    _darkBase.r, _darkBase.g, _darkBase.b,
    Math.min(0.95, Math.max(0.85, background.a))
  )
  readonly property color surfaceRaised: ThemeStore.surfaceRaised

  readonly property color foreground: ThemeStore.colorFrom(["panels.text", "popups.text"], ThemeStore.foreground)
  readonly property color title: ThemeStore.colorFrom(["panels.title", "popups.title"], ThemeStore.title)
  readonly property color lightForeground: title
  readonly property color mutedText: ThemeStore.colorFrom(["panels.muted-text"], ThemeStore.textSubtle)
  readonly property color subtleText: ThemeStore.colorFrom(["panels.subtle-text"], ThemeStore.textSubtle)
  readonly property color disabledText: ThemeStore.colorFrom(["panels.disabled-text"], ThemeStore.textDisabled)
  readonly property color accent: ThemeStore.colorFrom(["panels.accent"], ThemeStore.accent)
  readonly property color accentAlt: ThemeStore.colorFrom(["panels.accent-alt"], ThemeStore.accentAlt)
  readonly property color accentText: ThemeStore.accentText
  readonly property color selectionText: ThemeStore.selectionText
  readonly property color urgent: ThemeStore.colorFrom(["panels.urgent"], ThemeStore.error)
  readonly property color success: ThemeStore.success
  readonly property color warning: ThemeStore.warning
  readonly property color error: ThemeStore.error
  readonly property color info: ThemeStore.info
  readonly property color border: ThemeStore.composedFrom(
    ["panels.border", "popups.border"],
    ["panels.border-alpha", "popups.border-alpha"],
    ThemeStore.borderFocused, 1.0
  )

  // Split Ledger highlight & divider tokens (matching LauncherView.qml 1:1)
  readonly property color selectionFill: Qt.rgba(accent.r, accent.g, accent.b, 0.24)
  readonly property color highlightFill: Qt.rgba(accent.r, accent.g, accent.b, 0.16)
  readonly property color activeFill: Qt.rgba(accent.r, accent.g, accent.b, 0.08)
  readonly property color highlightBorder: Qt.rgba(accent.r, accent.g, accent.b, 0.68)
  readonly property color subtleBorder: Qt.rgba(accent.r, accent.g, accent.b, 0.35)
  readonly property color dividerColor: ThemeStore.divider
  readonly property color hairlineColor: Util.alpha(ThemeStore.divider, 0.55)
  readonly property color trackFill: Util.alpha(foreground, 0.14)

  readonly property int cornerRadius: Math.max(0, ThemeStore.valInt(["panels.border-radius", "popups.border-radius"], Style.cornerRadius))
  readonly property int padding: Style.resolveUiScaledInt(ThemeStore.firstSetValue(["panels.padding"]), Style.space(12), 4)
  readonly property int maxContentHeight: Style.resolveUiScaledInt(ThemeStore.firstSetValue(["panels.max-height"]), Style.space(520), 200)

  readonly property string fontFamily: Style.font.bodyFamily
  readonly property string bodyFontFamily: Style.font.bodyFamily
  readonly property string headingFontFamily: Style.font.headingFamily
  readonly property string monoFontFamily: Style.font.monoFamily
  readonly property string iconFontFamily: Style.font.iconFamily
  readonly property int bodyWeight: Style.font.bodyWeight
  readonly property int headingWeight: Style.font.headingWeight
  readonly property int monoWeight: Style.font.monoWeight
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

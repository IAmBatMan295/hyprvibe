pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import HyprVibeLauncher
import "."

// Shared structural style & global token resolution for the shell.
// Reads directly from ThemeStore.shellValues (single merged map; no duplicate override caches).
QtObject {
  id: root

  property int hyprCornerRadius: 0
  property real hyprRoundingPower: 4.0
  readonly property int cornerRadius: hyprCornerRadius
  readonly property real roundingPower: Math.max(1.0, Math.min(10.0, hyprRoundingPower))

  function innerRadius(outerRadius, inset) {
    var r = Math.max(0, Number(outerRadius) || 0)
    if (r <= 0) return 0
    return Math.max(2, Math.round(r - Math.max(0, Number(inset) || 0)))
  }
  property bool _hyprQueriedOnce: false
  property bool _refreshQueued: false
  property int gapsOut: 5
  property int borderSize: 2
  readonly property int windowInnerInset: gapsOut + borderSize

  function _resolveThemeCli() {
    var binPath = Quickshell.env("HOME") + "/.local/bin/hyprvibe-theme"
    return SystemCore.pathExists(binPath) ? binPath : "hyprvibe-theme"
  }

  property Timer _appearanceSyncTimer: Timer {
    interval: 150
    repeat: false
    onTriggered: Quickshell.execDetached([root._resolveThemeCli(), "sync-appearance"])
  }

  function scheduleAppearanceSync() {
    _appearanceSyncTimer.restart()
  }

  function cancelAppearanceSync() {
    _appearanceSyncTimer.stop()
  }

  onCornerRadiusChanged: if (_hyprQueriedOnce) _appearanceSyncTimer.restart()

  function _ctrlStr(key, fallback) {
    return ThemeStore.valStr(["style." + key, "controls." + key], fallback)
  }

  function _ctrlNum(key, fallback) {
    return ThemeStore.valReal(["style." + key, "controls." + key], fallback)
  }

  function _ctrlAlpha(key, fallback) {
    return Util.clampAlpha(_ctrlNum(key, fallback))
  }

  readonly property string normalColorToken: _ctrlStr("normal-color", "foreground")
  readonly property string hoverColorToken: _ctrlStr("hover-cursor-color", "foreground")
  readonly property string selectedColorToken: _ctrlStr("selected-color", "foreground")
  readonly property string pressedColorToken: _ctrlStr("pressed-color", hoverColorToken)
  readonly property string focusColorToken: _ctrlStr("focus-color", hoverColorToken)
  readonly property string selectionColorToken: _ctrlStr("selection-color", "foreground")

  readonly property int normalBorderWidth: Math.max(0, Math.round(_ctrlNum("normal-border-width", 1)))
  readonly property int hoverBorderWidth: Math.max(0, Math.round(_ctrlNum("hover-cursor-border-width", normalBorderWidth)))
  readonly property int selectedBorderWidth: Math.max(0, Math.round(_ctrlNum("selected-border-width", 0)))
  readonly property int focusBorderWidth: Math.max(0, Math.round(_ctrlNum("focus-border-width", hoverBorderWidth)))

  readonly property real normalFillAlpha:    _ctrlAlpha("normal-fill-alpha", 0.04)
  readonly property real hoverFillAlpha:     _ctrlAlpha("hover-cursor-fill-alpha", 0.08)
  readonly property real selectedFillAlpha:  _ctrlAlpha("selected-fill-alpha", 0.18)
  readonly property real pressedFillAlpha:   _ctrlAlpha("pressed-fill-alpha", 0.22)
  readonly property real focusFillAlpha:     _ctrlAlpha("focus-fill-alpha", hoverFillAlpha)
  readonly property real selectionFillAlpha: _ctrlAlpha("selection-fill-alpha", 0.35)

  readonly property real normalBorderAlpha:   _ctrlAlpha("normal-border-alpha", 0.4)
  readonly property real hoverBorderAlpha:    _ctrlAlpha("hover-cursor-border-alpha", 0.25)
  readonly property real selectedBorderAlpha: _ctrlAlpha("selected-border-alpha", 1.0)
  readonly property real focusBorderAlpha:    _ctrlAlpha("focus-border-alpha", hoverBorderAlpha)

  function _stateColor(token, foreground, accent, urgent, fallback) {
    var fb = fallback || foreground || ThemeStore.foreground
    return ThemeStore.resolveColor(token, fb, 1, {
      foreground: foreground,
      accent: accent,
      urgent: urgent,
      noMuted: true
    })
  }

  function normalStateColor(foreground, accent, urgent) {
    return _stateColor(normalColorToken, foreground, accent, urgent, foreground || ThemeStore.foreground)
  }

  function hoverStateColor(foreground, accent, urgent) {
    return _stateColor(hoverColorToken, foreground, accent, urgent, foreground || ThemeStore.foreground)
  }

  function selectedStateColor(foreground, accent, urgent) {
    return _stateColor(selectedColorToken, foreground, accent, urgent, foreground || ThemeStore.foreground)
  }

  function pressedStateColor(foreground, accent, urgent) {
    return _stateColor(pressedColorToken, foreground, accent, urgent, hoverStateColor(foreground, accent, urgent))
  }

  function focusStateColor(foreground, accent, urgent) {
    var role = String(focusColorToken || "").replace(/^\s+|\s+$/g, "").toLowerCase()
    if (role === "hover" || role === "hover-cursor" || role === "inherit")
      return hoverStateColor(foreground, accent, urgent)
    return _stateColor(focusColorToken, foreground, accent, urgent, hoverStateColor(foreground, accent, urgent))
  }

  function selectionStateColor(foreground, accent, urgent) {
    return _stateColor(selectionColorToken, foreground, accent, urgent, foreground || ThemeStore.foreground)
  }

  function normalFillFor(foreground, accent, urgent) { return Util.alpha(normalStateColor(foreground, accent, urgent), normalFillAlpha) }
  function hoverFillFor(foreground, accent, urgent) { return Util.alpha(hoverStateColor(foreground, accent, urgent), hoverFillAlpha) }
  function selectedFillFor(foreground, accent, urgent) { return Util.alpha(selectedStateColor(foreground, accent, urgent), selectedFillAlpha) }
  function pressedFillFor(foreground, accent, urgent) { return Util.alpha(pressedStateColor(foreground, accent, urgent), pressedFillAlpha) }
  function focusFillFor(foreground, accent, urgent) { return Util.alpha(focusStateColor(foreground, accent, urgent), focusFillAlpha) }
  function selectionFillFor(foreground, accent, urgent) { return Util.alpha(selectionStateColor(foreground, accent, urgent), selectionFillAlpha) }

  function normalBorderFor(foreground, accent, urgent) { return Util.alpha(normalStateColor(foreground, accent, urgent), normalBorderAlpha) }
  function hoverBorderFor(foreground, accent, urgent) { return Util.alpha(hoverStateColor(foreground, accent, urgent), hoverBorderAlpha) }
  function selectedBorderFor(foreground, accent, urgent) { return Util.alpha(selectedStateColor(foreground, accent, urgent), selectedBorderAlpha) }
  function focusBorderFor(foreground, accent, urgent) { return Util.alpha(focusStateColor(foreground, accent, urgent), focusBorderAlpha) }

  readonly property color selectionFill: selectionFillFor(ThemeStore.foreground, ThemeStore.accent, ThemeStore.urgent)

  readonly property real uiScale: {
    var u = ThemeStore.valReal("ui.scale", 1.0)
    return (isFinite(u) && u > 0) ? Math.max(0.5, Math.min(2.5, u)) : 1.0
  }
  readonly property real effectiveSpacingScale: {
    var s = ThemeStore.valReal("spacing.scale", 1.0)
    var base = (isFinite(s) && s >= 0) ? s : 1.0
    var scaleWithFont = ThemeStore.valBool("spacing.scale-with-font", true)
    return base * (scaleWithFont ? fontScale : uiScale)
  }

  function spaceReal(px) {
    var n = Number(px)
    if (!isFinite(n) || n <= 0) return 0
    return n * effectiveSpacingScale
  }

  function space(px) {
    var n = spaceReal(px)
    if (n <= 0) return 0
    return Math.max(1, Math.round(n))
  }

  function _spacePx(key, fallback) {
    var n = ThemeStore.valReal("spacing." + key, NaN)
    return (isFinite(n) && n >= 0) ? Math.round(n) : space(fallback)
  }

  readonly property QtObject spacing: QtObject {
    readonly property int sm: root._spacePx("sm", 4)
    readonly property int md: root._spacePx("md", 6)
    readonly property int controlGap: root._spacePx("control-gap", 8)
    readonly property int controlPaddingX: root._spacePx("control-padding-x", 10)
    readonly property int controlPaddingY: root._spacePx("control-padding-y", 6)
    readonly property int inputPaddingY: root._spacePx("input-padding-y", 7)
    readonly property int controlHeight: root._spacePx("control-height", 28)
    readonly property int rowGap: root._spacePx("row-gap", 8)
  }

  readonly property string _fontFamilyOverride: ThemeStore.valStr("font.family", "")
  readonly property string _headingFontOverride: ThemeStore.valStr("font.heading-family", "")
  readonly property string _bodyFontOverride: ThemeStore.valStr("font.body-family", "")
  readonly property string _monoFontOverride: ThemeStore.valStr("font.mono-family", "")
  readonly property string _clockFontOverride: ThemeStore.valStr("font.clock-family", "")
  readonly property string fontFamily: _bodyFontOverride.length > 0
    ? _bodyFontOverride
    : (_fontFamilyOverride.length > 0 ? _fontFamilyOverride : resolvedFontFamily)
  readonly property string headingFontFamily: _headingFontOverride.length > 0 ? _headingFontOverride : fontFamily
  readonly property string bodyFontFamily: fontFamily
  readonly property string monoFontFamily: _monoFontOverride.length > 0
    ? _monoFontOverride
    : (_fontFamilyOverride.length > 0 ? _fontFamilyOverride : resolvedFontFamily)
  readonly property string clockFontFamily: _clockFontOverride.length > 0 ? _clockFontOverride : headingFontFamily
  property string resolvedFontFamily: "JetBrainsMono Nerd Font"
  property string iconFontFamily: "JetBrainsMono Nerd Font"

  readonly property QtObject effects: QtObject {
    readonly property bool enabled: ThemeStore.valBool("effects.enabled", false)
    readonly property bool animations: ThemeStore.valBool("effects.animations", true)
    readonly property int glitchIntervalMs: Math.max(500, ThemeStore.valInt("effects.glitch-interval-ms", 5000))
    readonly property int glitchBurstMs: Math.max(120, ThemeStore.valInt("effects.glitch-burst-ms", 480))
    readonly property real crtScanlineAlpha: Math.max(0.0, Math.min(0.45, ThemeStore.valReal("effects.crt-scanline-alpha", 0.24)))
  }

  function loadStateColor(ratio, normalColor, urgentColor) {
    if (ratio >= 0.80) return ThemeStore.emphasize(urgentColor, 1.25)
    if (ratio >= 0.55) {
      return Qt.rgba(
        (normalColor.r + urgentColor.r) * 0.5,
        (normalColor.g + urgentColor.g) * 0.5,
        (normalColor.b + urgentColor.b) * 0.5,
        normalColor.a
      )
    }
    return normalColor
  }

  function componentGlitchMode(componentId) {
    if (!effects.enabled || !effects.animations || !componentId) return "none"
    return ThemeStore.valStr("effects." + componentId + "-glitch", "none").toLowerCase()
  }

  function componentCrtMode(componentId) {
    if (!effects.enabled || !effects.animations || !componentId) return "off"
    var raw = ThemeStore.valStr("effects." + componentId + "-crt", "").toLowerCase()
    if (raw === "off" || raw === "none" || raw === "false") return "off"
    if (raw === "burst" || raw === "fulltime") return raw
    return componentGlitchMode(componentId) === "combo" ? "burst" : "off"
  }

  readonly property real fontScale: Math.max(0.25, (14.0 / 12.0) * uiScale)

  function uiPx(px) {
    var n = Number(px)
    if (!isFinite(n) || n <= 0) return 0
    return Math.max(1, Math.round(n * uiScale))
  }

  function resolveUiScaledInt(rawOverride, scaledFallback, minVal) {
    var lo = minVal !== undefined ? minVal : 1
    var fb = Math.max(lo, Math.round(scaledFallback))
    if (rawOverride === undefined || rawOverride === null) return fb
    var s = String(rawOverride).trim()
    if (s.length === 0) return fb
    var n = parseInt(s, 10)
    if (!isFinite(n)) return fb
    return Math.max(lo, Math.round(n * uiScale))
  }

  function _fontPx(keys, fallback) {
    var list = Array.isArray(keys) ? keys : [keys]
    for (var i = 0; i < list.length; i++) {
      var n = ThemeStore.valInt(list[i], NaN)
      if (isFinite(n) && n > 0) return Math.max(1, Math.round(n * uiScale))
    }
    return fallback
  }

  function _barPx(key, fallback) {
    var n = ThemeStore.valInt("bar." + key, NaN)
    var base = (isFinite(n) && n > 0) ? n : fallback
    var scaleWithFont = ThemeStore.valBool("bar.scale-with-font", true)
    return Math.max(1, Math.round(base * (scaleWithFont ? fontScale : uiScale)))
  }

  function _fontWeight(key) {
    var n = ThemeStore.valInt("font." + key, 0)
    return (isFinite(n) && n >= 100 && n <= 900) ? n : 0
  }

  readonly property QtObject font: QtObject {
    readonly property string family: root.fontFamily
    readonly property string headingFamily: root.headingFontFamily
    readonly property string bodyFamily: root.bodyFontFamily
    readonly property string monoFamily: root.monoFontFamily
    readonly property string clockFamily: root.clockFontFamily
    readonly property string iconFamily: root.iconFontFamily
    readonly property int headingWeight: root._fontWeight("heading-weight")
    readonly property int bodyWeight:    root._fontWeight("body-weight")
    readonly property int monoWeight:    root._fontWeight("mono-weight")
    readonly property int clockWeight:   root._fontWeight("clock-weight")
    readonly property int _bodyBase: root._fontPx(["font.body-size", "font.body"], Math.max(1, Math.round(15 * root.uiScale)))

    readonly property int caption:      root._fontPx("font.caption",       Math.max(1, Math.round(_bodyBase * 0.833)))
    readonly property int bodySmall:    root._fontPx("font.body-small",    Math.max(1, Math.round(_bodyBase * 0.917)))
    readonly property int body:         _bodyBase
    readonly property int subtitle:     root._fontPx("font.subtitle",      Math.max(1, Math.round(_bodyBase * 1.083)))
    readonly property int title:        root._fontPx("font.title",         Math.max(1, Math.round(_bodyBase * 1.167)))
    readonly property int heading:      root._fontPx(["font.heading-size", "font.heading"], Math.max(1, Math.round(18 * root.uiScale)))
    readonly property int mono:         root._fontPx("font.mono-size",     _bodyBase)
    readonly property int clock:        root._fontPx("font.clock-size",    _bodyBase)
    readonly property int display:      root._fontPx("font.display",       Math.max(1, Math.round(heading * 1.47)))
    readonly property int displayLarge: root._fontPx("font.display-large", Math.max(1, Math.round(heading * 1.74)))

    readonly property int icon:         root._fontPx("font.icon",          title)
  }

  readonly property QtObject bar: QtObject {
    readonly property int sizeHorizontal: root._barPx("size-horizontal", 26)
    readonly property int sizeVertical:   root._barPx("size-vertical",   28)
    readonly property int iconSlot:       root._barPx("icon-slot",       24)
    readonly property int iconCanvas:     root._barPx("icon-canvas",     18)
    readonly property int iconFont:       root._barPx("icon-font",       13)
    readonly property int statusSlot:     root._barPx("status-slot",     21)
  }

  function refresh() {
    if (hyprctlBatchProc.running) {
      _refreshQueued = true
      return
    }
    _refreshQueued = false
    hyprctlBatchProc.running = true
  }

  function scheduleRefresh() {
    refreshTimer.restart()
  }

  function _applyOptionObj(json) {
    if (!json) return
    var opt = String(json.option || "")
    if (opt === "decoration:rounding") {
      var n = Number(json.int)
      if (isFinite(n) && n >= 0) hyprCornerRadius = n
    } else if (opt === "decoration:rounding_power") {
      var p = Number(json.float !== undefined ? json.float : json.int)
      if (isFinite(p) && p >= 1.0) hyprRoundingPower = Math.max(1.0, Math.min(10.0, p))
    } else if (opt === "general:border_size") {
      var b = Number(json.int)
      if (isFinite(b) && b >= 0) borderSize = b
    } else if (opt === "general:gaps_out") {
      var css = String(json.css || "")
      var parts = css.match(/-?\d+(?:\.\d+)?/g) || []
      var g = parts.length > 0 ? Number(parts[0]) : Number(json.int)
      if (isFinite(g) && g >= 0) gapsOut = Math.max(0, Math.round(g))
    }
  }

  function applyHyprBatchJson(raw) {
    var txt = String(raw || "")
    var chunks = txt.match(/\{[^{}]*\}/g) || []
    for (var i = 0; i < chunks.length; i++) {
      try {
        _applyOptionObj(JSON.parse(chunks[i]))
      } catch (e) {
      }
    }
    _hyprQueriedOnce = true
  }

  property Process hyprctlBatchProc: Process {
    id: hyprctlBatchProc
    command: ["hyprctl", "-j", "--batch", "getoption decoration:rounding; getoption decoration:rounding_power; getoption general:gaps_out; getoption general:border_size"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyHyprBatchJson(text)
    }
    onExited: {
      if (root._refreshQueued) {
        root._refreshQueued = false
        hyprctlBatchProc.running = true
      }
    }
  }

  function resolveFontFamily() {
    var name = String(SystemCore.monospaceFontFamily() || "").trim()
    if (name.length > 0) root.resolvedFontFamily = name
    var iconName = String(SystemCore.iconFontFamily() || "").trim()
    if (iconName.length > 0) root.iconFontFamily = iconName
  }

  property FileView fontconfigFile: FileView {
    path: Quickshell.env("HOME") + "/.config/fontconfig/fonts.conf"
    watchChanges: true
    printErrors: false
    onFileChanged: root.resolveFontFamily()
  }

  property Timer refreshTimer: Timer {
    id: refreshTimer
    interval: 200
    repeat: false
    onTriggered: root.refresh()
  }

  property FileView windowNoGapsToggle: FileView {
    path: Quickshell.env("HOME") + "/.local/state/hyprvibe/toggles/hypr/window-no-gaps.lua"
    watchChanges: true
    printErrors: false
    onFileChanged: refreshTimer.restart()
  }

  Component.onCompleted: {
    refresh()
    resolveFontFamily()
  }
}

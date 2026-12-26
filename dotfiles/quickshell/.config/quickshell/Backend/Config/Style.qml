pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import HyprVibeLauncher
import "."

// Shared structural style & global token resolution for the shell.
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
  readonly property string dunstOverridePath: Quickshell.env("HOME") + "/.config/dunst/dunstrc.d/99-hyprvibe-settings.conf"
  property bool _hyprQueriedOnce: false
  property bool _refreshQueued: false
  readonly property bool hyprRefreshing: hyprctlBatchProc ? (hyprctlBatchProc.running || _refreshQueued) : false
  property bool _dunstReloadQueued: false
  readonly property bool dunstReloading: dunstReloadProc ? (dunstReloadProc.running || _dunstReloadQueued) : false
  property int gapsOut: 5
  property int borderSize: 2
  readonly property int windowInnerInset: gapsOut + borderSize

  property Timer _dunstSyncTimer: Timer {
    interval: 100
    repeat: false
    onTriggered: root._flushDunstCornerRadius()
  }

  onCornerRadiusChanged: if (_hyprQueriedOnce) syncDunstCornerRadius(false)
  onBodyFontFamilyChanged: if (_hyprQueriedOnce) syncDunstCornerRadius(false)
  onFontBaseSizeChanged: if (_hyprQueriedOnce) syncDunstCornerRadius(false)
  onResolvedFontFamilyChanged: if (_hyprQueriedOnce) syncDunstCornerRadius(false)

  property var styleOverrides: ({})

  function styleRawNum(key) {
    var v = styleOverrides[key]
    var n = Number(v)
    return isFinite(n) ? n : null
  }

  function styleNum(key, fallback) {
    var n = styleRawNum(key)
    return n === null ? fallback : n
  }

  function styleAlpha(key, fallback) {
    return Util.clampAlpha(styleNum(key, fallback))
  }

  function styleString(key, fallback) {
    var v = styleOverrides[key]
    if (typeof v !== "string") return fallback
    v = v.replace(/^\s+|\s+$/g, "")
    return v.length > 0 ? v : fallback
  }

  readonly property string normalColorToken: styleString("normal-color", "foreground")
  readonly property string hoverColorToken: styleString("hover-cursor-color", "foreground")
  readonly property string selectedColorToken: styleString("selected-color", "foreground")
  readonly property string pressedColorToken: styleString("pressed-color", hoverColorToken)
  readonly property string focusColorToken: styleString("focus-color", hoverColorToken)
  readonly property string selectionColorToken: styleString("selection-color", "foreground")

  readonly property int normalBorderWidth: Math.max(0, Math.round(styleNum("normal-border-width", 1)))
  readonly property int hoverBorderWidth: Math.max(0, Math.round(styleNum("hover-cursor-border-width", normalBorderWidth)))
  readonly property int selectedBorderWidth: Math.max(0, Math.round(styleNum("selected-border-width", 0)))
  readonly property int focusBorderWidth: Math.max(0, Math.round(styleNum("focus-border-width", hoverBorderWidth)))

  readonly property real normalFillAlpha:    styleAlpha("normal-fill-alpha", 0.04)
  readonly property real hoverFillAlpha:     styleAlpha("hover-cursor-fill-alpha", 0.08)
  readonly property real selectedFillAlpha:  styleAlpha("selected-fill-alpha", 0.18)
  readonly property real pressedFillAlpha:   styleAlpha("pressed-fill-alpha", 0.22)
  readonly property real focusFillAlpha:     styleAlpha("focus-fill-alpha", hoverFillAlpha)
  readonly property real selectionFillAlpha: styleAlpha("selection-fill-alpha", 0.35)

  readonly property real normalBorderAlpha:   styleAlpha("normal-border-alpha", 0.4)
  readonly property real hoverBorderAlpha:    styleAlpha("hover-cursor-border-alpha", 0.25)
  readonly property real selectedBorderAlpha: styleAlpha("selected-border-alpha", 1.0)
  readonly property real focusBorderAlpha:    styleAlpha("focus-border-alpha", hoverBorderAlpha)

  function colorFromHex(value, fallback) {
    var s = String(value || "").replace(/^\s+|\s+$/g, "")
    var shortHex = s.match(/^#([0-9A-Fa-f]{3})$/)
    if (shortHex) {
      var sh = shortHex[1]
      return Qt.rgba(
        parseInt(sh.charAt(0) + sh.charAt(0), 16) / 255,
        parseInt(sh.charAt(1) + sh.charAt(1), 16) / 255,
        parseInt(sh.charAt(2) + sh.charAt(2), 16) / 255,
        1)
    }
    var hex = s.match(/^#([0-9A-Fa-f]{6})([0-9A-Fa-f]{2})?$/)
    if (!hex) return fallback
    var h = hex[1]
    return Qt.rgba(
      parseInt(h.substr(0, 2), 16) / 255,
      parseInt(h.substr(2, 2), 16) / 255,
      parseInt(h.substr(4, 2), 16) / 255,
      hex[2] ? parseInt(hex[2], 16) / 255 : 1)
  }

  function resolveStateColor(token, foreground, accent, urgent, fallback) {
    var fb = fallback || foreground || ThemeStore.foreground
    var s = String(token || "").replace(/^\s+|\s+$/g, "")
    var role = s.toLowerCase()
    if (role === "foreground" || role === "text") return foreground || ThemeStore.foreground
    if (role === "accent") return accent || ThemeStore.accent
    if (role === "urgent") return urgent || ThemeStore.urgent
    if (role === "background") return ThemeStore.background
    if (role === "transparent") return Qt.rgba(0, 0, 0, 0)
    return colorFromHex(s, fb)
  }

  function normalStateColor(foreground, accent, urgent) {
    return resolveStateColor(normalColorToken, foreground, accent, urgent, foreground || ThemeStore.foreground)
  }

  function hoverStateColor(foreground, accent, urgent) {
    return resolveStateColor(hoverColorToken, foreground, accent, urgent, foreground || ThemeStore.foreground)
  }

  function selectedStateColor(foreground, accent, urgent) {
    return resolveStateColor(selectedColorToken, foreground, accent, urgent, foreground || ThemeStore.foreground)
  }

  function pressedStateColor(foreground, accent, urgent) {
    return resolveStateColor(pressedColorToken, foreground, accent, urgent, hoverStateColor(foreground, accent, urgent))
  }

  function focusStateColor(foreground, accent, urgent) {
    var role = String(focusColorToken || "").replace(/^\s+|\s+$/g, "").toLowerCase()
    if (role === "hover" || role === "hover-cursor" || role === "inherit")
      return hoverStateColor(foreground, accent, urgent)
    return resolveStateColor(focusColorToken, foreground, accent, urgent, hoverStateColor(foreground, accent, urgent))
  }

  function selectionStateColor(foreground, accent, urgent) {
    return resolveStateColor(selectionColorToken, foreground, accent, urgent, foreground || ThemeStore.foreground)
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

  function controlFill(focused, hot, foreground, accent) {
    if (focused) return focusFillFor(foreground, accent)
    if (hot) return hoverFillFor(foreground, accent)
    return normalFillFor(foreground, accent)
  }

  function controlBorder(focused, hot, foreground, accent) {
    if (focused) return focusBorderFor(foreground, accent)
    if (hot) return hoverBorderFor(foreground, accent)
    return normalBorderFor(foreground, accent)
  }

  function controlBorderWidth(focused, hot) {
    if (focused) return focusBorderWidth
    if (hot) return hoverBorderWidth
    return normalBorderWidth
  }

  readonly property color normalFill: normalFillFor(ThemeStore.foreground, ThemeStore.accent, ThemeStore.urgent)
  readonly property color hoverFill: hoverFillFor(ThemeStore.foreground, ThemeStore.accent, ThemeStore.urgent)
  readonly property color selectedFill: selectedFillFor(ThemeStore.foreground, ThemeStore.accent, ThemeStore.urgent)
  readonly property color pressedFill: pressedFillFor(ThemeStore.foreground, ThemeStore.accent, ThemeStore.urgent)
  readonly property color focusFillColor: focusFillFor(ThemeStore.foreground, ThemeStore.accent, ThemeStore.urgent)
  readonly property color normalBorderColor: normalBorderFor(ThemeStore.foreground, ThemeStore.accent, ThemeStore.urgent)
  readonly property color hoverBorderColor: hoverBorderFor(ThemeStore.foreground, ThemeStore.accent, ThemeStore.urgent)
  readonly property color selectedBorderColor: selectedBorderFor(ThemeStore.foreground, ThemeStore.accent, ThemeStore.urgent)
  readonly property color focusBorderColor: focusBorderFor(ThemeStore.foreground, ThemeStore.accent, ThemeStore.urgent)
  readonly property color selectedAccentFill: Util.alpha(ThemeStore.accent, selectedFillAlpha)
  readonly property color selectionFill: selectionFillFor(ThemeStore.foreground, ThemeStore.accent, ThemeStore.urgent)

  property real uiScale: 1.0
  property real spacingScale: 1.0
  property bool spacingScaleWithFont: true
  property var spacingOverrides: ({})
  readonly property real effectiveSpacingScale: spacingScale * (spacingScaleWithFont ? fontScale : uiScale)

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

  function spacingToken(key, fallback) {
    var v = spacingOverrides[key]
    var n = Number(v)
    return (isFinite(n) && n >= 0) ? Math.round(n) : space(fallback)
  }

  readonly property QtObject spacing: QtObject {
    readonly property real scale: root.effectiveSpacingScale
    readonly property int hairline: root.space(1)
    readonly property int xxs: root.spacingToken("xxs", 2)
    readonly property int xs: root.spacingToken("xs", 3)
    readonly property int sm: root.spacingToken("sm", 4)
    readonly property int md: root.spacingToken("md", 6)
    readonly property int lg: root.spacingToken("lg", 8)
    readonly property int xl: root.spacingToken("xl", 10)
    readonly property int xxl: root.spacingToken("xxl", 12)
    readonly property int xxxl: root.spacingToken("xxxl", 14)
    readonly property int huge: root.spacingToken("huge", 18)

    readonly property int controlGap: root.spacingToken("control-gap", 8)
    readonly property int controlPaddingX: root.spacingToken("control-padding-x", 10)
    readonly property int controlPaddingY: root.spacingToken("control-padding-y", 6)
    readonly property int inputPaddingY: root.spacingToken("input-padding-y", 7)
    readonly property int controlHeight: root.spacingToken("control-height", 28)
    readonly property int popupRowHeight: root.spacingToken("popup-row-height", 28)
    readonly property int dropdownWidth: root.spacingToken("dropdown-width", 240)
    readonly property int searchableDropdownWidth: root.spacingToken("searchable-dropdown-width", 260)
    readonly property int numberFieldWidth: root.spacingToken("number-field-width", 120)
    readonly property int searchablePopupMinHeight: root.spacingToken("searchable-popup-min-height", 220)
    readonly property int rowGap: root.spacingToken("row-gap", 8)
    readonly property int rowPaddingX: root.spacingToken("row-padding-x", 12)
    readonly property int labelGap: root.spacingToken("label-gap", 4)
    readonly property int panelGap: root.spacingToken("panel-gap", 14)
    readonly property int panelPadding: root.spacingToken("panel-padding", 18)
    readonly property int popupPadding: root.spacingToken("popup-padding", 14)
  }

  property string fontFamilyOverride: ""
  property string headingFontOverride: ""
  property string bodyFontOverride: ""
  property string monoFontOverride: ""
  property string clockFontOverride: ""
  readonly property string fontFamily: bodyFontOverride.length > 0
    ? bodyFontOverride
    : (fontFamilyOverride.length > 0 ? fontFamilyOverride : resolvedFontFamily)
  readonly property string headingFontFamily: headingFontOverride.length > 0 ? headingFontOverride : fontFamily
  readonly property string bodyFontFamily: fontFamily
  readonly property string monoFontFamily: monoFontOverride.length > 0
    ? monoFontOverride
    : (fontFamilyOverride.length > 0 ? fontFamilyOverride : resolvedFontFamily)
  readonly property string clockFontFamily: clockFontOverride.length > 0 ? clockFontOverride : headingFontFamily
  property string resolvedFontFamily: "JetBrainsMono Nerd Font"
  property string iconFontFamily: "JetBrainsMono Nerd Font"

  property var effectOverrides: ({})

  function effectBool(key, fallback) { return boolToken(effectOverrides[key], fallback) }
  function effectInt(key, fallback) {
    var n = parseInt(effectOverrides[key], 10)
    return isFinite(n) ? n : fallback
  }
  function effectReal(key, fallback) {
    var n = Number(effectOverrides[key])
    return isFinite(n) ? n : fallback
  }
  function effectString(key, fallback) {
    var v = effectOverrides[key]
    if (typeof v !== "string") return fallback
    v = v.replace(/^\s+|\s+$/g, "").toLowerCase()
    return v.length > 0 ? v : fallback
  }

  readonly property QtObject effects: QtObject {
    readonly property bool enabled: root.effectBool("enabled", false)
    readonly property bool animations: root.effectBool("animations", true)
    readonly property int glitchIntervalMs: Math.max(500, root.effectInt("glitch-interval-ms", 5000))
    readonly property int glitchBurstMs: Math.max(120, root.effectInt("glitch-burst-ms", 480))
    readonly property real crtScanlineAlpha: Math.max(0.0, Math.min(0.45, root.effectReal("crt-scanline-alpha", 0.24)))
  }

  function loadStateColor(ratio, normalColor, urgentColor) {
    if (ratio >= 0.80) return Qt.lighter(urgentColor, 1.25)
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
    return effectString(componentId + "-glitch", "none")
  }

  function componentCrtMode(componentId) {
    if (!effects.enabled || !effects.animations || !componentId) return "off"
    var raw = effectString(componentId + "-crt", "")
    if (raw === "off" || raw === "none" || raw === "false") return "off"
    if (raw === "burst" || raw === "fulltime") return raw
    return componentGlitchMode(componentId) === "combo" ? "burst" : "off"
  }

  function componentHasEffect(componentId, fx) {
    var mode = componentGlitchMode(componentId)
    return mode === fx || mode === "combo"
  }

  property int fontBaseSize: 14
  property var fontOverrides: ({})
  property var barOverrides: ({})
  property bool barScaleWithFont: true
  readonly property real fontScale: Math.max(0.25, (fontBaseSize / 12) * uiScale)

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

  function fontPx(mult) {
    return Math.max(1, Math.round(fontBaseSize * uiScale * mult))
  }

  function fontToken(key, fallback) {
    var v = fontOverrides[key]
    var n = Number(v)
    return (isFinite(n) && n > 0) ? Math.max(1, Math.round(n * uiScale)) : fallback
  }

  function barToken(key, fallback) {
    var v = barOverrides[key]
    var n = Number(v)
    var base = (isFinite(n) && n > 0) ? n : fallback
    base *= (barScaleWithFont ? fontScale : uiScale)
    return Math.max(1, Math.round(base))
  }

  function boolToken(value, fallback) {
    if (value === undefined || value === null) return fallback
    var s = String(value).replace(/^\s+|\s+$/g, "").toLowerCase()
    if (s === "true" || s === "1" || s === "yes" || s === "on") return true
    if (s === "false" || s === "0" || s === "no" || s === "off") return false
    return fallback
  }

  readonly property string menuFontFamily: {
    var override = Quickshell.env("HYPRVIBE_MENU_FONT")
    return (override && override.length > 0) ? override : fontFamily
  }

  readonly property QtObject font: QtObject {
    readonly property string family: root.fontFamily
    readonly property string headingFamily: root.headingFontFamily
    readonly property string bodyFamily: root.bodyFontFamily
    readonly property string monoFamily: root.monoFontFamily
    readonly property string clockFamily: root.clockFontFamily
    readonly property string iconFamily: root.iconFontFamily
    readonly property string resolvedFamily: root.resolvedFontFamily
    readonly property string menuFamily: root.menuFontFamily
    readonly property int baseSize: root.fontBaseSize

    readonly property int caption:      root.fontToken("caption",       root.fontPx(0.833))
    readonly property int bodySmall:    root.fontToken("body-small",    root.fontPx(0.917))
    readonly property int body:         root.fontToken("body",          root.fontPx(1.0))
    readonly property int subtitle:     root.fontToken("subtitle",      root.fontPx(1.083))
    readonly property int title:        root.fontToken("title",         root.fontPx(1.167))
    readonly property int heading:      root.fontToken("heading",       root.fontPx(1.333))
    readonly property int display:      root.fontToken("display",       root.fontPx(2.0))
    readonly property int displayLarge: root.fontToken("display-large", root.fontPx(2.333))

    readonly property int iconSmall:    root.fontToken("icon-small",    bodySmall)
    readonly property int icon:         root.fontToken("icon",          title)
    readonly property int iconLarge:    root.fontToken("icon-large",    root.fontPx(1.5))
  }

  readonly property QtObject bar: QtObject {
    readonly property int sizeHorizontal: root.barToken("size-horizontal", 26)
    readonly property int sizeVertical:   root.barToken("size-vertical",   28)
    readonly property int iconSlot:       root.barToken("icon-slot",       25)
    readonly property int iconCanvas:     root.barToken("icon-canvas",     20)
    readonly property int iconFont:       root.barToken("icon-font",       14)
    readonly property int statusSlot:     root.barToken("status-slot",     21)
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

  function syncDunstCornerRadius(forceWrite) {
    if (!forceWrite && !_hyprQueriedOnce) return
    if (forceWrite) {
      _dunstSyncTimer.stop()
      _flushDunstCornerRadius()
    } else {
      _dunstSyncTimer.restart()
    }
  }

  function _flushDunstCornerRadius() {
    var r = Math.max(0, Math.round(Number(root.cornerRadius) || 0))
    var pb = r > 0 ? Math.min(r, 4) : 0
    var basePx = Math.max(10, Math.round(Number(root.fontBaseSize) || 14))
    var ptSize = Math.max(8, Math.min(18, Math.floor((basePx * 3 + 2) / 4)))
    var fontName = String(root.bodyFontFamily || root.resolvedFontFamily || "JetBrainsMono Nerd Font")
      .replace(/[\r\n\t]+/g, " ").trim()
    if (!fontName) fontName = "JetBrainsMono Nerd Font"
    var nextCfg = "[global]\n    corner_radius = " + r
      + "\n    progress_bar_corner_radius = " + pb
      + "\n    font = " + fontName + " " + ptSize + "\n"
    var prevCfg = SystemCore.readFileText(root.dunstOverridePath)
    if (prevCfg === nextCfg) return
    var dir = root.dunstOverridePath.replace(/\/[^\/]+$/, "")
    SystemCore.ensureDir(dir)
    if (SystemCore.writeFileAtomic(root.dunstOverridePath, nextCfg)) {
      if (dunstReloadProc.running) {
        _dunstReloadQueued = true
      } else {
        dunstReloadProc.running = true
      }
    }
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
    if (root._refreshQueued) {
      root._refreshQueued = false
      Qt.callLater(function() { hyprctlBatchProc.running = true })
      return
    }
    var txt = String(raw || "")
    var chunks = txt.match(/\{[^{}]*\}/g) || []
    for (var i = 0; i < chunks.length; i++) {
      try {
        _applyOptionObj(JSON.parse(chunks[i]))
      } catch (e) {
      }
    }
    _hyprQueriedOnce = true
    syncDunstCornerRadius(false)
  }

  function applyShellValues(values) {
    var fontOut = {}
    var barOut = {}
    var styleOut = {}
    var spacingOut = {}
    var effectsOut = {}
    var nextBase = 14
    var nextFontFamily = ""
    var nextHeadingFamily = ""
    var nextBodyFamily = ""
    var nextMonoFamily = ""
    var nextClockFamily = ""
    var nextUiScale = 1.0
    var nextSpacingScale = 1.0
    var nextSpacingScaleWithFont = true
    var nextBarScaleWithFont = true
    var v = values || {}
    for (var fullKey in v) {
      var dot = fullKey.indexOf(".")
      if (dot < 0) continue
      var section = fullKey.substr(0, dot)
      var key = fullKey.substr(dot + 1)
      var raw = v[fullKey]
      if (section === "ui") {
        if (key === "scale") {
          var uval = parseFloat(raw)
          if (isFinite(uval)) nextUiScale = Math.max(0.5, Math.min(2.5, uval))
        }
      } else if (section === "font") {
        if (key === "family") {
          nextFontFamily = String(raw || "").replace(/^\s+|\s+$/g, "")
        } else if (key === "heading-family") {
          nextHeadingFamily = String(raw || "").replace(/^\s+|\s+$/g, "")
        } else if (key === "body-family") {
          nextBodyFamily = String(raw || "").replace(/^\s+|\s+$/g, "")
        } else if (key === "mono-family") {
          nextMonoFamily = String(raw || "").replace(/^\s+|\s+$/g, "")
        } else if (key === "clock-family") {
          nextClockFamily = String(raw || "").replace(/^\s+|\s+$/g, "")
        } else {
          var ival = parseInt(raw, 10)
          if (!isFinite(ival)) continue
          if (key === "base-size") nextBase = ival
          else fontOut[key] = ival
        }
      } else if (section === "bar") {
        if (key === "scale-with-font") {
          nextBarScaleWithFont = boolToken(raw, nextBarScaleWithFont)
        } else if (key === "size-horizontal" || key === "size-vertical" || key === "icon-slot" || key === "icon-canvas" || key === "icon-font" || key === "status-slot") {
          var b = parseInt(raw, 10)
          if (isFinite(b)) barOut[key] = b
        }
      } else if (section === "spacing") {
        if (key === "scale-with-font") {
          nextSpacingScaleWithFont = boolToken(raw, nextSpacingScaleWithFont)
        } else {
          var fval = parseFloat(raw)
          if (!isFinite(fval)) continue
          if (key === "scale") nextSpacingScale = fval
          else spacingOut[key] = fval
        }
      } else if (section === "effects") {
        effectsOut[key] = raw
      } else if (section === "controls" || section === "style") {
        styleOut[key] = raw
      }
    }
    if (!isFinite(nextBase) || nextBase < 1) nextBase = 1
    if (!isFinite(nextUiScale) || nextUiScale <= 0) nextUiScale = 1.0
    if (!isFinite(nextSpacingScale) || nextSpacingScale < 0) nextSpacingScale = 1.0
    uiScale = nextUiScale
    spacingScale = nextSpacingScale
    spacingScaleWithFont = nextSpacingScaleWithFont
    fontBaseSize = nextBase
    fontFamilyOverride = nextFontFamily
    headingFontOverride = nextHeadingFamily
    bodyFontOverride = nextBodyFamily
    monoFontOverride = nextMonoFamily
    clockFontOverride = nextClockFamily
    fontOverrides = fontOut
    barOverrides = barOut
    barScaleWithFont = nextBarScaleWithFont
    spacingOverrides = spacingOut
    effectOverrides = effectsOut
    styleOverrides = styleOut
  }

  property Process hyprctlBatchProc: Process {
    id: hyprctlBatchProc
    command: ["hyprctl", "-j", "--batch", "getoption decoration:rounding; getoption decoration:rounding_power; getoption general:gaps_out; getoption general:border_size"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyHyprBatchJson(text)
    }
  }

  property Process dunstReloadProc: Process {
    id: dunstReloadProc
    command: ["dunstctl", "reload"]
    onExited: {
      if (root._dunstReloadQueued) {
        root._dunstReloadQueued = false
        dunstReloadProc.running = true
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
    onLoaded: root.resolveFontFamily()
    onLoadFailed: root.resolveFontFamily()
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
    onLoaded: refreshTimer.restart()
    onLoadFailed: refreshTimer.restart()
  }

  Component.onCompleted: {
    refresh()
    resolveFontFamily()
  }
}

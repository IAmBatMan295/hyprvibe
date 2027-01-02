pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import HyprVibeLauncher
import "."
import "BorderGeometry.js" as Geometry

// Central color palette & TOML override store for HyprVibe Quickshell surfaces.
// Merges ~/.local/state/hyprvibe/current/shell.toml (theme base + active per-theme overrides)
// and ~/.config/hyprvibe/global-shell.toml.
QtObject {
  id: root

  readonly property string home: Quickshell.env("HOME")
  readonly property string stateHome: home + "/.local/state"
  readonly property string currentThemePath: stateHome + "/hyprvibe/current"

  property string mode: "dark"
  readonly property bool isLight: mode === "light"

  property color foreground: "#cacccc"
  property color brightForeground: foreground
  property color background: "#101315"
  property color selection: "#262626"
  property color accent: "#cacccc"
  property color accentAlt: accent
  property color urgent: "#a55555"
  property color muted: "#707880"

  // Semantic roles (loaded from colors.toml, with mode-aware fallbacks)
  property color surface: background
  property color surfaceSunken: background
  property color surfaceRaised: selection
  property color title: brightForeground
  property color textSubtle: muted
  property color textDisabled: muted
  property color border: surfaceRaised
  property color borderFocused: accent
  property color divider: muted
  property color accentText: "#000000"
  property color selectionText: brightForeground
  property color success: "#a6e3a1"
  property color warning: "#f9e2af"
  property color error: urgent
  property color info: "#89dceb"

  function emphasize(c, factor) {
    var f = (factor !== undefined) ? Number(factor) : 1.15
    return root.isLight ? Qt.darker(c, f) : Qt.lighter(c, f)
  }

  function dimColor(c, factor) {
    var f = (factor !== undefined) ? Number(factor) : 1.25
    return root.isLight ? Qt.lighter(c, f) : Qt.darker(c, f)
  }

  function _contrastText(hexColor, darkHex, lightHex) {
    function relLum(raw) {
      var h = String(raw || "").replace(/^#/, "")
      if (!/^[0-9a-fA-F]{6}$/.test(h)) return -1
      function lin(off) {
        var c = parseInt(h.substr(off, 2), 16) / 255.0
        return c <= 0.03928 ? (c / 12.92) : Math.pow((c + 0.055) / 1.055, 2.4)
      }
      return 0.2126 * lin(0) + 0.7152 * lin(2) + 0.0722 * lin(4)
    }
    var lb = relLum(hexColor), ld = relLum(darkHex), ll = relLum(lightHex)
    if (lb < 0 || ld < 0 || ll < 0) return lightHex
    var crDark = (Math.max(lb, ld) + 0.05) / (Math.min(lb, ld) + 0.05)
    var crLight = (Math.max(lb, ll) + 0.05) / (Math.min(lb, ll) + 0.05)
    return crDark >= crLight ? darkHex : lightHex
  }

  function _blendHex(fgHex, bgHex, fgWeight) {
    var a = String(fgHex || "").replace(/^#/, "")
    var b = String(bgHex || "").replace(/^#/, "")
    if (!/^[0-9a-fA-F]{6}$/.test(a) || !/^[0-9a-fA-F]{6}$/.test(b)) return bgHex
    var w = Math.max(0, Math.min(1, Number(fgWeight)))
    var r = Math.round(parseInt(a.substr(0, 2), 16) * w + parseInt(b.substr(0, 2), 16) * (1 - w))
    var g = Math.round(parseInt(a.substr(2, 2), 16) * w + parseInt(b.substr(2, 2), 16) * (1 - w))
    var bl = Math.round(parseInt(a.substr(4, 2), 16) * w + parseInt(b.substr(4, 2), 16) * (1 - w))
    function h2(n) { var s = n.toString(16); return s.length < 2 ? "0" + s : s }
    return "#" + h2(r) + h2(g) + h2(bl)
  }
  property var paletteColors: [
    "#cc241d", "#98971a", "#d79921", "#458588", "#b16286", "#689d6a",
    "#fb4934", "#b8bb26", "#fabd2f", "#83a598", "#d3869b", "#8ec07c"
  ]
  readonly property int iconThemeGeneration: SystemCore.iconThemeGeneration

  property var themeShellValues: ({})
  property var globalShellValues: ({})
  property var shellValues: ({})

  function _pickParsed(keys, parser, fallback) {
    var list = Array.isArray(keys) ? keys : [keys]
    for (var i = 0; i < list.length; ++i) {
      var v = shellValues[list[i]]
      if (v === undefined || v === null) continue
      var s = String(v).trim()
      if (s.length === 0) continue
      var parsed = parser(v, s)
      if (parsed !== undefined) return parsed
    }
    return fallback
  }

  function firstSetValue(keys) {
    return _pickParsed(keys, function(_v, s) { return s }, undefined)
  }

  function pick(key, fallback) {
    var v = shellValues[key]
    return (typeof v === "string" && v.length > 0) ? v : fallback
  }

  // Typed cascade helpers shared across Style, Border, Frontend.Styles, and Launcher.
  // First matching valid key in `keys` wins, so callers pass [scopedKey, globalKey, fallbackKey].
  function valStr(keys, fallback) {
    return _pickParsed(keys, function(_v, s) { return s }, fallback)
  }

  function valInt(keys, fallback) {
    return _pickParsed(keys, function(_v, s) {
      var n = parseInt(s, 10)
      return isFinite(n) ? n : undefined
    }, fallback)
  }

  function valReal(keys, fallback) {
    return _pickParsed(keys, function(_v, s) {
      var n = Number(s)
      return isFinite(n) ? n : undefined
    }, fallback)
  }

  function valBool(keys, fallback) {
    return _pickParsed(keys, function(_v, s) {
      var low = s.toLowerCase()
      if (low === "true" || low === "1" || low === "yes" || low === "on") return true
      if (low === "false" || low === "0" || low === "no" || low === "off") return false
      return undefined
    }, fallback)
  }

  function firstColorToken(value) {
    var parts = String(value || "").replace(/^\s+|\s+$/g, "").split(/\s+/)
    for (var i = 0; i < parts.length; i++) {
      if (!parts[i].match(/^-?\d+(?:\.\d+)?deg$/)) return parts[i]
    }
    return value
  }

  // Single canonical role + hex/rgb/rgba/0x color resolver (B-20 safe: returns Qt.rgba in QML).
  function resolveColor(value, fallback, opacity, opts) {
    var a = (opacity === undefined || opacity === null) ? 1 : Geometry.clampAlpha(opacity)
    if (value && typeof value === "object" && value.r !== undefined) {
      var ca = (value.a === undefined ? 1 : value.a) * a
      if (typeof Qt !== "undefined" && Qt.rgba) return Qt.rgba(value.r, value.g, value.b, ca)
      return Geometry.qmlHexColor(
        Geometry.padHex(value.r * 255) + Geometry.padHex(value.g * 255) + Geometry.padHex(value.b * 255),
        ca * 255
      )
    }
    var followShell = !!(opts && opts.followShell)
    var allowUnknown = !!(opts && opts.allowUnknown)
    var allowMuted = !(opts && opts.noMuted)
    var token = followShell ? firstColorToken(value) : value
    var s = String(token || "").replace(/^\s+|\s+$/g, "")
    var role = s.toLowerCase()
    if (followShell) {
      var seen = (opts && opts._seen) || ({})
      if (root.shellValues[role] && root.shellValues[role] !== token && !seen[role]) {
        seen[role] = true
        return resolveColor(root.shellValues[role], fallback, a, { followShell: true, _seen: seen })
      }
    }
    if (role === "foreground" || role === "text") return resolveColor((opts && opts.foreground) || root.foreground, fallback, a)
    if (role === "accent") return resolveColor((opts && opts.accent) || root.accent, fallback, a)
    if (role === "urgent") return resolveColor((opts && opts.urgent) || root.urgent, fallback, a)
    if (allowMuted && role === "muted") return resolveColor((opts && opts.muted) || root.muted, fallback, a)
    if (role === "background") return resolveColor(root.background, fallback, a)
    if (role === "transparent") return (opts && opts.transparentString) ? "transparent" : Qt.rgba(0, 0, 0, 0)

    var color = Geometry.canonicalColor(s, a)
    if (typeof color === "string" && color === s) {
      if (allowUnknown) return color
      if (followShell && s.charAt(0) === "#") return color
      return fallback
    }
    return color
  }

  function composed(colorKey, alphaKey, colorFallback, alphaFallback) {
    return Util.alpha(
      resolveColor(pick(colorKey, colorFallback), colorFallback, 1, { followShell: true }),
      Util.clampAlpha(valReal(alphaKey, alphaFallback))
    )
  }

  function colorFrom(keys, fallbackColor) {
    return _pickParsed(keys, function(v) {
      return (typeof v === "string") ? resolveColor(v, fallbackColor, 1, { followShell: true }) : undefined
    }, fallbackColor)
  }

  function composedFrom(colorKeys, alphaKeys, fallbackColor, fallbackAlpha) {
    var c = colorFrom(colorKeys, fallbackColor)
    var a = Util.clampAlpha(valReal(alphaKeys, fallbackAlpha))
    return Util.alpha(c, a)
  }

  function surfaceBackground(colorKeys, alphaKeys, fallbackAlpha) {
    var defAlpha = (fallbackAlpha !== undefined) ? fallbackAlpha : 0.85
    var aList = Array.isArray(alphaKeys) ? alphaKeys : [alphaKeys]
    var primaryAlphaKey = aList.length > 0 ? aList[0] : ""
    var hasExplicit = primaryAlphaKey !== "" && shellValues[primaryAlphaKey] !== undefined
    var raw = composedFrom(colorKeys, aList, root.surface, defAlpha)
    return (hasExplicit || raw.a < 0.999) ? raw : Util.alpha(raw, defAlpha)
  }

  readonly property QtObject bar: QtObject {
    property color background: root.composed("bar.background", "bar.background-alpha", root.background, 1.0)
    property color text: root.resolveColor(root.pick("bar.text", root.foreground), root.foreground, 1, { followShell: true })
    property color active: root.resolveColor(root.pick("bar.active", root.urgent), root.urgent, 1, { followShell: true })
  }
  readonly property QtObject popups: QtObject {
    property color background: root.composed("popups.background", "popups.background-alpha", root.background, 1.0)
    property color border: root.composed("popups.border", "popups.border-alpha", root.accent, 1.0)
  }
  readonly property QtObject tooltip: QtObject {
    property color background: root.composed("tooltip.background", "tooltip.background-alpha", root.background, 1.0)
    property color text: root.resolveColor(root.pick("tooltip.text", root.foreground), root.foreground, 1, { followShell: true })
    property color border: root.composed("tooltip.border", "tooltip.border-alpha", root.foreground, 1.0)
  }
  readonly property QtObject menu: QtObject {
    property color selectedBackground: root.composed("menu.selected-background", "menu.selected-background-alpha", root.foreground, 0.08)
  }
  readonly property QtObject polkit: QtObject {
    property color background: root.surfaceBackground(["polkit.background"], ["polkit.background-alpha"], 0.85)
    property color text: root.colorFrom(["polkit.text"], root.foreground)
    property color textError: root.colorFrom(["polkit.text-error"], root.error)
    property color border: root.composedFrom(["polkit.border"], ["polkit.border-alpha"], root.borderFocused, 1.0)
    property color borderError: root.colorFrom(["polkit.border-error"], root.error)
    property color scrim: root.composedFrom(["polkit.scrim"], ["polkit.scrim-alpha"], root.surfaceSunken, 0.5)
    property color accent: root.colorFrom(["polkit.accent"], root.accent)
  }

  property string _lastColorsRaw: ""
  property bool _colorsLoadedOnce: false
  property string _lastShellRaw: ""
  property bool _shellLoadedOnce: false
  property string _lastGlobalShellRaw: ""
  property bool _globalShellLoadedOnce: false

  function loadColors(raw) {
    var s = String(raw || "")
    if (_colorsLoadedOnce && s === _lastColorsRaw) return
    _colorsLoadedOnce = true
    _lastColorsRaw = s
    var lines = s.split("\n")
    var foundAccent = false
    var foundMuted = false
    var foundBrightFg = false
    var loadedForeground = false
    var loadedBackground = false
    var color0Value = ""
    var color1Value = ""
    var color4Value = ""
    var color7Value = ""
    var color8Value = ""
    var foundRed = false
    var slotValues = {}
    var modeMatch = s.match(/^\s*mode\s*=\s*["']?(light|dark)["']?/mi)
    var nextMode = modeMatch ? modeMatch[1].toLowerCase() : "dark"
    mode = nextMode
    for (var i = 0; i < lines.length; i++) {
      var match = lines[i].match(/^\s*([A-Za-z0-9_-]+)\s*=\s*["']?(#[0-9A-Fa-f]{6})/)
      if (!match) continue
      slotValues[match[1]] = match[2]
      if (match[1] === "foreground") { foreground = match[2]; loadedForeground = true }
      else if (match[1] === "bright_foreground") { brightForeground = match[2]; foundBrightFg = true }
      else if (match[1] === "background") { background = match[2]; loadedBackground = true }
      else if (match[1] === "accent") { accent = match[2]; foundAccent = true }
      else if (match[1] === "muted") { muted = match[2]; foundMuted = true }
      else if (match[1] === "color0") color0Value = match[2]
      else if (match[1] === "color1") color1Value = match[2]
      else if (match[1] === "color4") color4Value = match[2]
      else if (match[1] === "color7") color7Value = match[2]
      else if (match[1] === "color8") color8Value = match[2]
      else if (match[1] === "red") { urgent = match[2]; foundRed = true }
    }
    if (!loadedBackground && color0Value.length > 0) background = color0Value
    if (!loadedForeground && color7Value.length > 0) foreground = color7Value
    if (!foundAccent && color4Value.length > 0) accent = color4Value
    if (!foundMuted) muted = color8Value.length > 0 ? color8Value : foreground
    if (!foundRed) urgent = color1Value.length > 0 ? color1Value : "#cc241d"

    var bgHex = String(background)
    var accHex = String(accent)
    var mutHex = String(muted)
    var selHex = slotValues["selection"] || slotValues["lighter_background"] || bgHex
    var darkBgHex = slotValues["dark_background"] || slotValues["darker_background"] || bgHex
    var darkerBgHex = slotValues["darker_background"] || darkBgHex
    var lighterBgHex = slotValues["lighter_background"] || selHex
    var darkFgHex = slotValues["dark_foreground"] || mutHex
    var rawBrightFg = slotValues["bright_foreground"] || ""
    var fgHexLower = String(foreground).toLowerCase()
    var nextTitle = slotValues["title"] || (foundBrightFg ? rawBrightFg : String(root.emphasize(foreground, 1.12)))

    selection = selHex
    surface = slotValues["surface"] || bgHex
    surfaceSunken = slotValues["surface_sunken"] || (nextMode === "light" ? darkBgHex : darkerBgHex)
    surfaceRaised = slotValues["surface_raised"] || lighterBgHex
    title = nextTitle
    // Keep bright_foreground when explicitly set distinct from foreground (matches bin/lib/theme_compile.py)
    brightForeground = (rawBrightFg.length > 0 && rawBrightFg.toLowerCase() !== fgHexLower) ? rawBrightFg : nextTitle
    textSubtle = slotValues["text_subtle"] || mutHex
    textDisabled = slotValues["text_disabled"] || darkFgHex
    border = slotValues["border"] || String(surfaceRaised)
    borderFocused = slotValues["border_focused"] || accHex
    accentAlt = slotValues["accent_alt"] || accHex

    var darkInk = (nextMode === "light") ? String(title) : String(surfaceSunken)
    var lightInk = (nextMode === "light") ? String(surface) : String(title)
    accentText = slotValues["on_accent"] || _contrastText(accHex, darkInk, lightInk)
    selectionText = slotValues["on_selection"] || _contrastText(selHex, darkInk, lightInk)
    divider = slotValues["divider"] || _blendHex(String(textSubtle), String(surface), 0.34)

    success = slotValues["success"] || slotValues["green"] || "#98971a"
    warning = slotValues["warning"] || slotValues["yellow"] || "#d79921"
    error = slotValues["error"] || slotValues["red"] || slotValues["color1"] || String(urgent)
    info = slotValues["info"] || slotValues["cyan"] || "#689d6a"

    var chromKeys = [
      "red", "green", "yellow", "blue", "magenta", "cyan", "orange",
      "bright_red", "bright_green", "bright_yellow", "bright_blue", "bright_magenta", "bright_cyan",
      "color1", "color2", "color3", "color4", "color5", "color6",
      "color9", "color10", "color11", "color12", "color13", "color14"
    ]
    var collected = []
    var seenHex = {}
    for (var k = 0; k < chromKeys.length; k++) {
      var hx = slotValues[chromKeys[k]]
      if (!hx) continue
      var low = hx.toLowerCase()
      if (low === "#000000" || low === "#ffffff" || seenHex[low]) continue
      seenHex[low] = true
      collected.push(hx)
    }
    if (collected.length === 0) collected.push(accent)
    paletteColors = collected
    SystemCore.syncIconTheme()
  }

  function parseShell(raw) {
    return SystemCore.parseShellToml(String(raw || ""))
  }

  function _mapsEqual(a, b) {
    var countA = 0
    for (var ka in a) {
      countA += 1
      if (a[ka] !== b[ka]) return false
    }
    var countB = 0
    for (var kb in b) countB += 1
    return countA === countB
  }

  function mergeShell() {
    var merged = {}
    for (var tk in themeShellValues) merged[tk] = themeShellValues[tk]
    for (var gk in globalShellValues) merged[gk] = globalShellValues[gk]
    if (!_mapsEqual(merged, shellValues)) shellValues = merged
  }

  function loadShell(raw) {
    var s = String(raw || "")
    if (_shellLoadedOnce && s === _lastShellRaw) return
    _shellLoadedOnce = true
    _lastShellRaw = s
    themeShellValues = parseShell(s)
    mergeShell()
  }

  function loadGlobalShell(raw) {
    var s = String(raw || "")
    if (_globalShellLoadedOnce && s === _lastGlobalShellRaw) return
    _globalShellLoadedOnce = true
    _lastGlobalShellRaw = s
    globalShellValues = parseShell(s)
    mergeShell()
  }

  property FileView colorsFile: FileView {
    id: colorsFile
    path: root.currentThemePath + "/colors.toml"
    watchChanges: true
    printErrors: false
    onLoaded: root.loadColors(text())
    onFileChanged: reload()
  }
  property FileView shellFile: FileView {
    id: shellFile
    path: root.currentThemePath + "/shell.toml"
    watchChanges: true
    printErrors: false
    onLoaded: root.loadShell(text())
    onFileChanged: reload()
    onLoadFailed: root.loadShell("")
  }
  property FileView globalShellFile: FileView {
    id: globalShellFile
    path: root.home + "/.config/hyprvibe/global-shell.toml"
    watchChanges: true
    printErrors: false
    onLoaded: root.loadGlobalShell(text())
    onFileChanged: reload()
    onLoadFailed: root.loadGlobalShell("")
  }
}

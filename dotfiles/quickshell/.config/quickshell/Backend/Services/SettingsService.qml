pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import HyprVibeLauncher
import "../Config"

// Central staged-configuration & non-destructive apply service for Settings GUI:
// - Routes shell.toml & hypr-overrides.lua keys cleanly across Global, Quickshell, and Hyprland sub-sections
// - Per-subsection edits mutate temporary draft* state (discarded on exit/close)
// - Save commits active subsection delta into staged pending* state
// - Apply writes atomically (shell.toml, user-shell.json, hypr-overrides.lua) & reloads safely without killing apps
QtObject {
  id: root

  readonly property string home: Quickshell.env("HOME")
  readonly property string userShellPath: home + "/.config/hyprvibe/shell.toml"
  readonly property string hyprOverridesPath: home + "/.config/hyprvibe/hypr-overrides.lua"
  readonly property string currentThemePath: home + "/.local/state/hyprvibe/current/theme.name"
  readonly property string repoThemesDir: Quickshell.env("HYPRVIBE_THEMES_DIR") || (home + "/hyprvibe/themes")
  readonly property string userThemesDir: home + "/.config/hyprvibe/themes"

  property var themes: []
  property string currentTheme: ""
  property bool _fontsLoaded: false
  property var fontFamilies: ["JetBrainsMono Nerd Font", "monospace"]
  property var userShellOverrides: ({})
  property var committedBarConfig: Util.cloneJson(ShellConfig.builtinShellConfig.bar)
  property var hyprState: SystemCore.defaultHyprOverrides()

  property string pendingTheme: ""
  property var pendingShellOverrides: ({})
  property var pendingBarConfig: Util.cloneJson(ShellConfig.builtinShellConfig.bar)
  property var pendingHyprState: SystemCore.defaultHyprOverrides()
  property bool _hasPendingBaseline: false

  property string activeSectionId: "global_theme"
  property string draftTheme: ""
  property var draftShellOverrides: ({})
  property var draftBarConfig: Util.cloneJson(ShellConfig.builtinShellConfig.bar)
  property var draftHyprState: SystemCore.defaultHyprOverrides()

  property var pendingItems: []
  readonly property int pendingCount: pendingItems.length
  readonly property bool hasPendingChanges: pendingItems.length > 0
  property bool applying: false
  property string applyStatus: ""
  property string applyError: ""
  property var _applySnapshot: null
  property string _procErrText: ""
  property string _stashedClockFormat: ""

  readonly property var builtInWidgets: [
    { id: "hyprvibe.media", label: "Media", region: "left" },
    { id: "hyprvibe.workspaces", label: "Workspaces", region: "left" },
    { id: "hyprvibe.clock", label: "Clock", region: "center" },
    { id: "hyprvibe.cpu", label: "CPU", region: "right" },
    { id: "hyprvibe.memory", label: "Memory", region: "right" },
    { id: "hyprvibe.audio", label: "Audio", region: "right" },
    { id: "hyprvibe.bluetooth", label: "Bluetooth", region: "right" },
    { id: "hyprvibe.network", label: "Network", region: "right" },
    { id: "hyprvibe.backlight", label: "Backlight", region: "right" },
    { id: "hyprvibe.powerprofile", label: "Power Profile", region: "right" },
    { id: "hyprvibe.power", label: "Battery", region: "right" }
  ]

  readonly property var _sectionNames: ({
    global_theme: "GLOBAL / Theme",
    qs_general: "QUICKSHELL / General",
    qs_bar: "QUICKSHELL / Bar",
    qs_panels: "QUICKSHELL / Panels",
    qs_launcher: "QUICKSHELL / Launcher",
    hypr_appearance: "HYPRLAND / Appearance",
    hypr_behavior: "HYPRLAND / Display & Input"
  })

  readonly property var _hyprBehaviorKeys: ({
    animations_enabled: true,
    vrr: true,
    follow_mouse: true,
    natural_scroll: true
  })

  readonly property var _keyLabels: ({
    "font.family": "Shell font family",
    "font.base-size": "Shell font size",
    "spacing.scale": "Shell spacing scale",
    "corner.radius": "Shell corner radius",
    "effects.animations": "UI animations",
    "effects.enabled": "Visual effects engine",
    "effects.crt-scanline-alpha": "CRT scanline opacity",
    "bar.font-family": "Bar font family",
    "bar.font-size": "Bar text size",
    "bar.size-horizontal": "Horizontal bar height",
    "bar.icon-font": "Bar icon size",
    "panels.font-family": "Panels font family",
    "panels.background-alpha": "Background opacity",
    "panels.padding": "Inner padding",
    "panels.max-height": "Max scroll viewport height",
    "launcher.anchor": "Default screen anchor",
    "launcher.x-offset": "Horizontal offset (X)",
    "launcher.y-offset": "Vertical offset (Y)",
    "launcher.matching": "Matching mode",
    "launcher.animation": "Open animation",
    "launcher.font-family": "Launcher font family",
    "launcher.font-size": "Launcher font size",
    "launcher.border-width": "Card border width",
    "gaps_in": "Inner gaps",
    "gaps_out": "Outer gaps",
    "border_size": "Window border size",
    "rounding": "Window corner rounding",
    "active_opacity": "Active window opacity",
    "inactive_opacity": "Inactive window opacity",
    "blur_enabled": "Compositor blur",
    "blur_size": "Blur radius",
    "blur_passes": "Blur passes",
    "shadow_enabled": "Window shadows",
    "animations_enabled": "Hyprland animations",
    "vrr": "Variable Refresh Rate",
    "follow_mouse": "Mouse focus policy",
    "natural_scroll": "Touchpad natural scroll"
  })

  function normalizeSectionId(secId) {
    var s = String(secId || "").trim().toLowerCase()
    switch (s) {
      case "theme":
      case "global":
      case "global_theme":
        return "global_theme"
      case "general":
      case "qs_general":
        return "qs_general"
      case "bar":
      case "qs_bar":
        return "qs_bar"
      case "panels":
      case "qs_panels":
        return "qs_panels"
      case "launcher":
      case "qs_launcher":
        return "qs_launcher"
      case "hyprland":
      case "appearance":
      case "hypr_appearance":
        return "hypr_appearance"
      case "input":
      case "display":
      case "behavior":
      case "hypr_behavior":
        return "hypr_behavior"
      default:
        return "global_theme"
    }
  }

  function widgetLabel(widgetId) {
    var id = String(widgetId || "")
    for (var i = 0; i < builtInWidgets.length; i++) {
      if (builtInWidgets[i].id === id) return builtInWidgets[i].label
    }
    return id.indexOf("hyprvibe.") === 0 ? id.substr(9) : id
  }

  function shellKeySection(fullKey) {
    var k = String(fullKey || "")
    if (k.indexOf("bar.") === 0) return "qs_bar"
    if (k.indexOf("panels.") === 0) return "qs_panels"
    if (k.indexOf("launcher.") === 0) return "qs_launcher"
    return "qs_general"
  }

  function hyprKeySection(key) {
    return _hyprBehaviorKeys[String(key || "")] ? "hypr_behavior" : "hypr_appearance"
  }

  function _jsonEqual(a, b) {
    return JSON.stringify(a === undefined ? null : a) === JSON.stringify(b === undefined ? null : b)
  }

  function _scalarEqual(a, b) {
    if (a === b) return true
    var sa = String(a === undefined || a === null ? "" : a).trim()
    var sb = String(b === undefined || b === null ? "" : b).trim()
    if (sa === sb) return true
    var la = sa.toLowerCase()
    var lb = sb.toLowerCase()
    if ((sa === "true" || sa === "false" || sb === "true" || sb === "false")) {
      var ab = (la === "true" || la === "1") ? true : ((la === "false" || la === "0") ? false : null)
      var bb = (lb === "true" || lb === "1") ? true : ((lb === "false" || lb === "0") ? false : null)
      if (ab !== null && bb !== null) return ab === bb
    }
    var numRe = /^-?\d+(?:\.\d+)?$/
    if (numRe.test(sa) && numRe.test(sb)) {
      return Math.abs(Number(sa) - Number(sb)) < 1e-6
    }
    return false
  }

  function _shellMapsEqual(m1, m2) {
    var keys = _allShellKeys(m1, m2)
    for (var i = 0; i < keys.length; i++) {
      var k = keys[i]
      var in1 = m1 ? (k in m1) : false
      var in2 = m2 ? (k in m2) : false
      if (in1 !== in2) return false
      if (in1 && !_scalarEqual(m1[k], m2[k])) return false
    }
    return true
  }

  function _allShellKeys(m1, m2) {
    var seen = {}
    var keys = []
    var maps = [m1 || {}, m2 || {}]
    for (var i = 0; i < maps.length; i++) {
      for (var k in maps[i]) {
        if (!seen[k]) { seen[k] = true; keys.push(k) }
      }
    }
    keys.sort()
    return keys
  }

  function _syncDraftFromPending() {
    draftTheme = pendingTheme
    draftShellOverrides = Util.cloneJson(pendingShellOverrides || {})
    draftBarConfig = Util.cloneJson(pendingBarConfig || ShellConfig.builtinShellConfig.bar)
    draftHyprState = Util.cloneJson(pendingHyprState || SystemCore.defaultHyprOverrides())
  }

  function ensureFontFamiliesLoaded() {
    if (root._fontsLoaded) return
    root._fontsLoaded = true
    var fonts = SystemCore.listFontFamilies()
    if (fonts && fonts.length > 0) root.fontFamilies = fonts.slice(0, 120)
  }

  function refreshEnvironment() {
    root.themes = SystemCore.listThemes(repoThemesDir, userThemesDir)

    var shellRaw = SystemCore.readFileText(root.userShellPath)
    root.userShellOverrides = shellRaw ? SystemCore.parseShellToml(shellRaw) : ({})

    var hyprRaw = SystemCore.readFileText(root.hyprOverridesPath)
    root.hyprState = hyprRaw ? SystemCore.parseHyprOverrides(hyprRaw) : SystemCore.defaultHyprOverrides()

    root.committedBarConfig = Util.cloneJson(ShellConfig.barConfig || ShellConfig.builtinShellConfig.bar)
    themeNameFile.reload()

    if (!root._hasPendingBaseline || !root.hasPendingChanges) {
      root.pendingTheme = root.currentTheme
      root.pendingShellOverrides = Util.cloneJson(root.userShellOverrides)
      root.pendingBarConfig = Util.cloneJson(root.committedBarConfig)
      root.pendingHyprState = Util.cloneJson(root.hyprState)
      root._hasPendingBaseline = true
      root._rebuildPendingItems()
    }
    root._syncDraftFromPending()
  }

  function _resolveShellIn(overrideMap, keys, fallback) {
    var base = ThemeStore.themeShellValues || {}
    var ov = overrideMap || {}
    var list = Array.isArray(keys) ? keys : [keys]
    for (var i = 0; i < list.length; ++i) {
      var k = list[i]
      var raw = (k in ov) ? ov[k] : base[k]
      if (raw !== undefined && raw !== null) {
        var s = String(raw).trim()
        if (s.length > 0) return raw
      }
    }
    return fallback
  }

  function draftShellStr(keys, fallback) {
    var v = _resolveShellIn(draftShellOverrides, keys, fallback)
    return v === undefined || v === null ? fallback : String(v).trim()
  }

  function draftShellInt(keys, fallback) {
    var v = _resolveShellIn(draftShellOverrides, keys, undefined)
    if (v === undefined) return fallback
    var n = parseInt(String(v), 10)
    return isFinite(n) ? n : fallback
  }

  function draftShellReal(keys, fallback) {
    var v = _resolveShellIn(draftShellOverrides, keys, undefined)
    if (v === undefined) return fallback
    var n = Number(v)
    return isFinite(n) ? n : fallback
  }

  function draftShellBool(keys, fallback) {
    var v = _resolveShellIn(draftShellOverrides, keys, undefined)
    if (v === undefined || v === null) return fallback
    var low = String(v).trim().toLowerCase()
    if (low === "true" || low === "1" || low === "yes" || low === "on") return true
    if (low === "false" || low === "0" || low === "no" || low === "off") return false
    return fallback
  }

  function draftShellHasKey(fullKey) {
    return !!(draftShellOverrides && (fullKey in draftShellOverrides))
  }

  function _setShellIn(targetMap, fullKey, value) {
    var next = Util.cloneJson(targetMap || {})
    if (value === undefined || value === null || String(value).trim() === "") {
      delete next[fullKey]
    } else {
      next[fullKey] = value
    }
    return next
  }

  function setDraftTheme(slug) {
    var name = String(slug || "").trim()
    if (name) draftTheme = name
  }

  function setDraftShellOverride(fullKey, value) {
    draftShellOverrides = _setShellIn(draftShellOverrides, fullKey, value)
  }

  function setDraftBarField(key, value) {
    var next = Util.cloneJson(draftBarConfig || ShellConfig.builtinShellConfig.bar)
    next[key] = value
    draftBarConfig = next
  }

  function draftHasBarWidget(region, widgetId) {
    return SystemCore.layoutHasWidget(draftBarConfig ? draftBarConfig.layout : null, region, widgetId)
  }

  function toggleDraftBarWidget(region, widgetId, enabled) {
    var next = Util.cloneJson(draftBarConfig || ShellConfig.builtinShellConfig.bar)
    if (widgetId === "hyprvibe.clock" && !enabled) {
      var prevFmt = _clockFormatOf(next)
      if (_barHasClock(next) && prevFmt) _stashedClockFormat = prevFmt
    }
    next.layout = Util.cloneJson(SystemCore.toggleBarWidget(next.layout, region, widgetId, enabled))
    if (widgetId === "hyprvibe.clock" && enabled) {
      var restoreFmt = _stashedClockFormat || _clockFormatOf(committedBarConfig || ShellConfig.builtinShellConfig.bar)
      var ctr = next.layout && Array.isArray(next.layout.center) ? next.layout.center : []
      for (var i = 0; i < ctr.length; i++) {
        if (ctr[i] && ctr[i].id === "hyprvibe.clock" && !ctr[i].format) ctr[i].format = restoreFmt
      }
    }
    draftBarConfig = next
  }

  function moveDraftBarWidget(region, fromIndex, toIndex) {
    var next = Util.cloneJson(draftBarConfig || ShellConfig.builtinShellConfig.bar)
    next.layout = Util.cloneJson(SystemCore.moveBarWidget(next.layout, region, fromIndex, toIndex))
    draftBarConfig = next
  }

  function setDraftClockFormat(fmt) {
    var cleaned = String(fmt || "").trim()
    if (!cleaned) return
    var next = Util.cloneJson(draftBarConfig || ShellConfig.builtinShellConfig.bar)
    var center = next.layout && Array.isArray(next.layout.center) ? next.layout.center : []
    for (var i = 0; i < center.length; i++) {
      if (center[i] && center[i].id === "hyprvibe.clock") center[i].format = cleaned
    }
    draftBarConfig = next
  }

  function draftClockFormat() {
    var list = draftBarConfig && draftBarConfig.layout && Array.isArray(draftBarConfig.layout.center)
      ? draftBarConfig.layout.center
      : []
    for (var i = 0; i < list.length; i++) {
      if (list[i] && list[i].id === "hyprvibe.clock" && list[i].format) return String(list[i].format)
    }
    return "ddd d MMM h:mm AP"
  }

  function setDraftHyprField(key, value) {
    var next = Util.cloneJson(draftHyprState || SystemCore.defaultHyprOverrides())
    next[key] = value
    draftHyprState = next
  }

  function sectionDraftDirty(sectionId) {
    var sec = normalizeSectionId(sectionId || activeSectionId)
    if (sec === "global_theme") return String(draftTheme || "") !== String(pendingTheme || "")
    if (sec === "qs_bar" && !_jsonEqual(draftBarConfig, pendingBarConfig)) return true

    if (sec === "hypr_appearance" || sec === "hypr_behavior") {
      var hKeys = _allShellKeys(draftHyprState, pendingHyprState)
      for (var hi = 0; hi < hKeys.length; hi++) {
        var hk = hKeys[hi]
        if (hyprKeySection(hk) !== sec) continue
        if (!_jsonEqual(draftHyprState[hk], pendingHyprState[hk])) return true
      }
      return false
    }

    var keys = _allShellKeys(draftShellOverrides, pendingShellOverrides)
    for (var i = 0; i < keys.length; i++) {
      var k = keys[i]
      if (shellKeySection(k) !== sec) continue
      if (((k in draftShellOverrides) !== (k in pendingShellOverrides))
          || !_scalarEqual(draftShellOverrides[k], pendingShellOverrides[k])) {
        return true
      }
    }
    return false
  }

  function enterSection(sectionId) {
    activeSectionId = normalizeSectionId(sectionId)
    root._syncDraftFromPending()
  }

  function discardSectionDraft(sectionId) {
    root._syncDraftFromPending()
  }

  function saveSectionDraft(sectionId) {
    var sec = normalizeSectionId(sectionId || activeSectionId)
    if (sec === "global_theme") {
      pendingTheme = draftTheme
    } else if (sec === "qs_bar") {
      pendingBarConfig = Util.cloneJson(draftBarConfig)
    } else if (sec === "hypr_appearance" || sec === "hypr_behavior") {
      var nextHypr = Util.cloneJson(pendingHyprState || SystemCore.defaultHyprOverrides())
      var hKeys = _allShellKeys(draftHyprState, pendingHyprState)
      for (var hi = 0; hi < hKeys.length; hi++) {
        var hk = hKeys[hi]
        if (hyprKeySection(hk) === sec) nextHypr[hk] = draftHyprState[hk]
      }
      pendingHyprState = nextHypr
    }

    var nextOv = Util.cloneJson(pendingShellOverrides || {})
    var keys = _allShellKeys(draftShellOverrides, pendingShellOverrides)
    for (var i = 0; i < keys.length; i++) {
      var k = keys[i]
      if (shellKeySection(k) !== sec) continue
      if (k in draftShellOverrides) nextOv[k] = draftShellOverrides[k]
      else delete nextOv[k]
    }
    pendingShellOverrides = nextOv
    applyError = ""
    applyStatus = ""
    _rebuildPendingItems()
  }

  function resetSectionDraftToDefaults(sectionId) {
    var sec = normalizeSectionId(sectionId || activeSectionId)
    var nextOv = Util.cloneJson(draftShellOverrides || {})
    for (var k in nextOv) {
      if (shellKeySection(k) === sec) delete nextOv[k]
    }
    draftShellOverrides = nextOv

    if (sec === "global_theme") {
      draftTheme = root.currentTheme
    } else if (sec === "qs_bar") {
      draftBarConfig = Util.cloneJson(ShellConfig.builtinShellConfig.bar)
    } else if (sec === "hypr_appearance" || sec === "hypr_behavior") {
      var defaults = SystemCore.defaultHyprOverrides()
      var nextHypr = Util.cloneJson(draftHyprState || defaults)
      for (var hk in defaults) {
        if (hyprKeySection(hk) === sec) nextHypr[hk] = defaults[hk]
      }
      draftHyprState = nextHypr
    }
  }

  function stageResetAllDefaults() {
    pendingTheme = root.currentTheme
    pendingShellOverrides = ({})
    pendingBarConfig = Util.cloneJson(ShellConfig.builtinShellConfig.bar)
    pendingHyprState = SystemCore.defaultHyprOverrides()
    _syncDraftFromPending()
    applyError = ""
    applyStatus = ""
    _rebuildPendingItems()
  }

  function _formatVal(val) {
    if (val === undefined || val === null || val === "") return "Default"
    if (typeof val === "boolean") return val ? "On" : "Off"
    return String(val)
  }

  function _barHasClock(barCfg) {
    return SystemCore.layoutHasWidget(barCfg ? barCfg.layout : null, "center", "hyprvibe.clock")
  }

  function _clockFormatOf(barCfg) {
    var list = barCfg && barCfg.layout && Array.isArray(barCfg.layout.center) ? barCfg.layout.center : []
    for (var i = 0; i < list.length; i++) {
      if (list[i] && list[i].id === "hyprvibe.clock" && list[i].format) return String(list[i].format)
    }
    return "ddd d MMM h:mm AP"
  }

  function _layoutWithoutClockFmt(layoutObj) {
    var copy = Util.cloneJson(layoutObj || {})
    var center = copy && Array.isArray(copy.center) ? copy.center : []
    for (var i = 0; i < center.length; i++) {
      if (center[i] && center[i].id === "hyprvibe.clock") delete center[i].format
    }
    return copy
  }

  function _rebuildPendingItems() {
    var out = []
    if (pendingTheme && pendingTheme !== currentTheme) {
      out.push({
        id: "theme:active",
        kind: "theme",
        sectionId: "global_theme",
        sectionLabel: _sectionNames.global_theme,
        key: "active",
        label: "Active theme",
        fromText: currentTheme || "(none)",
        toText: pendingTheme
      })
    }

    var sKeys = _allShellKeys(userShellOverrides, pendingShellOverrides)
    for (var i = 0; i < sKeys.length; i++) {
      var sk = sKeys[i]
      var inOld = sk in userShellOverrides
      var inNew = sk in pendingShellOverrides
      if (inOld === inNew && (!inOld || _scalarEqual(userShellOverrides[sk], pendingShellOverrides[sk]))) continue
      var sec = shellKeySection(sk)
      out.push({
        id: "shell:" + sk,
        kind: "shell",
        sectionId: sec,
        sectionLabel: _sectionNames[sec] || sec,
        key: sk,
        label: _keyLabels[sk] || sk,
        fromText: inOld ? _formatVal(userShellOverrides[sk]) : "Theme default",
        toText: inNew ? _formatVal(pendingShellOverrides[sk]) : "Theme default"
      })
    }

    var cb = committedBarConfig || ShellConfig.builtinShellConfig.bar
    var pb = pendingBarConfig || ShellConfig.builtinShellConfig.bar
    var barPairs = [
      { k: "position", lbl: "Bar screen edge" },
      { k: "autohide", lbl: "Autohide bar" },
      { k: "transparent", lbl: "Transparent bar" }
    ]
    for (var bi = 0; bi < barPairs.length; bi++) {
      var bp = barPairs[bi]
      if (cb[bp.k] !== pb[bp.k]) {
        out.push({
          id: "bar:" + bp.k,
          kind: "barField",
          sectionId: "qs_bar",
          sectionLabel: _sectionNames.qs_bar,
          key: bp.k,
          label: bp.lbl,
          fromText: _formatVal(cb[bp.k]),
          toText: _formatVal(pb[bp.k])
        })
      }
    }
    if (_barHasClock(cb) && _barHasClock(pb)) {
      var cFmt = _clockFormatOf(cb)
      var pFmt = _clockFormatOf(pb)
      if (cFmt !== pFmt) {
        out.push({
          id: "bar:clockFormat",
          kind: "barClock",
          sectionId: "qs_bar",
          sectionLabel: _sectionNames.qs_bar,
          key: "clockFormat",
          label: "Clock format preset",
          fromText: cFmt,
          toText: pFmt
        })
      }
    }
    if (!_jsonEqual(_layoutWithoutClockFmt(cb.layout), _layoutWithoutClockFmt(pb.layout))) {
      out.push({
        id: "bar:layout",
        kind: "barLayout",
        sectionId: "qs_bar",
        sectionLabel: _sectionNames.qs_bar,
        key: "layout",
        label: "Bar widgets & order",
        fromText: "Current layout",
        toText: "Updated layout"
      })
    }

    var ch = hyprState || SystemCore.defaultHyprOverrides()
    var ph = pendingHyprState || SystemCore.defaultHyprOverrides()
    var hKeys = _allShellKeys(ch, ph)
    for (var hi = 0; hi < hKeys.length; hi++) {
      var hk = hKeys[hi]
      if (_jsonEqual(ch[hk], ph[hk])) continue
      var hSec = hyprKeySection(hk)
      out.push({
        id: "hypr:" + hk,
        kind: "hypr",
        sectionId: hSec,
        sectionLabel: _sectionNames[hSec] || hSec,
        key: hk,
        label: _keyLabels[hk] || hk,
        fromText: _formatVal(ch[hk]),
        toText: _formatVal(ph[hk])
      })
    }

    pendingItems = out
  }

  function revertPendingItem(item) {
    if (!item || applying) return
    if (item.kind === "theme") {
      pendingTheme = currentTheme
    } else if (item.kind === "shell") {
      var nextOv = Util.cloneJson(pendingShellOverrides || {})
      if (item.key in userShellOverrides) nextOv[item.key] = userShellOverrides[item.key]
      else delete nextOv[item.key]
      pendingShellOverrides = nextOv
    } else if (item.kind === "barField") {
      var nextBarF = Util.cloneJson(pendingBarConfig || ShellConfig.builtinShellConfig.bar)
      nextBarF[item.key] = (committedBarConfig || ShellConfig.builtinShellConfig.bar)[item.key]
      pendingBarConfig = nextBarF
    } else if (item.kind === "barClock") {
      var nextBarC = Util.cloneJson(pendingBarConfig || ShellConfig.builtinShellConfig.bar)
      var oldFmt = _clockFormatOf(committedBarConfig || ShellConfig.builtinShellConfig.bar)
      var ctrC = nextBarC.layout && Array.isArray(nextBarC.layout.center) ? nextBarC.layout.center : []
      for (var ci = 0; ci < ctrC.length; ci++) {
        if (ctrC[ci] && ctrC[ci].id === "hyprvibe.clock") ctrC[ci].format = oldFmt
      }
      pendingBarConfig = nextBarC
    } else if (item.kind === "barLayout") {
      var nextBarL = Util.cloneJson(pendingBarConfig || ShellConfig.builtinShellConfig.bar)
      var curFmt = _barHasClock(nextBarL)
        ? _clockFormatOf(nextBarL)
        : _clockFormatOf(committedBarConfig || ShellConfig.builtinShellConfig.bar)
      nextBarL.layout = Util.cloneJson((committedBarConfig || ShellConfig.builtinShellConfig.bar).layout)
      var ctrL = nextBarL.layout && Array.isArray(nextBarL.layout.center) ? nextBarL.layout.center : []
      for (var li = 0; li < ctrL.length; li++) {
        if (ctrL[li] && ctrL[li].id === "hyprvibe.clock") ctrL[li].format = curFmt
      }
      pendingBarConfig = nextBarL
    } else if (item.kind === "hypr") {
      var nextHypr = Util.cloneJson(pendingHyprState || SystemCore.defaultHyprOverrides())
      nextHypr[item.key] = hyprState[item.key]
      pendingHyprState = nextHypr
    }
    _syncDraftFromPending()
    _rebuildPendingItems()
  }

  function discardAllPending() {
    if (applying) return
    pendingTheme = currentTheme
    pendingShellOverrides = Util.cloneJson(userShellOverrides || {})
    pendingBarConfig = Util.cloneJson(committedBarConfig || ShellConfig.builtinShellConfig.bar)
    pendingHyprState = Util.cloneJson(hyprState || SystemCore.defaultHyprOverrides())
    applyError = ""
    applyStatus = ""
    _syncDraftFromPending()
    _rebuildPendingItems()
  }

  function _resolveThemeCli() {
    var candidates = [
      home + "/.local/bin/hyprvibe-theme",
      home + "/hyprvibe/bin/hyprvibe-theme"
    ]
    for (var i = 0; i < candidates.length; i++) {
      if (SystemCore.pathExists(candidates[i])) return candidates[i]
    }
    return "hyprvibe-theme"
  }

  function _finalizeApply(ok, errMsg) {
    var snap = _applySnapshot
    _applySnapshot = null
    applying = false
    if (!ok) {
      applyStatus = ""
      applyError = errMsg || "Apply failed"
      return
    }
    if (snap) {
      if (snap.themeChanged) currentTheme = snap.theme
      userShellOverrides = Util.cloneJson(snap.shell)
      committedBarConfig = Util.cloneJson(snap.bar)
      hyprState = Util.cloneJson(snap.hypr)
      pendingTheme = currentTheme
      pendingShellOverrides = Util.cloneJson(userShellOverrides)
      pendingBarConfig = Util.cloneJson(committedBarConfig)
      pendingHyprState = Util.cloneJson(hyprState)
    }
    _syncDraftFromPending()
    _rebuildPendingItems()
    if (snap && !snap.themeChanged && (snap.shellChanged || snap.hyprChanged)) {
      Quickshell.execDetached([_resolveThemeCli(), "sync-appearance"])
    }
    applyError = ""
    applyStatus = "Applied & reloaded cleanly"
  }

  function applyPendingChanges() {
    if (applying || !hasPendingChanges) return

    var snapTheme = pendingTheme || currentTheme
    var snapShell = Util.cloneJson(pendingShellOverrides || {})
    var snapBar = Util.cloneJson(pendingBarConfig || ShellConfig.builtinShellConfig.bar)
    var snapHypr = Util.cloneJson(pendingHyprState || SystemCore.defaultHyprOverrides())

    var themeChanged = !!(snapTheme && snapTheme !== currentTheme)
    var shellChanged = !_shellMapsEqual(snapShell, userShellOverrides)
    var barChanged = !_jsonEqual(snapBar, committedBarConfig)
    var hyprChanged = !_jsonEqual(snapHypr, hyprState)

    applying = true
    applyError = ""
    applyStatus = "Applying changes..."
    _procErrText = ""
    _applySnapshot = {
      theme: snapTheme,
      shell: snapShell,
      bar: snapBar,
      hypr: snapHypr,
      themeChanged: themeChanged,
      shellChanged: shellChanged,
      barChanged: barChanged,
      hyprChanged: hyprChanged
    }

    SystemCore.ensureDir(home + "/.config/hyprvibe")

    if (shellChanged) {
      if (!SystemCore.writeFileAtomic(root.userShellPath, SystemCore.renderShellToml(snapShell))) {
        _finalizeApply(false, "Failed writing " + root.userShellPath)
        return
      }
    }

    if (hyprChanged) {
      if (!SystemCore.writeFileAtomic(root.hyprOverridesPath, SystemCore.renderHyprOverrides(snapHypr))) {
        _finalizeApply(false, "Failed writing " + root.hyprOverridesPath)
        return
      }
    }

    if (barChanged) {
      ShellConfig.beforeBarLayoutPersist()
      ShellConfig.persistShellConfig({ version: 1, bar: Util.cloneJson(snapBar) })
    }

    if (shellChanged) {
      ThemeStore.loadUserShell(SystemCore.renderShellToml(snapShell))
      Style.syncDunstCornerRadius(true)
      if (!themeChanged && !hyprChanged) Style.scheduleRefresh()
    }

    if (themeChanged) {
      applyProc.command = [_resolveThemeCli(), "set", snapTheme]
      applyProc.running = true
    } else if (hyprChanged) {
      applyProc.command = ["hyprctl", "reload"]
      applyProc.running = true
    } else {
      _finalizeApply(true, "")
    }
  }

  property Process applyProc: Process {
    id: applyProc
    running: false
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: root._procErrText = String(text || "").trim()
    }
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        root._finalizeApply(false, root._procErrText || ("Reload exited with code " + exitCode))
        return
      }
      var snap = root._applySnapshot
      if (snap && snap.shellChanged) {
        ThemeStore.loadUserShell(SystemCore.renderShellToml(snap.shell))
      }
      if (snap && snap.hyprChanged && snap.hypr) {
        if (snap.hypr.rounding !== undefined) Style.hyprCornerRadius = Number(snap.hypr.rounding)
        if (snap.hypr.gaps_out !== undefined) Style.gapsOut = Number(snap.hypr.gaps_out)
        if (snap.hypr.border_size !== undefined) Style.borderSize = Number(snap.hypr.border_size)
      }
      Style.syncDunstCornerRadius(true)
      Style.refresh()
      root._finalizeApply(true, "")
    }
  }

  function _applyLoadedThemeName(rawName) {
    var fallback = (root.themes && root.themes.indexOf("monochrome") >= 0)
      ? "monochrome"
      : (root.themes && root.themes.length > 0 ? root.themes[0] : "monochrome")
    var nextName = String(rawName || "").trim() || fallback
    var prev = root.currentTheme
    root.currentTheme = nextName
    if (!root._hasPendingBaseline || !root.hasPendingChanges || root.pendingTheme === prev) {
      root.pendingTheme = nextName
      if (!root.hasPendingChanges) root.draftTheme = nextName
    }
  }

  property FileView themeNameFile: FileView {
    path: root.currentThemePath
    watchChanges: true
    printErrors: false
    onLoaded: root._applyLoadedThemeName(text())
    onLoadFailed: root._applyLoadedThemeName("")
    onFileChanged: reload()
  }

  Component.onCompleted: {
    SystemCore.ensureDir(home + "/.config/hyprvibe")
    refreshEnvironment()
  }
}

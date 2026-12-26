pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import HyprVibeLauncher
import "../Config"

// Central staged-configuration service with clean Global vs Per-Theme separation:
// - Global domain: Active Theme, Display & Input, Bar Layout, Launcher Behavior
//   -> ~/.config/hyprvibe/global-shell.toml, ~/.config/hyprvibe/hypr-global.lua, ~/.config/quickshell/user-shell.json
// - Per-Theme domain (Fonts, Surfaces & Bar Appearance, Hyprland & Effects)
//   -> ~/.config/hyprvibe/theme-overrides/<theme>/{fonts.toml,theme.toml} (git-clean overlays)
// - Footer targetScope lets users edit currentTheme, any inactive theme, or broadcast touched keys to All Themes.
QtObject {
  id: root

  readonly property string allThemesToken: "__all__"
  readonly property string home: Quickshell.env("HOME")
  readonly property string hvConfigDir: home + "/.config/hyprvibe"
  readonly property string globalShellPath: hvConfigDir + "/global-shell.toml"
  readonly property string hyprGlobalPath: hvConfigDir + "/hypr-global.lua"
  readonly property string currentThemePath: home + "/.local/state/hyprvibe/current/theme.name"
  readonly property string repoThemesDir: Quickshell.env("HYPRVIBE_THEMES_DIR")
    || (SystemCore.pathExists(home + "/hyprvibe/themes") ? (home + "/hyprvibe/themes") : (home + "/.local/share/hyprvibe/themes"))
  readonly property string userThemesDir: home + "/.config/hyprvibe/themes"
  readonly property string themeOverridesDir: Quickshell.env("HYPRVIBE_THEME_OVERRIDES_DIR") || (hvConfigDir + "/theme-overrides")

  property var themes: []
  property var iconPacks: []
  property var cursorThemes: []
  property string currentTheme: ""
  property bool _fontsLoaded: false
  property bool fontPickerOpen: false
  property bool iconPickerOpen: false
  property bool cursorPickerOpen: false
  property bool launcherOpen: false
  readonly property bool overlaySuppressed: fontPickerOpen || iconPickerOpen || cursorPickerOpen || launcherOpen
  property var fontFamilies: ["JetBrainsMono Nerd Font", "monospace"]

  signal fontLauncherRequested(string title, string currentFamily, var callback)
  signal iconLauncherRequested(string title, string currentPack, var callback)
  signal cursorLauncherRequested(string title, string currentCursor, var callback)

  // Committed baselines
  property var globalShellOverrides: ({})
  property var hyprGlobalState: SystemCore.defaultHyprGlobal()
  property var committedBarConfig: _structuralBar(ShellConfig.builtinShellConfig.bar)
  property var committedThemeBases: ({})      // { theme: { fonts + theme defaults } }
  property var committedThemeFontsOv: ({})    // { theme: { roles/apps override keys } }
  property var committedThemeOv: ({})         // { theme: { visual + hyprland override keys } }

  // Pending staged state
  property string pendingTheme: ""
  property var pendingGlobalShell: ({})
  property var pendingHyprGlobal: SystemCore.defaultHyprGlobal()
  property var pendingBarConfig: _structuralBar(ShellConfig.builtinShellConfig.bar)
  property var pendingThemeFontsDelta: ({})   // { theme: { key: val|null } }
  property var pendingThemeOvDelta: ({})      // { theme: { key: val|null } }
  property var pendingAllFontsDelta: ({})     // { key: val|null }
  property var pendingAllOvDelta: ({})        // { key: val|null }
  property bool _hasPendingBaseline: false

  // Active editor scope & draft
  property string activeSectionId: "global_theme"
  property string targetScope: ""
  property string draftTheme: ""
  property var draftGlobalShell: ({})
  property var draftHyprGlobal: SystemCore.defaultHyprGlobal()
  property var draftBarConfig: _structuralBar(ShellConfig.builtinShellConfig.bar)
  property var draftThemeFonts: ({})
  property var draftThemeSettings: ({})
  property var draftAllTouchedKeys: ({})
  property var draftAllResetKeys: ({})

  readonly property bool activeSectionIsThemed: sectionScope(activeSectionId) === "theme"
  readonly property string effectiveTargetTheme: (targetScope && targetScope !== allThemesToken)
    ? targetScope
    : (currentTheme || (themes.length > 0 ? themes[0] : "monochrome"))

  property var pendingItems: []
  readonly property int pendingCount: pendingItems.length
  readonly property bool hasPendingChanges: pendingItems.length > 0
  property bool applying: false
  property string applyStatus: ""
  property string applyError: ""
  property real detectedMonitorScale: 1.0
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
    global_display: "GLOBAL / Display & Input",
    global_bar: "GLOBAL / Bar Layout",
    global_launcher: "GLOBAL / Launcher",
    global_screensaver: "GLOBAL / Screensaver",
    theme_fonts: "THEME / Fonts",
    theme_surfaces: "THEME / Bar & Panels",
    theme_hyprland: "THEME / Hyprland & Effects"
  })

  readonly property var _keySections: ({
    "icons.base": "global_theme",
    "cursor.theme": "global_theme",
    "cursor.size": "global_theme",
    "ui.scale": "global_display",
    "font.base-size": "global_display",
    "spacing.scale": "global_display",
    "panels.padding": "global_display",
    "panels.max-height": "global_display",
    "effects.animations": "global_display",
    "bar.size-horizontal": "global_bar",
    "bar.size-vertical": "global_bar",
    "bar.font-size": "global_bar",
    "bar.icon-font": "global_bar",
    "launcher.anchor": "global_launcher",
    "launcher.x-offset": "global_launcher",
    "launcher.y-offset": "global_launcher",
    "launcher.matching": "global_launcher",
    "launcher.animation": "global_launcher",
    "launcher.font-size": "global_launcher",
    "launcher.border-width": "global_launcher",
    "screensaver.speed-ms": "global_screensaver",
    "screensaver.max-length": "global_screensaver",
    "screensaver.dim-brightness": "global_screensaver",
    "roles.heading": "theme_fonts",
    "roles.body": "theme_fonts",
    "roles.mono": "theme_fonts",
    "roles.clock": "theme_fonts",
    "apps.terminal": "theme_fonts",
    "apps.gtk": "theme_fonts",
    "bar.transparent": "theme_surfaces",
    "panels.background-alpha": "theme_surfaces",
    "effects.enabled": "theme_hyprland",
    "effects.bar-glitch": "theme_hyprland",
    "hyprland.active_opacity": "theme_hyprland",
    "hyprland.inactive_opacity": "theme_hyprland",
    "hyprland.blur_enabled": "theme_hyprland",
    "hyprland.blur_size": "theme_hyprland",
    "hyprland.blur_passes": "theme_hyprland",
    "hyprland.shadow_enabled": "theme_hyprland"
  })

  readonly property var _fontKeys: ["roles.heading", "roles.body", "roles.mono", "roles.clock", "apps.terminal", "apps.gtk"]

  readonly property var _keyLabels: ({
    "icons.base": "Icon pack",
    "cursor.theme": "Cursor theme",
    "cursor.size": "Cursor size",
    "ui.scale": "Quickshell UI scale",
    "monitor_scale": "Display scale",
    "rounding": "Window corner rounding",
    "gaps_in": "Inner gaps",
    "gaps_out": "Outer gaps",
    "border_size": "Window border size",
    "animations_enabled": "Hyprland animations",
    "vrr": "Variable Refresh Rate",
    "follow_mouse": "Mouse focus policy",
    "natural_scroll": "Touchpad natural scroll",
    "launcher.anchor": "Default screen anchor",
    "launcher.x-offset": "Horizontal offset (X)",
    "launcher.y-offset": "Vertical offset (Y)",
    "launcher.matching": "Matching mode",
    "launcher.animation": "Open animation",
    "screensaver.speed-ms": "Snake step interval",
    "screensaver.max-length": "Max length before reset",
    "screensaver.dim-brightness": "Overlay brightness",
    "roles.heading": "Heading font",
    "roles.body": "Body font",
    "roles.mono": "Mono / Telemetry font",
    "roles.clock": "Clock font",
    "apps.terminal": "Terminal font (Foot)",
    "apps.gtk": "GTK app font",
    "font.base-size": "Shell base font size",
    "spacing.scale": "Shell spacing scale",
    "bar.transparent": "Transparent bar surface",
    "bar.size-horizontal": "Bar height",
    "bar.size-vertical": "Vertical bar width",
    "bar.font-size": "Bar text size",
    "bar.icon-font": "Bar icon size",
    "panels.background-alpha": "Background opacity",
    "panels.padding": "Inner padding",
    "panels.max-height": "Max scroll viewport height",
    "launcher.font-size": "Launcher font size",
    "launcher.border-width": "Card border width",
    "effects.animations": "UI animations",
    "effects.enabled": "Visual effects engine",
    "effects.bar-glitch": "Bar glitch effect",
    "hyprland.gaps_in": "Inner gaps",
    "hyprland.gaps_out": "Outer gaps",
    "hyprland.border_size": "Window border size",
    "hyprland.active_opacity": "Active window opacity",
    "hyprland.inactive_opacity": "Inactive window opacity",
    "hyprland.blur_enabled": "Compositor blur",
    "hyprland.blur_size": "Blur radius",
    "hyprland.blur_passes": "Blur passes",
    "hyprland.shadow_enabled": "Window shadows"
  })

  // Built-in defaults where setting equals template default (unset keys stay undefined so dynamic fallbacks remain overridable)
  readonly property var _builtinThemeSettingsDefaults: ({
    "bar.transparent": false,
    "effects.enabled": false,
    "effects.bar-glitch": "none",
    "hyprland.active_opacity": 1.0,
    "hyprland.inactive_opacity": 0.8,
    "hyprland.blur_enabled": true,
    "hyprland.blur_size": 6,
    "hyprland.blur_passes": 2,
    "hyprland.shadow_enabled": true
  })

  function normalizeSectionId(secId) {
    var s = String(secId || "").trim().toLowerCase()
    switch (s) {
      case "theme":
      case "global":
      case "global_theme":
        return "global_theme"
      case "display":
      case "input":
      case "behavior":
      case "hypr_behavior":
      case "global_display":
        return "global_display"
      case "bar":
      case "qs_bar":
      case "global_bar":
        return "global_bar"
      case "launcher":
      case "qs_launcher":
      case "global_launcher":
        return "global_launcher"
      case "screensaver":
      case "global_screensaver":
        return "global_screensaver"
      case "fonts":
      case "general":
      case "qs_general":
      case "theme_fonts":
        return "theme_fonts"
      case "surfaces":
      case "panels":
      case "qs_panels":
      case "theme_surfaces":
        return "theme_surfaces"
      case "hyprland":
      case "appearance":
      case "effects":
      case "hypr_appearance":
      case "theme_hyprland":
        return "theme_hyprland"
      default:
        return "global_theme"
    }
  }

  function sectionScope(secId) {
    var sec = normalizeSectionId(secId)
    return sec.indexOf("theme_") === 0 ? "theme" : "global"
  }

  function shellKeySection(fullKey) {
    return _keySections[String(fullKey || "")] || "theme_surfaces"
  }

  function widgetLabel(widgetId) {
    var id = String(widgetId || "")
    for (var i = 0; i < builtInWidgets.length; i++) {
      if (builtInWidgets[i].id === id) return builtInWidgets[i].label
    }
    return id.indexOf("hyprvibe.") === 0 ? id.substr(9) : id
  }

  function targetScopeLabel(scope) {
    var s = String(scope || "").trim()
    if (s === allThemesToken) return "All Themes"
    if (!s) s = currentTheme || "monochrome"
    return s === currentTheme ? (s + " (Active)") : s
  }

  function _structuralBar(cfg) {
    var src = cfg || ShellConfig.builtinShellConfig.bar
    return {
      position: String(src.position || "top"),
      autohide: src.autohide === true,
      centerAnchor: String(src.centerAnchor || "hyprvibe.clock"),
      layout: Util.cloneJson(src.layout || ShellConfig.builtinShellConfig.bar.layout)
    }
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
    if ((la === "true" || la === "false" || lb === "true" || lb === "false")) {
      var ab = (la === "true" || la === "1") ? true : ((la === "false" || la === "0") ? false : null)
      var bb = (lb === "true" || lb === "1") ? true : ((lb === "false" || lb === "0") ? false : null)
      if (ab !== null && bb !== null) return ab === bb
    }
    var numRe = /^-?\d+(?:\.\d+)?$/
    if (numRe.test(sa) && numRe.test(sb)) return Math.abs(Number(sa) - Number(sb)) < 1e-6
    return false
  }

  function _allKeys(m1, m2) {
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

  function _mapsEqual(m1, m2) {
    var keys = _allKeys(m1, m2)
    for (var i = 0; i < keys.length; i++) {
      var k = keys[i]
      var in1 = m1 ? (k in m1) : false
      var in2 = m2 ? (k in m2) : false
      if (in1 !== in2) return false
      if (in1 && !_scalarEqual(m1[k], m2[k])) return false
    }
    return true
  }

  function _baseFontForTheme(themeName, key) {
    var base = committedThemeBases[themeName] || {}
    var v = base[key]
    return (v !== undefined && v !== null && String(v).trim() !== "")
      ? String(v).trim()
      : "JetBrainsMono Nerd Font"
  }

  function _baseSettingForTheme(themeName, key) {
    var base = committedThemeBases[themeName] || {}
    if (key in base && base[key] !== undefined && base[key] !== null) return base[key]
    if (key in _builtinThemeSettingsDefaults) return _builtinThemeSettingsDefaults[key]
    return undefined
  }

  function _effectivePendingVal(themeName, domain, key) {
    var tDelta = (domain === "fonts" ? pendingThemeFontsDelta[themeName] : pendingThemeOvDelta[themeName]) || {}
    var aDelta = (domain === "fonts" ? pendingAllFontsDelta : pendingAllOvDelta) || {}
    var cOv = (domain === "fonts" ? committedThemeFontsOv[themeName] : committedThemeOv[themeName]) || {}
    if (key in tDelta) {
      return tDelta[key] === null
        ? (domain === "fonts" ? _baseFontForTheme(themeName, key) : _baseSettingForTheme(themeName, key))
        : tDelta[key]
    }
    if (key in aDelta) {
      return aDelta[key] === null
        ? (domain === "fonts" ? _baseFontForTheme(themeName, key) : _baseSettingForTheme(themeName, key))
        : aDelta[key]
    }
    if (key in cOv) return cOv[key]
    return domain === "fonts" ? _baseFontForTheme(themeName, key) : _baseSettingForTheme(themeName, key)
  }

  function _effectiveWithAllOnlyVal(themeName, domain, key) {
    var aDelta = (domain === "fonts" ? pendingAllFontsDelta : pendingAllOvDelta) || {}
    var cOv = (domain === "fonts" ? committedThemeFontsOv[themeName] : committedThemeOv[themeName]) || {}
    if (key in aDelta) {
      return aDelta[key] === null
        ? (domain === "fonts" ? _baseFontForTheme(themeName, key) : _baseSettingForTheme(themeName, key))
        : aDelta[key]
    }
    if (key in cOv) return cOv[key]
    return domain === "fonts" ? _baseFontForTheme(themeName, key) : _baseSettingForTheme(themeName, key)
  }

  function _syncDraftFromPending() {
    draftTheme = pendingTheme
    draftGlobalShell = Util.cloneJson(pendingGlobalShell || {})
    draftHyprGlobal = Util.cloneJson(pendingHyprGlobal || SystemCore.defaultHyprGlobal())
    draftBarConfig = _structuralBar(pendingBarConfig)

    var t = effectiveTargetTheme
    var fOut = {}
    for (var fi = 0; fi < _fontKeys.length; fi++) {
      var fk = _fontKeys[fi]
      fOut[fk] = _effectivePendingVal(t, "fonts", fk)
    }
    draftThemeFonts = fOut

    var sOut = {}
    var baseT = committedThemeBases[t] || {}
    var covT = committedThemeOv[t] || {}
    var tDelta = pendingThemeOvDelta[t] || {}
    var seen = {}
    var sources = [_builtinThemeSettingsDefaults, baseT, covT, pendingAllOvDelta, tDelta]
    for (var si = 0; si < sources.length; si++) {
      var m = sources[si] || {}
      for (var k in m) {
        if (k.indexOf("roles.") === 0 || k.indexOf("apps.") === 0 || seen[k]) continue
        seen[k] = true
        var eff = _effectivePendingVal(t, "theme", k)
        if (eff !== undefined && eff !== null && String(eff).trim() !== "") sOut[k] = eff
      }
    }
    draftThemeSettings = sOut
    draftAllTouchedKeys = {}
    draftAllResetKeys = {}
  }

  function ensureFontFamiliesLoaded() {
    if (root._fontsLoaded) return
    root._fontsLoaded = true
    var fonts = SystemCore.listFontFamilies()
    if (fonts && fonts.length > 0) root.fontFamilies = fonts
  }

  function requestFontLauncher(title, currentFamily, callback) {
    ensureFontFamiliesLoaded()
    root.fontPickerOpen = true
    root.fontLauncherRequested(String(title || "Select Font"), String(currentFamily || ""), callback)
  }

  function requestIconLauncher(title, currentPack, callback) {
    root.iconPacks = SystemCore.listInstalledIconPacks()
    root.iconPickerOpen = true
    root.iconLauncherRequested(String(title || "Icon pack"), String(currentPack || "Adwaita"), callback)
  }

  function requestCursorLauncher(title, currentCursor, callback) {
    root.cursorThemes = SystemCore.listInstalledCursorThemes()
    root.cursorPickerOpen = true
    root.cursorLauncherRequested(String(title || "Cursor theme"), String(currentCursor || "Simp1e"), callback)
  }

  function releaseTransientMemory() {
    root._fontsLoaded = false
    root.fontFamilies = ["JetBrainsMono Nerd Font", "monospace"]
    root.iconPacks = []
    root.cursorThemes = []
    if (!root.hasPendingChanges) {
      root.committedThemeBases = ({})
      root.committedThemeFontsOv = ({})
      root.committedThemeOv = ({})
      root.draftThemeFonts = ({})
      root.draftThemeSettings = ({})
    }
  }

  function _reloadThemeCaches() {
    var bases = {}
    var fontsOv = {}
    var themeOv = {}
    for (var i = 0; i < root.themes.length; i++) {
      var t = root.themes[i]
      bases[t] = SystemCore.loadThemeBaseValues(root.repoThemesDir, root.userThemesDir, t)
      var fRaw = SystemCore.readFileText(root.themeOverridesDir + "/" + t + "/fonts.toml")
      fontsOv[t] = fRaw ? SystemCore.parseShellToml(fRaw) : ({})
      var tRaw = SystemCore.readFileText(root.themeOverridesDir + "/" + t + "/theme.toml")
      themeOv[t] = tRaw ? SystemCore.parseShellToml(tRaw) : ({})
    }
    root.committedThemeBases = bases
    root.committedThemeFontsOv = fontsOv
    root.committedThemeOv = themeOv
  }

  function refreshEnvironment() {
    root.themes = SystemCore.listThemes(repoThemesDir, userThemesDir)
    root.iconPacks = SystemCore.listInstalledIconPacks()
    root.cursorThemes = SystemCore.listInstalledCursorThemes()
    if (!monitorScaleProc.running) monitorScaleProc.running = true

    // Perform idempotent one-time legacy split migration if shell.toml or hypr-overrides.lua exists
    var activeName = String(currentTheme || "").trim()
    if (!activeName) {
      var rawNm = SystemCore.readFileText(root.currentThemePath)
      activeName = String(rawNm || "").trim() || (root.themes.length > 0 ? root.themes[0] : "monochrome")
    }
    if (SystemCore.migrateLegacySettings(root.hvConfigDir, activeName)) {
      ThemeStore.loadUserShell("")
    }

    var gShellRaw = SystemCore.readFileText(root.globalShellPath)
    root.globalShellOverrides = gShellRaw ? SystemCore.parseShellToml(gShellRaw) : ({})

    var gHyprRaw = SystemCore.readFileText(root.hyprGlobalPath)
    root.hyprGlobalState = gHyprRaw ? SystemCore.parseHyprGlobal(gHyprRaw) : SystemCore.defaultHyprGlobal()

    root.committedBarConfig = _structuralBar(ShellConfig.barConfig)

    root._reloadThemeCaches()

    themeNameFile.reload()

    if (!root._hasPendingBaseline || !root.hasPendingChanges) {
      root.pendingTheme = root.currentTheme
      root.pendingGlobalShell = Util.cloneJson(root.globalShellOverrides)
      root.pendingHyprGlobal = Util.cloneJson(root.hyprGlobalState)
      root.pendingBarConfig = _structuralBar(root.committedBarConfig)
      root.pendingThemeFontsDelta = ({})
      root.pendingThemeOvDelta = ({})
      root.pendingAllFontsDelta = ({})
      root.pendingAllOvDelta = ({})
      if (!root.targetScope || (root.targetScope !== allThemesToken && root.themes.indexOf(root.targetScope) < 0)) {
        root.targetScope = root.currentTheme
      }
      root._hasPendingBaseline = true
      root._rebuildPendingItems()
    }
    root._syncDraftFromPending()
  }

  function setTargetScope(scope) {
    var next = String(scope || "").trim()
    if (next !== allThemesToken && root.themes.indexOf(next) < 0) next = root.currentTheme
    if (next === root.targetScope) return
    root.targetScope = next
    root._syncDraftFromPending()
  }

  function enterSection(sectionId) {
    activeSectionId = normalizeSectionId(sectionId)
    root._syncDraftFromPending()
  }

  function discardSectionDraft(sectionId) {
    root._syncDraftFromPending()
  }

  // --- Global Readers / Mutators ---
  function _resolveGlobalIn(map, keys, fallback) {
    var list = Array.isArray(keys) ? keys : [keys]
    for (var i = 0; i < list.length; ++i) {
      var k = list[i]
      if (map && (k in map) && String(map[k]).trim() !== "") return map[k]
    }
    return fallback
  }

  function draftGlobalStr(keys, fallback) {
    var v = _resolveGlobalIn(draftGlobalShell, keys, fallback)
    return v === undefined || v === null ? fallback : String(v).trim()
  }

  function draftGlobalInt(keys, fallback) {
    var v = _resolveGlobalIn(draftGlobalShell, keys, undefined)
    var n = v === undefined ? NaN : parseInt(String(v), 10)
    return isFinite(n) ? n : fallback
  }

  function draftGlobalReal(keys, fallback) {
    var v = _resolveGlobalIn(draftGlobalShell, keys, undefined)
    var n = v === undefined ? NaN : Number(v)
    return isFinite(n) ? n : fallback
  }

  function setDraftTheme(slug) {
    var name = String(slug || "").trim()
    if (name) draftTheme = name
  }

  function setDraftGlobalOverride(fullKey, value) {
    var next = Util.cloneJson(draftGlobalShell || {})
    if (value === undefined || value === null || String(value).trim() === "") delete next[fullKey]
    else next[fullKey] = value
    draftGlobalShell = next
  }

  function setDraftHyprGlobalField(key, value) {
    var next = Util.cloneJson(draftHyprGlobal || SystemCore.defaultHyprGlobal())
    next[key] = value
    draftHyprGlobal = next
  }

  function setDraftBarField(key, value) {
    var next = _structuralBar(draftBarConfig)
    next[key] = value
    draftBarConfig = next
  }

  function draftHasBarWidget(region, widgetId) {
    return SystemCore.layoutHasWidget(draftBarConfig ? draftBarConfig.layout : null, region, widgetId)
  }

  function toggleDraftBarWidget(region, widgetId, enabled) {
    var next = _structuralBar(draftBarConfig)
    if (widgetId === "hyprvibe.clock" && !enabled) {
      var prevFmt = _clockFormatOf(next)
      if (_barHasClock(next) && prevFmt) _stashedClockFormat = prevFmt
    }
    next.layout = Util.cloneJson(SystemCore.toggleBarWidget(next.layout, region, widgetId, enabled))
    if (widgetId === "hyprvibe.clock" && enabled) {
      var restoreFmt = _stashedClockFormat || _clockFormatOf(committedBarConfig)
      var ctr = next.layout && Array.isArray(next.layout.center) ? next.layout.center : []
      for (var i = 0; i < ctr.length; i++) {
        if (ctr[i] && ctr[i].id === "hyprvibe.clock" && !ctr[i].format) ctr[i].format = restoreFmt
      }
    }
    draftBarConfig = next
  }

  function moveDraftBarWidget(region, fromIndex, toIndex) {
    var next = _structuralBar(draftBarConfig)
    next.layout = Util.cloneJson(SystemCore.moveBarWidget(next.layout, region, fromIndex, toIndex))
    draftBarConfig = next
  }

  function setDraftClockFormat(fmt) {
    var cleaned = String(fmt || "").trim()
    if (!cleaned) return
    var next = _structuralBar(draftBarConfig)
    var center = next.layout && Array.isArray(next.layout.center) ? next.layout.center : []
    for (var i = 0; i < center.length; i++) {
      if (center[i] && center[i].id === "hyprvibe.clock") center[i].format = cleaned
    }
    draftBarConfig = next
  }

  function draftClockFormat() {
    var list = draftBarConfig && draftBarConfig.layout && Array.isArray(draftBarConfig.layout.center)
      ? draftBarConfig.layout.center : []
    for (var i = 0; i < list.length; i++) {
      if (list[i] && list[i].id === "hyprvibe.clock" && list[i].format) return String(list[i].format)
    }
    return "ddd d MMM h:mm AP"
  }

  // --- Per-Theme Readers / Mutators ---
  function draftThemeFontStr(fullKey, fallback) {
    var v = draftThemeFonts ? draftThemeFonts[fullKey] : undefined
    return (v !== undefined && v !== null && String(v).trim() !== "") ? String(v).trim() : (fallback || "JetBrainsMono Nerd Font")
  }

  function draftThemeFontIsOverridden(fullKey) {
    if (targetScope === allThemesToken) {
      if (draftAllResetKeys && draftAllResetKeys[fullKey]) return false
      for (var i = 0; i < themes.length; i++) {
        var eff = _effectivePendingVal(themes[i], "fonts", fullKey)
        if (!_scalarEqual(eff, _baseFontForTheme(themes[i], fullKey))) return true
      }
      return !!(draftAllTouchedKeys && draftAllTouchedKeys[fullKey])
    }
    return !_scalarEqual(draftThemeFontStr(fullKey, ""), _baseFontForTheme(effectiveTargetTheme, fullKey))
  }

  function setDraftThemeFont(fullKey, value) {
    var cleaned = String(value || "").trim()
    var next = Util.cloneJson(draftThemeFonts || {})
    var t = effectiveTargetTheme
    next[fullKey] = cleaned.length > 0 ? cleaned : _baseFontForTheme(t, fullKey)
    draftThemeFonts = next
    if (targetScope === allThemesToken) {
      var touched = Util.cloneJson(draftAllTouchedKeys || {})
      var resets = Util.cloneJson(draftAllResetKeys || {})
      touched[fullKey] = true
      if (cleaned.length === 0) resets[fullKey] = true
      else delete resets[fullKey]
      draftAllTouchedKeys = touched
      draftAllResetKeys = resets
    }
  }

  function _resolveThemeIn(keys, fallback) {
    var list = Array.isArray(keys) ? keys : [keys]
    for (var i = 0; i < list.length; ++i) {
      var k = list[i]
      var raw = draftThemeSettings ? draftThemeSettings[k] : undefined
      if (raw !== undefined && raw !== null && String(raw).trim() !== "") return raw
    }
    return fallback
  }

  function draftThemeStr(keys, fallback) {
    var v = _resolveThemeIn(keys, fallback)
    return v === undefined || v === null ? fallback : String(v).trim()
  }

  function draftThemeInt(keys, fallback) {
    var v = _resolveThemeIn(keys, undefined)
    var n = v === undefined ? NaN : parseInt(String(v), 10)
    return isFinite(n) ? n : fallback
  }

  function draftThemeReal(keys, fallback) {
    var v = _resolveThemeIn(keys, undefined)
    var n = v === undefined ? NaN : Number(v)
    return isFinite(n) ? n : fallback
  }

  function draftThemeBool(keys, fallback) {
    var v = _resolveThemeIn(keys, undefined)
    if (v === undefined || v === null) return fallback
    var low = String(v).trim().toLowerCase()
    if (low === "true" || low === "1" || low === "yes" || low === "on") return true
    if (low === "false" || low === "0" || low === "no" || low === "off") return false
    return fallback
  }

  function setDraftThemeSetting(fullKey, value) {
    var next = Util.cloneJson(draftThemeSettings || {})
    var isEmpty = value === undefined || value === null || String(value).trim() === ""
    if (isEmpty) delete next[fullKey]
    else next[fullKey] = value
    draftThemeSettings = next
    if (targetScope === allThemesToken) {
      var touched = Util.cloneJson(draftAllTouchedKeys || {})
      var resets = Util.cloneJson(draftAllResetKeys || {})
      touched[fullKey] = true
      if (isEmpty) resets[fullKey] = true
      else delete resets[fullKey]
      draftAllTouchedKeys = touched
      draftAllResetKeys = resets
    }
  }

  function draftThemeHyprInt(field) {
    var def = SystemCore.defaultHyprTheme()
    return draftThemeInt(["hyprland." + field], def[field])
  }

  function draftThemeHyprReal(field) {
    var def = SystemCore.defaultHyprTheme()
    return draftThemeReal(["hyprland." + field], def[field])
  }

  function draftThemeHyprBool(field) {
    var def = SystemCore.defaultHyprTheme()
    return draftThemeBool(["hyprland." + field], def[field])
  }

  function setDraftThemeHyprField(field, value) {
    setDraftThemeSetting("hyprland." + field, value)
  }

  // --- Dirty Checking, Save & Reset ---
  function _sectionKeys(secId) {
    var out = []
    for (var k in _keySections) {
      if (_keySections[k] === secId) out.push(k)
    }
    return out
  }

  function _globalKeysDirty(secId) {
    var keys = _sectionKeys(secId)
    for (var i = 0; i < keys.length; i++) {
      var k = keys[i]
      if (((k in draftGlobalShell) !== (k in pendingGlobalShell))
          || !_scalarEqual(draftGlobalShell[k], pendingGlobalShell[k])) return true
    }
    return false
  }

  function sectionDraftDirty(sectionId) {
    var sec = normalizeSectionId(sectionId || activeSectionId)
    if (sec === "global_theme") {
      return String(draftTheme || "") !== String(pendingTheme || "") || _globalKeysDirty("global_theme")
    }
    if (sec === "global_bar") {
      return !_jsonEqual(draftBarConfig, pendingBarConfig) || _globalKeysDirty("global_bar")
    }
    if (sec === "global_display") {
      return !_jsonEqual(draftHyprGlobal, pendingHyprGlobal) || _globalKeysDirty("global_display")
    }
    if (sec === "global_launcher" || sec === "global_screensaver") {
      return _globalKeysDirty(sec)
    }

    if (targetScope === allThemesToken) {
      for (var tk in (draftAllTouchedKeys || {})) {
        if (shellKeySection(tk) === sec) return true
      }
      return false
    }

    var t = effectiveTargetTheme
    var keys = _sectionKeys(sec)
    for (var ki = 0; ki < keys.length; ki++) {
      var k = keys[ki]
      var isFont = k.indexOf("roles.") === 0 || k.indexOf("apps.") === 0
      var pVal = _effectivePendingVal(t, isFont ? "fonts" : "theme", k)
      var dVal = isFont ? draftThemeFonts[k] : draftThemeSettings[k]
      var pUndef = pVal === undefined || pVal === null || String(pVal).trim() === ""
      var dUndef = dVal === undefined || dVal === null || String(dVal).trim() === ""
      if (pUndef !== dUndef) return true
      if (!pUndef && !_scalarEqual(dVal, pVal)) return true
    }
    return false
  }

  function saveSectionDraft(sectionId) {
    var sec = normalizeSectionId(sectionId || activeSectionId)
    if (sec === "global_theme") {
      pendingTheme = draftTheme
      var nextGT = Util.cloneJson(pendingGlobalShell || {})
      var gtKeys = _sectionKeys("global_theme")
      for (var gti = 0; gti < gtKeys.length; gti++) {
        var gtk = gtKeys[gti]
        if (gtk in draftGlobalShell) nextGT[gtk] = draftGlobalShell[gtk]
        else delete nextGT[gtk]
      }
      pendingGlobalShell = nextGT
    } else if (sec === "global_bar") {
      pendingBarConfig = _structuralBar(draftBarConfig)
      var nextGB = Util.cloneJson(pendingGlobalShell || {})
      var gbKeys = _sectionKeys("global_bar")
      for (var gbi = 0; gbi < gbKeys.length; gbi++) {
        var gbk = gbKeys[gbi]
        if (gbk in draftGlobalShell) nextGB[gbk] = draftGlobalShell[gbk]
        else delete nextGB[gbk]
      }
      pendingGlobalShell = nextGB
    } else if (sec === "global_display" || sec === "global_launcher" || sec === "global_screensaver") {
      if (sec === "global_display") pendingHyprGlobal = Util.cloneJson(draftHyprGlobal)
      var nextG = Util.cloneJson(pendingGlobalShell || {})
      var gKeys = _sectionKeys(sec)
      for (var gi = 0; gi < gKeys.length; gi++) {
        var gk = gKeys[gi]
        if (gk in draftGlobalShell) nextG[gk] = draftGlobalShell[gk]
        else delete nextG[gk]
      }
      pendingGlobalShell = nextG
    } else if (targetScope === allThemesToken) {
      var nextAllF = Util.cloneJson(pendingAllFontsDelta || {})
      var nextAllO = Util.cloneJson(pendingAllOvDelta || {})
      var nextPerF = Util.cloneJson(pendingThemeFontsDelta || {})
      var nextPerO = Util.cloneJson(pendingThemeOvDelta || {})

      for (var k in (draftAllTouchedKeys || {})) {
        if (shellKeySection(k) !== sec) continue
        var isFont = k.indexOf("roles.") === 0 || k.indexOf("apps.") === 0
        var resetMode = !!draftAllResetKeys[k]
        var val = resetMode ? null : (isFont ? draftThemeFonts[k] : draftThemeSettings[k])
        if (!resetMode && (val === undefined || val === null || String(val).trim() === "")) val = null

        if (isFont) {
          nextAllF[k] = val
          for (var ti = 0; ti < themes.length; ti++) {
            if (nextPerF[themes[ti]]) delete nextPerF[themes[ti]][k]
          }
        } else {
          nextAllO[k] = val
          for (var ti2 = 0; ti2 < themes.length; ti2++) {
            if (nextPerO[themes[ti2]]) delete nextPerO[themes[ti2]][k]
          }
        }
      }
      pendingAllFontsDelta = nextAllF
      pendingAllOvDelta = nextAllO
      pendingThemeFontsDelta = nextPerF
      pendingThemeOvDelta = nextPerO
    } else {
      var t = effectiveTargetTheme
      var nextPF = Util.cloneJson(pendingThemeFontsDelta || {})
      var nextPO = Util.cloneJson(pendingThemeOvDelta || {})
      if (!nextPF[t]) nextPF[t] = {}
      if (!nextPO[t]) nextPO[t] = {}

      var sKeys = _sectionKeys(sec)
      for (var si = 0; si < sKeys.length; si++) {
        var sk = sKeys[si]
        var isF = sk.indexOf("roles.") === 0 || sk.indexOf("apps.") === 0
        var curAllVal = _effectiveWithAllOnlyVal(t, isF ? "fonts" : "theme", sk)
        var baseVal = isF ? _baseFontForTheme(t, sk) : _baseSettingForTheme(t, sk)
        var dVal = isF ? draftThemeFonts[sk] : draftThemeSettings[sk]
        var dUndef = dVal === undefined || dVal === null || String(dVal).trim() === ""
        var aUndef = curAllVal === undefined || curAllVal === null || String(curAllVal).trim() === ""

        if (dUndef && aUndef) {
          if (isF) delete nextPF[t][sk]; else delete nextPO[t][sk]
        } else if (!dUndef && !aUndef && _scalarEqual(dVal, curAllVal)) {
          if (isF) delete nextPF[t][sk]; else delete nextPO[t][sk]
        } else {
          var bUndef = baseVal === undefined || baseVal === null || String(baseVal).trim() === ""
          var isBase = (dUndef && bUndef) || (!dUndef && !bUndef && _scalarEqual(dVal, baseVal))
          if (isF) nextPF[t][sk] = isBase ? null : dVal
          else nextPO[t][sk] = isBase ? null : dVal
        }
      }
      pendingThemeFontsDelta = nextPF
      pendingThemeOvDelta = nextPO
    }

    applyError = ""
    applyStatus = ""
    _syncDraftFromPending()
    _rebuildPendingItems()
  }

  function resetSectionDraftToDefaults(sectionId) {
    var sec = normalizeSectionId(sectionId || activeSectionId)
    if (sec === "global_theme") {
      draftTheme = currentTheme
      var nextGReset = Util.cloneJson(draftGlobalShell || {})
      var gtResetKeys = _sectionKeys("global_theme")
      for (var gri = 0; gri < gtResetKeys.length; gri++) delete nextGReset[gtResetKeys[gri]]
      draftGlobalShell = nextGReset
      return
    }
    if (sec === "global_bar") {
      draftBarConfig = _structuralBar(ShellConfig.builtinShellConfig.bar)
      var nextGBReset = Util.cloneJson(draftGlobalShell || {})
      var gbResetKeys = _sectionKeys("global_bar")
      for (var gbri = 0; gbri < gbResetKeys.length; gbri++) delete nextGBReset[gbResetKeys[gbri]]
      draftGlobalShell = nextGBReset
      return
    }
    if (sec === "global_display" || sec === "global_launcher" || sec === "global_screensaver") {
      if (sec === "global_display") draftHyprGlobal = SystemCore.defaultHyprGlobal()
      var nextG = Util.cloneJson(draftGlobalShell || {})
      var gKeys = _sectionKeys(sec)
      for (var gi = 0; gi < gKeys.length; gi++) delete nextG[gKeys[gi]]
      draftGlobalShell = nextG
      return
    }

    var t = effectiveTargetTheme
    var sKeys = _sectionKeys(sec)
    var nextDF = Util.cloneJson(draftThemeFonts || {})
    var nextDO = Util.cloneJson(draftThemeSettings || {})
    var touched = Util.cloneJson(draftAllTouchedKeys || {})
    var resets = Util.cloneJson(draftAllResetKeys || {})

    for (var si = 0; si < sKeys.length; si++) {
      var sk = sKeys[si]
      var isF = sk.indexOf("roles.") === 0 || sk.indexOf("apps.") === 0
      if (isF) {
        nextDF[sk] = _baseFontForTheme(t, sk)
      } else {
        var bVal = _baseSettingForTheme(t, sk)
        if (bVal === undefined) delete nextDO[sk]
        else nextDO[sk] = bVal
      }
      if (targetScope === allThemesToken) {
        touched[sk] = true
        resets[sk] = true
      }
    }
    draftThemeFonts = nextDF
    draftThemeSettings = nextDO
    if (targetScope === allThemesToken) {
      draftAllTouchedKeys = touched
      draftAllResetKeys = resets
    }
  }

  function stageResetAllDefaults() {
    pendingTheme = currentTheme
    pendingGlobalShell = ({})
    pendingHyprGlobal = SystemCore.defaultHyprGlobal()
    pendingBarConfig = _structuralBar(ShellConfig.builtinShellConfig.bar)
    pendingThemeFontsDelta = ({})
    pendingThemeOvDelta = ({})

    var allFReset = {}
    for (var fi = 0; fi < _fontKeys.length; fi++) {
      var fk = _fontKeys[fi]
      for (var ti = 0; ti < themes.length; ti++) {
        var cF = committedThemeFontsOv[themes[ti]] || {}
        if (fk in cF) { allFReset[fk] = null; break }
      }
    }
    var allOReset = {}
    for (var ti2 = 0; ti2 < themes.length; ti2++) {
      var cO = committedThemeOv[themes[ti2]] || {}
      for (var ok in cO) allOReset[ok] = null
    }
    pendingAllFontsDelta = allFReset
    pendingAllOvDelta = allOReset

    _syncDraftFromPending()
    applyError = ""
    applyStatus = ""
    _rebuildPendingItems()
  }

  // --- Formatting & Pending Queue ---
  function _formatVal(key, val) {
    if (key === "hypr_global:monitor_scale" || key === "monitor_scale") {
      var n = Number(val)
      return (isFinite(n) && n > 0) ? (n.toFixed(2) + "x") : "Auto (Hardware default)"
    }
    if (val === null) return "Theme default"
    if (val === undefined || String(val).trim() === "") return "Default"
    if (key === "cursor.size") return String(val) + "px"
    if (key === "screensaver.speed-ms") return String(val) + " ms"
    if (key === "screensaver.max-length") return String(val) + " seg"
    if (key === "screensaver.dim-brightness") return String(val) + "%"
    if (typeof val === "boolean") return val ? "On" : "Off"
    var s = String(val).trim().toLowerCase()
    if (s === "true") return "On"
    if (s === "false") return "Off"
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
        id: "theme:active", kind: "theme", scope: "global", scopeBadge: "GLOBAL",
        sectionId: "global_theme", sectionLabel: _sectionNames.global_theme,
        key: "active", label: "Active theme",
        fromText: currentTheme || "(none)", toText: pendingTheme
      })
    }

    var gKeys = _allKeys(globalShellOverrides, pendingGlobalShell)
    for (var gi = 0; gi < gKeys.length; gi++) {
      var gk = gKeys[gi]
      var inOld = gk in globalShellOverrides
      var inNew = gk in pendingGlobalShell
      if (inOld === inNew && (!inOld || _scalarEqual(globalShellOverrides[gk], pendingGlobalShell[gk]))) continue
      var gSec = shellKeySection(gk)
      out.push({
        id: "global_shell:" + gk, kind: "globalShell", scope: "global", scopeBadge: "GLOBAL",
        sectionId: gSec, sectionLabel: _sectionNames[gSec] || gSec,
        key: gk, label: _keyLabels[gk] || gk,
        fromText: inOld ? _formatVal(gk, globalShellOverrides[gk]) : "Default",
        toText: inNew ? _formatVal(gk, pendingGlobalShell[gk]) : "Default"
      })
    }

    var ch = hyprGlobalState || SystemCore.defaultHyprGlobal()
    var ph = pendingHyprGlobal || SystemCore.defaultHyprGlobal()
    var hKeys = _allKeys(ch, ph)
    for (var hi = 0; hi < hKeys.length; hi++) {
      var hk = hKeys[hi]
      if (_jsonEqual(ch[hk], ph[hk])) continue
      out.push({
        id: "hypr_global:" + hk, kind: "hyprGlobal", scope: "global", scopeBadge: "GLOBAL",
        sectionId: "global_display", sectionLabel: _sectionNames.global_display,
        key: hk, label: _keyLabels[hk] || hk,
        fromText: _formatVal(hk, ch[hk]), toText: _formatVal(hk, ph[hk])
      })
    }

    var cb = committedBarConfig
    var pb = pendingBarConfig
    var barPairs = [{ k: "position", lbl: "Bar screen edge" }, { k: "autohide", lbl: "Autohide bar" }]
    for (var bi = 0; bi < barPairs.length; bi++) {
      var bp = barPairs[bi]
      if (cb[bp.k] !== pb[bp.k]) {
        out.push({
          id: "bar:" + bp.k, kind: "barField", scope: "global", scopeBadge: "GLOBAL",
          sectionId: "global_bar", sectionLabel: _sectionNames.global_bar,
          key: bp.k, label: bp.lbl, fromText: _formatVal(bp.k, cb[bp.k]), toText: _formatVal(bp.k, pb[bp.k])
        })
      }
    }
    if (_barHasClock(cb) && _barHasClock(pb)) {
      var cFmt = _clockFormatOf(cb), pFmt = _clockFormatOf(pb)
      if (cFmt !== pFmt) {
        out.push({
          id: "bar:clockFormat", kind: "barClock", scope: "global", scopeBadge: "GLOBAL",
          sectionId: "global_bar", sectionLabel: _sectionNames.global_bar,
          key: "clockFormat", label: "Clock format preset", fromText: cFmt, toText: pFmt
        })
      }
    }
    if (!_jsonEqual(_layoutWithoutClockFmt(cb.layout), _layoutWithoutClockFmt(pb.layout))) {
      out.push({
        id: "bar:layout", kind: "barLayout", scope: "global", scopeBadge: "GLOBAL",
        sectionId: "global_bar", sectionLabel: _sectionNames.global_bar,
        key: "layout", label: "Bar widgets & order", fromText: "Current layout", toText: "Updated layout"
      })
    }

    // All-Themes broadcast items (1 compact card per touched key)
    var allGroups = [
      { kind: "allFont", map: pendingAllFontsDelta },
      { kind: "allTheme", map: pendingAllOvDelta }
    ]
    for (var ag = 0; ag < allGroups.length; ag++) {
      var gm = allGroups[ag].map || {}
      var ak = Object.keys(gm).sort()
      for (var ai = 0; ai < ak.length; ai++) {
        var key = ak[ai]
        var sec = shellKeySection(key)
        out.push({
          id: allGroups[ag].kind + ":" + key,
          kind: allGroups[ag].kind,
          scope: "all",
          scopeBadge: "ALL THEMES",
          sectionId: sec,
          sectionLabel: _sectionNames[sec] || sec,
          key: key,
          label: _keyLabels[key] || key,
          fromText: "Per-theme values",
          toText: gm[key] === null ? "Theme default (Reset)" : _formatVal(key, gm[key])
        })
      }
    }

    // Per-theme single-theme diffs
    for (var ti = 0; ti < themes.length; ti++) {
      var tn = themes[ti]
      var tGroups = [
        { kind: "themeFont", domain: "fonts", delta: pendingThemeFontsDelta[tn] || {} },
        { kind: "themeSetting", domain: "theme", delta: pendingThemeOvDelta[tn] || {} }
      ]
      for (var tg = 0; tg < tGroups.length; tg++) {
        var tMap = tGroups[tg].delta
        var tKeys = Object.keys(tMap).sort()
        for (var tki = 0; tki < tKeys.length; tki++) {
          var tk = tKeys[tki]
          var cOv = (tGroups[tg].domain === "fonts" ? committedThemeFontsOv[tn] : committedThemeOv[tn]) || {}
          var baseVal = (tGroups[tg].domain === "fonts" ? _baseFontForTheme(tn, tk) : _baseSettingForTheme(tn, tk))
          var fromVal = (tk in cOv) ? cOv[tk] : baseVal
          var toVal = (tMap[tk] === null) ? baseVal : tMap[tk]
          var same = (fromVal === undefined && toVal === undefined)
            || (fromVal !== undefined && toVal !== undefined && _scalarEqual(fromVal, toVal))
          if (same) continue
          var tSec = shellKeySection(tk)
          out.push({
            id: tGroups[tg].kind + ":" + tn + ":" + tk,
            kind: tGroups[tg].kind,
            scope: tn,
            scopeBadge: tn.toUpperCase(),
            themeName: tn,
            sectionId: tSec,
            sectionLabel: _sectionNames[tSec] || tSec,
            key: tk,
            label: _keyLabels[tk] || tk,
            fromText: _formatVal(tk, fromVal),
            toText: tMap[tk] === null ? (_formatVal(tk, baseVal) + " (Default)") : _formatVal(tk, toVal)
          })
        }
      }
    }

    pendingItems = out
  }

  function revertPendingItem(item) {
    if (!item || applying) return
    if (item.kind === "theme") {
      pendingTheme = currentTheme
    } else if (item.kind === "globalShell") {
      var nextG = Util.cloneJson(pendingGlobalShell || {})
      if (item.key in globalShellOverrides) nextG[item.key] = globalShellOverrides[item.key]
      else delete nextG[item.key]
      pendingGlobalShell = nextG
    } else if (item.kind === "hyprGlobal") {
      var nextHG = Util.cloneJson(pendingHyprGlobal || SystemCore.defaultHyprGlobal())
      nextHG[item.key] = hyprGlobalState[item.key]
      pendingHyprGlobal = nextHG
    } else if (item.kind === "barField") {
      var nextBF = _structuralBar(pendingBarConfig)
      nextBF[item.key] = committedBarConfig[item.key]
      pendingBarConfig = nextBF
    } else if (item.kind === "barClock") {
      var nextBC = _structuralBar(pendingBarConfig)
      var oldFmt = _clockFormatOf(committedBarConfig)
      var ctrC = nextBC.layout && Array.isArray(nextBC.layout.center) ? nextBC.layout.center : []
      for (var ci = 0; ci < ctrC.length; ci++) {
        if (ctrC[ci] && ctrC[ci].id === "hyprvibe.clock") ctrC[ci].format = oldFmt
      }
      pendingBarConfig = nextBC
    } else if (item.kind === "barLayout") {
      var nextBL = _structuralBar(pendingBarConfig)
      var curFmt = _barHasClock(nextBL) ? _clockFormatOf(nextBL) : _clockFormatOf(committedBarConfig)
      nextBL.layout = Util.cloneJson(committedBarConfig.layout)
      var ctrL = nextBL.layout && Array.isArray(nextBL.layout.center) ? nextBL.layout.center : []
      for (var li = 0; li < ctrL.length; li++) {
        if (ctrL[li] && ctrL[li].id === "hyprvibe.clock") ctrL[li].format = curFmt
      }
      pendingBarConfig = nextBL
    } else if (item.kind === "allFont") {
      var nextAF = Util.cloneJson(pendingAllFontsDelta || {})
      delete nextAF[item.key]
      pendingAllFontsDelta = nextAF
    } else if (item.kind === "allTheme") {
      var nextAO = Util.cloneJson(pendingAllOvDelta || {})
      delete nextAO[item.key]
      pendingAllOvDelta = nextAO
    } else if (item.kind === "themeFont") {
      var nextPF = Util.cloneJson(pendingThemeFontsDelta || {})
      if (nextPF[item.themeName]) delete nextPF[item.themeName][item.key]
      pendingThemeFontsDelta = nextPF
    } else if (item.kind === "themeSetting") {
      var nextPO = Util.cloneJson(pendingThemeOvDelta || {})
      if (nextPO[item.themeName]) delete nextPO[item.themeName][item.key]
      pendingThemeOvDelta = nextPO
    }
    _syncDraftFromPending()
    _rebuildPendingItems()
  }

  function discardAllPending() {
    if (applying) return
    pendingTheme = currentTheme
    pendingGlobalShell = Util.cloneJson(globalShellOverrides || {})
    pendingHyprGlobal = Util.cloneJson(hyprGlobalState || SystemCore.defaultHyprGlobal())
    pendingBarConfig = _structuralBar(committedBarConfig)
    pendingThemeFontsDelta = ({})
    pendingThemeOvDelta = ({})
    pendingAllFontsDelta = ({})
    pendingAllOvDelta = ({})
    applyError = ""
    applyStatus = ""
    _syncDraftFromPending()
    _rebuildPendingItems()
  }

  function _resolveThemeCli() {
    var candidates = [
      home + "/.local/bin/hyprvibe-theme",
      home + "/hyprvibe/bin/hyprvibe-theme",
      home + "/.local/share/hyprvibe/bin/hyprvibe-theme"
    ]
    for (var i = 0; i < candidates.length; i++) {
      if (SystemCore.pathExists(candidates[i])) return candidates[i]
    }
    return "hyprvibe-theme"
  }

  function _computeNextThemeOverrideMap(themeName, domain) {
    var cOv = Util.cloneJson((domain === "fonts" ? committedThemeFontsOv[themeName] : committedThemeOv[themeName]) || {})
    var aDelta = (domain === "fonts" ? pendingAllFontsDelta : pendingAllOvDelta) || {}
    var tDelta = (domain === "fonts" ? pendingThemeFontsDelta[themeName] : pendingThemeOvDelta[themeName]) || {}
    var maps = [aDelta, tDelta]
    for (var mi = 0; mi < maps.length; mi++) {
      var m = maps[mi]
      for (var k in m) {
        if (m[k] === null || m[k] === undefined || String(m[k]).trim() === "") delete cOv[k]
        else cOv[k] = m[k]
      }
    }
    // Strip redundant keys equal to that theme's factory defaults
    for (var ck in cOv) {
      var bVal = domain === "fonts" ? _baseFontForTheme(themeName, ck) : _baseSettingForTheme(themeName, ck)
      if (bVal !== undefined && _scalarEqual(cOv[ck], bVal)) delete cOv[ck]
    }
    return cOv
  }

  function _writeOrRemoveToml(path, map) {
    if (Object.keys(map || {}).length === 0) return SystemCore.deleteFileIfExists(path)
    return SystemCore.writeFileAtomic(path, SystemCore.renderShellToml(map))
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
      if (snap.themeChanged) {
        currentTheme = snap.theme
        if (targetScope === snap.prevTheme) targetScope = snap.theme
      }
      globalShellOverrides = Util.cloneJson(snap.globalShell)
      hyprGlobalState = Util.cloneJson(snap.hyprGlobal)
      committedBarConfig = _structuralBar(snap.bar)
      committedThemeFontsOv = Util.cloneJson(snap.fontsOvByTheme)
      committedThemeOv = Util.cloneJson(snap.themeOvByTheme)

      pendingTheme = currentTheme
      pendingGlobalShell = Util.cloneJson(globalShellOverrides)
      pendingHyprGlobal = Util.cloneJson(hyprGlobalState)
      pendingBarConfig = _structuralBar(committedBarConfig)
      pendingThemeFontsDelta = ({})
      pendingThemeOvDelta = ({})
      pendingAllFontsDelta = ({})
      pendingAllOvDelta = ({})
    }
    _syncDraftFromPending()
    _rebuildPendingItems()
    if (snap && snap.globalShellChanged) {
      SystemCore.syncIconTheme()
    }
    if (snap && !snap.ranThemeSet && (snap.globalShellChanged || snap.hyprGlobalChanged)) {
      Quickshell.execDetached([_resolveThemeCli(), "sync-appearance"])
    }
    applyError = ""
    applyStatus = "Applied & reloaded cleanly"
  }

  function applyPendingChanges() {
    if (applying || !hasPendingChanges) return

    var snapTheme = pendingTheme || currentTheme
    var prevTheme = currentTheme
    var themeChanged = !!(snapTheme && snapTheme !== currentTheme)
    var snapGlobalShell = Util.cloneJson(pendingGlobalShell || {})
    var snapHyprGlobal = Util.cloneJson(pendingHyprGlobal || SystemCore.defaultHyprGlobal())
    var snapBar = _structuralBar(pendingBarConfig)

    var globalShellChanged = !_mapsEqual(snapGlobalShell, globalShellOverrides)
    var hyprGlobalChanged = !_jsonEqual(snapHyprGlobal, hyprGlobalState)
    var barChanged = !_jsonEqual(snapBar, committedBarConfig)

    var nextFontsByT = {}
    var nextThemeByT = {}
    var touchedByT = {}
    for (var i = 0; i < themes.length; i++) {
      var tn = themes[i]
      nextFontsByT[tn] = _computeNextThemeOverrideMap(tn, "fonts")
      nextThemeByT[tn] = _computeNextThemeOverrideMap(tn, "theme")
      touchedByT[tn] = !_mapsEqual(nextFontsByT[tn], committedThemeFontsOv[tn] || {})
        || !_mapsEqual(nextThemeByT[tn], committedThemeOv[tn] || {})
    }
    var activeThemeTouched = !!touchedByT[snapTheme]
    var needThemeSet = themeChanged || activeThemeTouched

    applying = true
    applyError = ""
    applyStatus = "Applying changes..."
    _procErrText = ""
    _applySnapshot = {
      theme: snapTheme,
      prevTheme: prevTheme,
      globalShell: snapGlobalShell,
      hyprGlobal: snapHyprGlobal,
      bar: snapBar,
      fontsOvByTheme: nextFontsByT,
      themeOvByTheme: nextThemeByT,
      themeChanged: themeChanged,
      globalShellChanged: globalShellChanged,
      hyprGlobalChanged: hyprGlobalChanged,
      barChanged: barChanged,
      ranThemeSet: needThemeSet
    }

    SystemCore.ensureDir(hvConfigDir)
    SystemCore.ensureDir(themeOverridesDir)

    if (globalShellChanged && !_writeOrRemoveToml(root.globalShellPath, snapGlobalShell)) {
      _finalizeApply(false, "Failed writing " + root.globalShellPath)
      return
    }
    if (hyprGlobalChanged && !SystemCore.writeFileAtomic(root.hyprGlobalPath, SystemCore.renderHyprGlobal(snapHyprGlobal))) {
      _finalizeApply(false, "Failed writing " + root.hyprGlobalPath)
      return
    }
    if (barChanged) {
      ShellConfig.beforeBarLayoutPersist()
      var fullBar = Util.cloneJson(snapBar)
      ShellConfig.persistShellConfig({ version: 1, bar: fullBar })
    }

    for (var ti = 0; ti < themes.length; ti++) {
      var t = themes[ti]
      if (!touchedByT[t]) continue
      var ovDir = themeOverridesDir + "/" + t
      SystemCore.ensureDir(ovDir)
      if (!_writeOrRemoveToml(ovDir + "/fonts.toml", nextFontsByT[t])) {
        _finalizeApply(false, "Failed writing " + ovDir + "/fonts.toml")
        return
      }
      if (!_writeOrRemoveToml(ovDir + "/theme.toml", nextThemeByT[t])) {
        _finalizeApply(false, "Failed writing " + ovDir + "/theme.toml")
        return
      }
    }

    if (globalShellChanged) {
      ThemeStore.loadGlobalShell(SystemCore.renderShellToml(snapGlobalShell))
      if (!needThemeSet && !hyprGlobalChanged) Style.scheduleRefresh()
    }

    if (needThemeSet) {
      applyProc.command = [_resolveThemeCli(), "set", snapTheme]
      applyProc.running = true
    } else if (hyprGlobalChanged) {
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
      if (snap && snap.ranThemeSet) {
        var curColors = SystemCore.readFileText(ThemeStore.currentThemePath + "/colors.toml")
        var curShell = SystemCore.readFileText(ThemeStore.currentThemePath + "/shell.toml")
        if (curColors) ThemeStore.loadColors(curColors)
        if (curShell) ThemeStore.loadShell(curShell)
      }
      if (snap && snap.hyprGlobalChanged && snap.hyprGlobal) {
        if (snap.hyprGlobal.rounding !== undefined) Style.hyprCornerRadius = Number(snap.hyprGlobal.rounding)
        if (snap.hyprGlobal.gaps_out !== undefined) Style.gapsOut = Number(snap.hyprGlobal.gaps_out)
        if (snap.hyprGlobal.border_size !== undefined) Style.borderSize = Number(snap.hyprGlobal.border_size)
      }
      if (snap && snap.globalShellChanged) {
        ThemeStore.loadGlobalShell(SystemCore.renderShellToml(snap.globalShell))
      }
      Style.refresh()
      if (snap && snap.hyprGlobalChanged && !monitorScaleProc.running) monitorScaleProc.running = true
      root._finalizeApply(true, "")
    }
  }

  property Process monitorScaleProc: Process {
    id: monitorScaleProc
    command: ["hyprctl", "-j", "monitors"]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var arr = JSON.parse(String(text || "[]"))
          if (Array.isArray(arr) && arr.length > 0) {
            var mon = null
            for (var i = 0; i < arr.length; i++) {
              if (arr[i] && arr[i].focused) { mon = arr[i]; break }
            }
            if (!mon) mon = arr[0]
            var sc = mon ? Number(mon.scale) : NaN
            if (isFinite(sc) && sc > 0.2) root.detectedMonitorScale = Math.round(sc * 100) / 100
          }
        } catch (e) {}
      }
    }
  }

  function _applyLoadedThemeName(rawName) {
    var fallback = (root.themes && root.themes.indexOf("monochrome") >= 0)
      ? "monochrome"
      : (root.themes && root.themes.length > 0 ? root.themes[0] : "monochrome")
    var nextName = String(rawName || "").trim() || fallback
    var prev = root.currentTheme
    root.currentTheme = nextName
    if (nextName !== prev && !root.hasPendingChanges) {
      root._reloadThemeCaches()
    }
    if (!root.targetScope || (!root.hasPendingChanges && root.targetScope === prev)) {
      root.targetScope = nextName
      root._syncDraftFromPending()
    } else if (nextName !== prev && !root.hasPendingChanges) {
      root._syncDraftFromPending()
    }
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

  property Connections shellConfigSync: Connections {
    target: ShellConfig
    function onBarConfigChanged() {
      if (root.applying) return
      var prevStructural = root.committedBarConfig
      var loadedStructural = root._structuralBar(ShellConfig.barConfig)
      if (root._jsonEqual(prevStructural, loadedStructural)) return
      root.committedBarConfig = loadedStructural
      if (!root._hasPendingBaseline || !root.hasPendingChanges || root._jsonEqual(root.pendingBarConfig, prevStructural)) {
        var wasBarDirty = !root._jsonEqual(root.draftBarConfig, root.pendingBarConfig)
        root.pendingBarConfig = root._structuralBar(loadedStructural)
        if (!wasBarDirty) root.draftBarConfig = root._structuralBar(loadedStructural)
        root._rebuildPendingItems()
      }
    }
  }

  Component.onCompleted: {
    SystemCore.ensureDir(hvConfigDir)
  }
}

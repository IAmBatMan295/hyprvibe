pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import HyprVibeLauncher
import "../Config"
import "../Models/SettingsModel.js" as SettingsModel

// Central staged-configuration service with clean Global vs Per-Theme separation:
// - Global domain: Active Theme, Display & Geometry, Bar Layout, Launcher, Screensaver
//   -> ~/.config/hyprvibe/global-shell.toml, ~/.config/hyprvibe/hypr-global.lua, ~/.config/quickshell/user-shell.json
// - Per-Theme domain (Fonts, Surfaces & Transparency, Hyprland & Effects)
//   -> ~/.config/hyprvibe/theme-scope.toml controls "global" vs "per-theme" independently per tab.
//   -> When global: ~/.config/hyprvibe/global-overrides/{fonts,surfaces,hyprland}.toml (skips theme defaults).
//   -> When per-theme: ~/.config/hyprvibe/theme-overrides/<theme>/{fonts.toml,theme.toml} (git-clean overlays).
// In memory, per-theme overrides live in ONE unified map per theme and split into fonts.toml/theme.toml at persist time.
QtObject {
  id: root

  readonly property string home: Quickshell.env("HOME")
  readonly property string hvConfigDir: home + "/.config/hyprvibe"
  readonly property string globalShellPath: hvConfigDir + "/global-shell.toml"
  readonly property string hyprGlobalPath: hvConfigDir + "/hypr-global.lua"
  readonly property string themeScopePath: Quickshell.env("HYPRVIBE_THEME_SCOPE_FILE") || (hvConfigDir + "/theme-scope.toml")
  readonly property string globalOverridesDir: Quickshell.env("HYPRVIBE_GLOBAL_OVERRIDES_DIR") || (hvConfigDir + "/global-overrides")
  readonly property string currentThemePath: home + "/.local/state/hyprvibe/current/theme.name"
  readonly property string repoRoot: {
    var envThemes = Quickshell.env("HYPRVIBE_THEMES_DIR")
    if (envThemes) return ""
    var recorded = String(SystemCore.readFileText(home + "/.local/state/hyprvibe/repo.path") || "").trim()
    if (recorded && SystemCore.pathExists(recorded + "/themes")) return recorded
    return SystemCore.pathExists(home + "/hyprvibe/themes") ? (home + "/hyprvibe") : (home + "/.local/share/hyprvibe")
  }
  readonly property string repoThemesDir: Quickshell.env("HYPRVIBE_THEMES_DIR") || (repoRoot + "/themes")
  readonly property string userThemesDir: home + "/.config/hyprvibe/themes"
  readonly property string themeOverridesDir: Quickshell.env("HYPRVIBE_THEME_OVERRIDES_DIR") || (hvConfigDir + "/theme-overrides")

  property var themes: []
  property string currentTheme: ""
  property bool _fontsLoaded: false
  property string activePicker: ""
  property var fontFamilies: ["JetBrainsMono Nerd Font", "monospace"]

  signal pickerRequested(string kind, var opts, var callback)

  // Committed baselines
  property var globalShellOverrides: ({})
  property var hyprGlobalState: SystemCore.defaultHyprGlobal()
  property var committedBarConfig: _structuralBar(ShellConfig.builtinShellConfig.bar)
  property var committedScope: SettingsModel.defaultScope()
  property var committedGlobalOv: SettingsModel.defaultGlobalOv()
  property var committedThemeBases: ({})  // { theme: { font + theme defaults } }
  property var committedThemeOv: ({})     // { theme: { unified font + visual + hyprland overrides } }

  // Pending staged state
  property string pendingTheme: ""
  property var pendingGlobalShell: ({})
  property var pendingHyprGlobal: SystemCore.defaultHyprGlobal()
  property var pendingBarConfig: _structuralBar(ShellConfig.builtinShellConfig.bar)
  property var pendingScope: SettingsModel.defaultScope()
  property var pendingGlobalOv: SettingsModel.defaultGlobalOv()
  property var pendingThemeDelta: ({})    // { theme: { key: val|null } }
  property bool _hasPendingBaseline: false

  // Active editor scope & draft
  property string activeSectionId: "global_theme"
  property string targetScope: ""
  property string draftTheme: ""
  property var draftGlobalShell: ({})
  property var draftHyprGlobal: SystemCore.defaultHyprGlobal()
  property var draftBarConfig: _structuralBar(ShellConfig.builtinShellConfig.bar)
  property var draftScope: SettingsModel.defaultScope()
  property var draftThemeOv: ({})
  property var draftDemotedGlobalSnapshot: ({})

  // Derived read-only projection kept for consumers inspecting font entries by key
  readonly property var draftThemeFonts: SettingsModel.splitThemeMap(draftThemeOv).fonts

  readonly property bool activeSectionIsThemed: sectionScope(activeSectionId) === "theme"
  readonly property bool activeSectionIsGlobal: activeSectionIsThemed && isTabGlobal(activeSectionId)
  readonly property string effectiveTargetTheme: (targetScope && themes.indexOf(targetScope) >= 0)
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

  readonly property var builtInWidgets: SettingsModel.BUILT_IN_WIDGETS
  readonly property var sections: SettingsModel.SECTIONS
  readonly property var _sectionNames: SettingsModel.SECTION_NAMES
  readonly property var _keyLabels: SettingsModel.KEY_LABELS
  readonly property var _tabKeys: SettingsModel.TAB_KEYS

  // Built-in defaults sourced once from templates/defaults.toml via SystemCore (refreshed in refreshEnvironment)
  property var _canonicalDefaults: SystemCore.canonicalDefaults() || ({})
  readonly property var _builtinFontSizeDefaults: SystemCore.defaultFontSizes()
  readonly property var _builtinThemeSettingsDefaults: SettingsModel.buildBuiltinThemeDefaults(
    _canonicalDefaults,
    SystemCore.defaultHyprTheme()
  )

  function _modelCtx() {
    var canon = _canonicalDefaults || ({})
    return {
      themes: themes || [],
      effectiveTargetTheme: effectiveTargetTheme,
      defaultFontFamily: String(canon["fonts.family"] || "JetBrainsMono Nerd Font"),
      builtinFontSizeDefaults: _builtinFontSizeDefaults,
      builtinThemeSettingsDefaults: _builtinThemeSettingsDefaults,
      committedScope: committedScope,
      pendingScope: pendingScope,
      draftScope: draftScope,
      committedGlobalOv: committedGlobalOv,
      pendingGlobalOv: pendingGlobalOv,
      committedThemeBases: committedThemeBases,
      committedThemeOv: committedThemeOv,
      pendingThemeDelta: pendingThemeDelta,
      draftThemeOv: draftThemeOv,
      draftDemotedGlobalSnapshot: draftDemotedGlobalSnapshot
    }
  }

  function isTabGlobal(secId) {
    var tab = SettingsModel.tabKeyForSection(secId)
    return tab ? (draftScope && draftScope[tab] === "global") : false
  }

  function normalizeSectionId(secId) { return SettingsModel.normalizeSectionId(secId) }
  function sectionScope(secId) { return SettingsModel.sectionScope(secId) }
  function shellKeySection(fullKey) { return SettingsModel.shellKeySection(fullKey) }
  function widgetLabel(widgetId) { return SettingsModel.widgetLabel(widgetId) }
  function navGroups() { return SettingsModel.buildNavGroups() }
  function sectionMeta(secId) { return SettingsModel.sectionMeta(secId) }
  function declarativeSection(secId) { return SettingsModel.declarativeSection(secId) }
  function fontRoleGroups() { return SettingsModel.FONT_ROLE_GROUPS }
  function schemaEntry(key) { return SettingsModel.schemaEntry(key) }

  function targetScopeLabel(scope) {
    var s = String(scope || "").trim()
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

  function _syncDraftFromPending() {
    draftTheme = pendingTheme
    draftGlobalShell = Util.cloneJson(pendingGlobalShell || {})
    draftHyprGlobal = Util.cloneJson(pendingHyprGlobal || SystemCore.defaultHyprGlobal())
    draftBarConfig = _structuralBar(pendingBarConfig)
    draftScope = Util.cloneJson(pendingScope || SettingsModel.defaultScope())
    draftDemotedGlobalSnapshot = ({})

    var ctx = _modelCtx()
    var t = effectiveTargetTheme
    var out = {}
    for (var ti = 0; ti < _tabKeys.length; ti++) {
      var tab = _tabKeys[ti]
      var secId = SettingsModel.sectionForTabKey(tab)
      var keys = SettingsModel.sectionKeys(secId)
      var isGlob = draftScope[tab] === "global"
      for (var ki = 0; ki < keys.length; ki++) {
        var k = keys[ki]
        var eff = isGlob
          ? SettingsModel.effectiveGlobalVal(ctx, tab, k)
          : SettingsModel.effectivePendingVal(ctx, t, k)
        if (SettingsModel.isFontKey(k) || (eff !== undefined && eff !== null && String(eff).trim() !== "")) {
          out[k] = eff
        }
      }
    }
    draftThemeOv = out
  }

  function ensureFontFamiliesLoaded() {
    if (root._fontsLoaded) return
    root._fontsLoaded = true
    var fonts = SystemCore.listFontFamilies()
    if (fonts && fonts.length > 0) root.fontFamilies = fonts
  }

  function requestPicker(kind, opts, callback) {
    var k = String(kind || "").trim()
    var o = opts || ({})
    if (k === "fonts" && !o.roleKey) ensureFontFamiliesLoaded()
    root.activePicker = k
    root.pickerRequested(k, o, callback)
  }

  function releaseTransientMemory() {
    root._fontsLoaded = false
    root.fontFamilies = ["JetBrainsMono Nerd Font", "monospace"]
    if (!root.hasPendingChanges) {
      root.committedThemeBases = ({})
      root.committedThemeOv = ({})
      root.draftThemeOv = ({})
    }
  }

  function _reloadThemeCaches() {
    var scopeRaw = SystemCore.readFileText(root.themeScopePath)
    var parsedScope = scopeRaw ? SystemCore.parseShellToml(scopeRaw) : ({})
    var nextScope = SettingsModel.defaultScope()
    for (var si = 0; si < _tabKeys.length; si++) {
      var tab = _tabKeys[si]
      if (String(parsedScope["scope." + tab] || "").trim() === "global") {
        nextScope[tab] = "global"
      }
    }
    root.committedScope = nextScope

    var nextGlobalOv = SettingsModel.defaultGlobalOv()
    for (var gi = 0; gi < _tabKeys.length; gi++) {
      var gtab = _tabKeys[gi]
      var gRaw = SystemCore.readFileText(root.globalOverridesDir + "/" + gtab + ".toml")
      nextGlobalOv[gtab] = gRaw ? SystemCore.parseShellToml(gRaw) : ({})
    }
    root.committedGlobalOv = nextGlobalOv

    var bases = {}
    var unifiedOv = {}
    for (var i = 0; i < root.themes.length; i++) {
      var t = root.themes[i]
      bases[t] = SystemCore.loadThemeBaseValues(root.repoThemesDir, root.userThemesDir, t)
      var fRaw = SystemCore.readFileText(root.themeOverridesDir + "/" + t + "/fonts.toml")
      var tRaw = SystemCore.readFileText(root.themeOverridesDir + "/" + t + "/theme.toml")
      unifiedOv[t] = SettingsModel.mergeMaps(
        fRaw ? SystemCore.parseShellToml(fRaw) : ({}),
        tRaw ? SystemCore.parseShellToml(tRaw) : ({})
      )
    }
    root.committedThemeBases = bases
    root.committedThemeOv = unifiedOv
  }

  function refreshEnvironment() {
    root._canonicalDefaults = SystemCore.canonicalDefaults() || ({})
    root.themes = SystemCore.listThemes(repoThemesDir, userThemesDir)
    if (!monitorScaleProc.running) monitorScaleProc.running = true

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
      root.pendingScope = Util.cloneJson(root.committedScope)
      root.pendingGlobalOv = Util.cloneJson(root.committedGlobalOv)
      root.pendingThemeDelta = ({})
      if (!root.targetScope || root.themes.indexOf(root.targetScope) < 0) {
        root.targetScope = root.currentTheme
      }
      root._hasPendingBaseline = true
      root._rebuildPendingItems()
    }
    root._syncDraftFromPending()
  }

  function setTargetScope(scope) {
    var next = String(scope || "").trim()
    if (root.themes.indexOf(next) < 0) next = root.currentTheme
    if (next === root.targetScope) return
    root.targetScope = next
    root._syncDraftFromPending()
  }

  function enableGlobalForSection(secId) {
    var tab = SettingsModel.tabKeyForSection(secId || activeSectionId)
    if (!tab) return
    var nextScope = Util.cloneJson(draftScope || SettingsModel.defaultScope())
    nextScope[tab] = "global"
    draftScope = nextScope
    var nextSnap = Util.cloneJson(draftDemotedGlobalSnapshot || {})
    delete nextSnap[tab]
    draftDemotedGlobalSnapshot = nextSnap
  }

  function disableGlobalForSection(secId) {
    var sec = normalizeSectionId(secId || activeSectionId)
    var tab = SettingsModel.tabKeyForSection(sec)
    if (!tab) return
    var isPendingGlobal = !!(pendingScope && pendingScope[tab] === "global")
    if (isPendingGlobal) {
      var keys = SettingsModel.sectionKeys(sec)
      var snap = {}
      for (var i = 0; i < keys.length; i++) snap[keys[i]] = draftThemeOv[keys[i]]
      var nextSnaps = Util.cloneJson(draftDemotedGlobalSnapshot || {})
      nextSnaps[tab] = snap
      draftDemotedGlobalSnapshot = nextSnaps
    } else if (draftDemotedGlobalSnapshot && (tab in draftDemotedGlobalSnapshot)) {
      var cleanSnaps = Util.cloneJson(draftDemotedGlobalSnapshot)
      delete cleanSnaps[tab]
      draftDemotedGlobalSnapshot = cleanSnaps
    }

    var nextScope = Util.cloneJson(draftScope || SettingsModel.defaultScope())
    nextScope[tab] = "per-theme"
    draftScope = nextScope

    if (isPendingGlobal && currentTheme && themes.indexOf(currentTheme) >= 0) {
      targetScope = currentTheme
    }
  }

  function enterSection(sectionId) {
    activeSectionId = normalizeSectionId(sectionId)
    root._syncDraftFromPending()
  }

  function discardSectionDraft(sectionId) {
    root._syncDraftFromPending()
  }

  // --- Global Readers / Mutators ---
  function _resolveIn(map, keys, fallback) {
    var list = Array.isArray(keys) ? keys : [keys]
    for (var i = 0; i < list.length; ++i) {
      var k = list[i]
      if (map && (k in map) && map[k] !== undefined && map[k] !== null && String(map[k]).trim() !== "") return map[k]
    }
    return fallback
  }

  function draftGlobalStr(keys, fallback) {
    var v = _resolveIn(draftGlobalShell, keys, fallback)
    return v === undefined || v === null ? fallback : String(v).trim()
  }

  function draftGlobalInt(keys, fallback) {
    var v = _resolveIn(draftGlobalShell, keys, undefined)
    var n = v === undefined ? NaN : parseInt(String(v), 10)
    return isFinite(n) ? n : fallback
  }

  function draftGlobalReal(keys, fallback) {
    var v = _resolveIn(draftGlobalShell, keys, undefined)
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
    return SettingsModel.layoutHasWidget(draftBarConfig ? draftBarConfig.layout : null, region, widgetId)
  }

  function toggleDraftBarWidget(region, widgetId, enabled) {
    var next = _structuralBar(draftBarConfig)
    if (widgetId === "hyprvibe.clock" && !enabled) {
      var prevFmt = _clockFormatOf(next)
      if (_barHasClock(next) && prevFmt) _stashedClockFormat = prevFmt
    }
    next.layout = SettingsModel.toggleBarWidget(next.layout, region, widgetId, enabled)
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
    next.layout = SettingsModel.moveBarWidget(next.layout, region, fromIndex, toIndex)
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
    return _clockFormatOf(draftBarConfig)
  }

  // --- Per-Theme Readers / Mutators (backed by unified draftThemeOv) ---
  function draftThemeFontStr(fullKey, fallback) {
    var v = draftThemeOv ? draftThemeOv[fullKey] : undefined
    return (v !== undefined && v !== null && String(v).trim() !== "") ? String(v).trim() : (fallback || "JetBrainsMono Nerd Font")
  }

  function draftThemeFontInt(fullKey, fallback) {
    var v = draftThemeOv ? draftThemeOv[fullKey] : undefined
    var n = parseInt(v, 10)
    return isFinite(n) ? n : fallback
  }

  function draftThemeFontWeight(fullKey) {
    var v = draftThemeOv ? draftThemeOv[fullKey] : undefined
    var n = parseInt(v, 10)
    return (isFinite(n) && n >= 100 && n <= 900) ? n : 0
  }

  function draftThemeFontIsOverridden(fullKey) {
    var rawVal = draftThemeOv ? draftThemeOv[fullKey] : undefined
    var curStr = (rawVal !== undefined && rawVal !== null) ? String(rawVal).trim() : ""
    var ctx = _modelCtx()
    var base = isTabGlobal("theme_fonts")
      ? SettingsModel.builtinDefaultForKey(ctx, fullKey)
      : SettingsModel.baseValueForTheme(ctx, effectiveTargetTheme, fullKey)
    return !SettingsModel.scalarEqual(curStr, base)
  }

  function setDraftThemeFont(fullKey, value) {
    var cleaned = String(value || "").trim()
    var next = Util.cloneJson(draftThemeOv || {})
    var ctx = _modelCtx()
    var defVal = isTabGlobal("theme_fonts")
      ? SettingsModel.builtinDefaultForKey(ctx, fullKey)
      : SettingsModel.baseValueForTheme(ctx, effectiveTargetTheme, fullKey)
    var nextVal = cleaned.length > 0 ? cleaned : defVal
    if (fullKey.indexOf("weights.") === 0 && (cleaned === "" || cleaned === "0")) {
      nextVal = ""
    }
    next[fullKey] = nextVal

    // When changing a font family in either Global or Per-Theme mode, auto-reset its matching weight if unavailable
    if (fullKey.indexOf("roles.") === 0 || fullKey.indexOf("apps.") === 0) {
      var roleSuffix = fullKey.substr(fullKey.indexOf(".") + 1)
      var wk = "weights." + roleSuffix
      var curW = parseInt(next[wk], 10)
      if (isFinite(curW) && curW >= 100 && curW <= 900) {
        var avail = SystemCore.listFontWeights(nextVal)
        if (avail && avail.length > 0) {
          var found = false
          for (var wi = 0; wi < avail.length; ++wi) {
            if (parseInt(avail[wi].weight, 10) === curW) { found = true; break }
          }
          if (!found) next[wk] = ""
        }
      }
    }

    draftThemeOv = next
  }

  function draftThemeStr(keys, fallback) {
    var v = _resolveIn(draftThemeOv, keys, fallback)
    return v === undefined || v === null ? fallback : String(v).trim()
  }

  function draftThemeInt(keys, fallback) {
    var v = _resolveIn(draftThemeOv, keys, undefined)
    var n = v === undefined ? NaN : parseInt(String(v), 10)
    return isFinite(n) ? n : fallback
  }

  function draftThemeReal(keys, fallback) {
    var v = _resolveIn(draftThemeOv, keys, undefined)
    var n = v === undefined ? NaN : Number(v)
    return isFinite(n) ? n : fallback
  }

  function draftThemeBool(keys, fallback) {
    var v = _resolveIn(draftThemeOv, keys, undefined)
    if (v === undefined || v === null) return fallback
    var low = String(v).trim().toLowerCase()
    if (low === "true" || low === "1" || low === "yes" || low === "on") return true
    if (low === "false" || low === "0" || low === "no" || low === "off") return false
    return fallback
  }

  function setDraftThemeSetting(fullKey, value) {
    var next = Util.cloneJson(draftThemeOv || {})
    if (value === undefined || value === null || String(value).trim() === "") delete next[fullKey]
    else next[fullKey] = value
    draftThemeOv = next
  }

  function draftThemeHyprInt(field) {
    return draftThemeInt(["hyprland." + field], SystemCore.defaultHyprTheme()[field])
  }

  function draftThemeHyprReal(field) {
    return draftThemeReal(["hyprland." + field], SystemCore.defaultHyprTheme()[field])
  }

  function draftThemeHyprBool(field) {
    return draftThemeBool(["hyprland." + field], SystemCore.defaultHyprTheme()[field])
  }

  function setDraftThemeHyprField(field, value) {
    setDraftThemeSetting("hyprland." + field, value)
  }

  // --- Dirty Checking, Save & Reset ---
  function _globalKeysDirty(secId) {
    var keys = SettingsModel.sectionKeys(secId)
    for (var i = 0; i < keys.length; i++) {
      var k = keys[i]
      if (((k in draftGlobalShell) !== (k in pendingGlobalShell))
          || !SettingsModel.scalarEqual(draftGlobalShell[k], pendingGlobalShell[k])) return true
    }
    return false
  }

  function _stageGlobalKeys(secId) {
    var next = Util.cloneJson(pendingGlobalShell || {})
    var keys = SettingsModel.sectionKeys(secId)
    for (var i = 0; i < keys.length; i++) {
      var k = keys[i]
      if (k in draftGlobalShell) next[k] = draftGlobalShell[k]
      else delete next[k]
    }
    pendingGlobalShell = next
  }

  function _resetGlobalKeys(secId) {
    var next = Util.cloneJson(draftGlobalShell || {})
    var keys = SettingsModel.sectionKeys(secId)
    for (var i = 0; i < keys.length; i++) delete next[keys[i]]
    draftGlobalShell = next
  }

  function sectionDraftDirty(sectionId) {
    var sec = normalizeSectionId(sectionId || activeSectionId)
    if (sectionScope(sec) === "theme") {
      return SettingsModel.isThemeSectionDirty(_modelCtx(), sec)
    }
    if (sec === "global_theme" && String(draftTheme || "") !== String(pendingTheme || "")) return true
    if (sec === "global_bar" && !SettingsModel.jsonEqual(draftBarConfig, pendingBarConfig)) return true
    if (sec === "global_display" && !SettingsModel.jsonEqual(draftHyprGlobal, pendingHyprGlobal)) return true
    return _globalKeysDirty(sec)
  }

  function saveSectionDraft(sectionId) {
    var sec = normalizeSectionId(sectionId || activeSectionId)
    if (sectionScope(sec) === "theme") {
      var staged = SettingsModel.stageThemeSectionDraft(_modelCtx(), sec)
      pendingScope = staged.pendingScope
      pendingGlobalOv = staged.pendingGlobalOv
      pendingThemeDelta = staged.pendingThemeDelta
    } else {
      if (sec === "global_theme") pendingTheme = draftTheme
      else if (sec === "global_bar") pendingBarConfig = _structuralBar(draftBarConfig)
      else if (sec === "global_display") pendingHyprGlobal = Util.cloneJson(draftHyprGlobal)
      _stageGlobalKeys(sec)
    }

    applyError = ""
    applyStatus = ""
    _syncDraftFromPending()
    _rebuildPendingItems()
  }

  function resetSectionDraftToDefaults(sectionId) {
    var sec = normalizeSectionId(sectionId || activeSectionId)
    if (sectionScope(sec) !== "theme") {
      if (sec === "global_theme") draftTheme = currentTheme
      else if (sec === "global_bar") draftBarConfig = _structuralBar(ShellConfig.builtinShellConfig.bar)
      else if (sec === "global_display") draftHyprGlobal = SystemCore.defaultHyprGlobal()
      _resetGlobalKeys(sec)
      return
    }

    var ctx = _modelCtx()
    var isGlob = isTabGlobal(sec)
    var t = effectiveTargetTheme
    var sKeys = SettingsModel.sectionKeys(sec)
    var nextDO = Util.cloneJson(draftThemeOv || {})

    for (var si = 0; si < sKeys.length; si++) {
      var sk = sKeys[si]
      var defVal = isGlob
        ? SettingsModel.builtinDefaultForKey(ctx, sk)
        : SettingsModel.baseValueForTheme(ctx, t, sk)
      if (SettingsModel.isFontKey(sk)) nextDO[sk] = defVal
      else if (defVal === undefined) delete nextDO[sk]
      else nextDO[sk] = defVal
    }
    draftThemeOv = nextDO
  }

  function stageResetAllDefaults() {
    pendingTheme = currentTheme
    pendingGlobalShell = ({})
    pendingHyprGlobal = SystemCore.defaultHyprGlobal()
    pendingBarConfig = _structuralBar(ShellConfig.builtinShellConfig.bar)
    pendingScope = SettingsModel.defaultScope()
    pendingGlobalOv = SettingsModel.defaultGlobalOv()

    var nextDelta = {}
    for (var ti = 0; ti < themes.length; ti++) {
      var tn = themes[ti]
      nextDelta[tn] = {}
      var cOv = committedThemeOv[tn] || {}
      for (var k in cOv) nextDelta[tn][k] = null
    }
    pendingThemeDelta = nextDelta

    _syncDraftFromPending()
    applyError = ""
    applyStatus = ""
    _rebuildPendingItems()
  }

  // --- Formatting & Pending Queue ---
  function _barHasClock(barCfg) {
    return SettingsModel.layoutHasWidget(barCfg ? barCfg.layout : null, "center", "hyprvibe.clock")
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

    var gKeys = SettingsModel.allKeys(globalShellOverrides, pendingGlobalShell)
    for (var gi = 0; gi < gKeys.length; gi++) {
      var gk = gKeys[gi]
      var inOld = gk in globalShellOverrides
      var inNew = gk in pendingGlobalShell
      if (inOld === inNew && (!inOld || SettingsModel.scalarEqual(globalShellOverrides[gk], pendingGlobalShell[gk]))) continue
      var gSec = shellKeySection(gk)
      out.push({
        id: "global_shell:" + gk, kind: "globalShell", scope: "global", scopeBadge: "GLOBAL",
        sectionId: gSec, sectionLabel: _sectionNames[gSec] || gSec,
        key: gk, label: _keyLabels[gk] || gk,
        fromText: inOld ? SettingsModel.formatVal(gk, globalShellOverrides[gk]) : "Default",
        toText: inNew ? SettingsModel.formatVal(gk, pendingGlobalShell[gk]) : "Default"
      })
    }

    var ch = hyprGlobalState || SystemCore.defaultHyprGlobal()
    var ph = pendingHyprGlobal || SystemCore.defaultHyprGlobal()
    var hKeys = SettingsModel.allKeys(ch, ph)
    for (var hi = 0; hi < hKeys.length; hi++) {
      var hk = hKeys[hi]
      if (SettingsModel.jsonEqual(ch[hk], ph[hk])) continue
      out.push({
        id: "hypr_global:" + hk, kind: "hyprGlobal", scope: "global", scopeBadge: "GLOBAL",
        sectionId: "global_display", sectionLabel: _sectionNames.global_display,
        key: hk, label: _keyLabels[hk] || hk,
        fromText: SettingsModel.formatVal(hk, ch[hk]), toText: SettingsModel.formatVal(hk, ph[hk])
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
          key: bp.k, label: bp.lbl,
          fromText: SettingsModel.formatVal(bp.k, cb[bp.k]),
          toText: SettingsModel.formatVal(bp.k, pb[bp.k])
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
    if (!SettingsModel.jsonEqual(_layoutWithoutClockFmt(cb.layout), _layoutWithoutClockFmt(pb.layout))) {
      out.push({
        id: "bar:layout", kind: "barLayout", scope: "global", scopeBadge: "GLOBAL",
        sectionId: "global_bar", sectionLabel: _sectionNames.global_bar,
        key: "layout", label: "Bar widgets & order", fromText: "Current layout", toText: "Updated layout"
      })
    }

    var themeItems = SettingsModel.buildPendingThemeItems(_modelCtx())
    for (var ti = 0; ti < themeItems.length; ti++) out.push(themeItems[ti])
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
    } else if (item.kind === "tabScope" || item.kind === "globalTabKey" || item.kind === "themeFont" || item.kind === "themeSetting") {
      var rev = SettingsModel.revertThemePendingItem(_modelCtx(), item)
      pendingScope = rev.pendingScope
      pendingGlobalOv = rev.pendingGlobalOv
      pendingThemeDelta = rev.pendingThemeDelta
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
    pendingScope = Util.cloneJson(committedScope || SettingsModel.defaultScope())
    pendingGlobalOv = Util.cloneJson(committedGlobalOv || SettingsModel.defaultGlobalOv())
    pendingThemeDelta = ({})
    applyError = ""
    applyStatus = ""
    _syncDraftFromPending()
    _rebuildPendingItems()
  }

  function _resolveThemeCli() {
    var candidates = [
      home + "/.local/bin/hyprvibe-theme",
      repoRoot ? (repoRoot + "/bin/hyprvibe-theme") : ""
    ]
    for (var i = 0; i < candidates.length; i++) {
      if (candidates[i] && SystemCore.pathExists(candidates[i])) return candidates[i]
    }
    return "hyprvibe-theme"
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
      committedScope = Util.cloneJson(snap.scope)
      committedGlobalOv = Util.cloneJson(snap.globalOv)
      committedThemeOv = Util.cloneJson(snap.themeOvByTheme)

      pendingTheme = currentTheme
      pendingGlobalShell = Util.cloneJson(globalShellOverrides)
      pendingHyprGlobal = Util.cloneJson(hyprGlobalState)
      pendingBarConfig = _structuralBar(committedBarConfig)
      pendingScope = Util.cloneJson(committedScope)
      pendingGlobalOv = Util.cloneJson(committedGlobalOv)
      pendingThemeDelta = ({})
    }
    _syncDraftFromPending()
    _rebuildPendingItems()
    if (snap && snap.globalShellChanged) SystemCore.syncIconTheme()
    if (snap && !snap.ranThemeSet && (snap.globalShellChanged || snap.hyprGlobalChanged)) {
      Style.scheduleAppearanceSync()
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
    var snapScope = Util.cloneJson(pendingScope || SettingsModel.defaultScope())
    var snapGlobalOv = Util.cloneJson(pendingGlobalOv || SettingsModel.defaultGlobalOv())

    var globalShellChanged = !SettingsModel.mapsEqual(snapGlobalShell, globalShellOverrides)
    var hyprGlobalChanged = !SettingsModel.jsonEqual(snapHyprGlobal, hyprGlobalState)
    var barChanged = !SettingsModel.jsonEqual(snapBar, committedBarConfig)
    var scopeChanged = !SettingsModel.mapsEqual(snapScope, committedScope)
    var anyGlobalTabChanged = false
    for (var gci = 0; gci < _tabKeys.length; gci++) {
      var gcTab = _tabKeys[gci]
      var gOld = (committedGlobalOv && committedGlobalOv[gcTab]) ? committedGlobalOv[gcTab] : {}
      var gNew = (snapScope[gcTab] === "global") ? (snapGlobalOv[gcTab] || {}) : {}
      if (!SettingsModel.mapsEqual(gOld, gNew)) anyGlobalTabChanged = true
      if (snapScope[gcTab] !== "global") snapGlobalOv[gcTab] = ({})
    }

    var ctx = _modelCtx()
    var nextByT = {}
    var touchedByT = {}
    for (var i = 0; i < themes.length; i++) {
      var tn = themes[i]
      nextByT[tn] = SettingsModel.computeNextThemeOverrideMap(ctx, tn, snapScope)
      touchedByT[tn] = !SettingsModel.mapsEqual(nextByT[tn], committedThemeOv[tn] || {})
    }
    var activeThemeTouched = !!touchedByT[snapTheme]
    var needThemeSet = themeChanged || activeThemeTouched || scopeChanged || anyGlobalTabChanged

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
      scope: snapScope,
      globalOv: snapGlobalOv,
      themeOvByTheme: nextByT,
      themeChanged: themeChanged,
      globalShellChanged: globalShellChanged,
      hyprGlobalChanged: hyprGlobalChanged,
      barChanged: barChanged,
      ranThemeSet: needThemeSet
    }

    SystemCore.ensureDir(hvConfigDir)
    SystemCore.ensureDir(themeOverridesDir)

    if (scopeChanged) {
      var scopeOk = SettingsModel.scopeIsAllPerTheme(snapScope)
        ? SystemCore.deleteFileIfExists(root.themeScopePath)
        : SystemCore.writeFileAtomic(root.themeScopePath, SettingsModel.renderScopeToml(snapScope))
      if (!scopeOk) {
        _finalizeApply(false, "Failed writing " + root.themeScopePath)
        return
      }
    }

    if (scopeChanged || anyGlobalTabChanged) {
      if (!SettingsModel.scopeIsAllPerTheme(snapScope)) SystemCore.ensureDir(root.globalOverridesDir)
      for (var gwi = 0; gwi < _tabKeys.length; gwi++) {
        var gwTab = _tabKeys[gwi]
        var gwPath = root.globalOverridesDir + "/" + gwTab + ".toml"
        var gwOk = (snapScope[gwTab] === "global")
          ? _writeOrRemoveToml(gwPath, snapGlobalOv[gwTab] || {})
          : SystemCore.deleteFileIfExists(gwPath)
        if (!gwOk) {
          _finalizeApply(false, "Failed writing " + gwPath)
          return
        }
      }
    }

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
      var nextCfg = Util.cloneJson(ShellConfig.shellConfig || ShellConfig.builtinShellConfig)
      if (!Util.isPlainObject(nextCfg)) nextCfg = { version: 1 }
      if (!Util.isPlainObject(nextCfg.bar)) nextCfg.bar = {}
      nextCfg.bar.position = snapBar.position
      nextCfg.bar.autohide = snapBar.autohide
      nextCfg.bar.centerAnchor = snapBar.centerAnchor
      nextCfg.bar.layout = Util.cloneJson(snapBar.layout)
      ShellConfig.persistShellConfig(nextCfg)
    }

    // Split unified per-theme override map into fonts.toml vs theme.toml strictly at persist time
    for (var ti = 0; ti < themes.length; ti++) {
      var t = themes[ti]
      if (!touchedByT[t]) continue
      var ovDir = themeOverridesDir + "/" + t
      SystemCore.ensureDir(ovDir)
      var split = SettingsModel.splitThemeMap(nextByT[t])
      if (!_writeOrRemoveToml(ovDir + "/fonts.toml", split.fonts)) {
        _finalizeApply(false, "Failed writing " + ovDir + "/fonts.toml")
        return
      }
      if (!_writeOrRemoveToml(ovDir + "/theme.toml", split.theme)) {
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
        if (snap.ranThemeSet) Style.cancelAppearanceSync()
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
      if (SettingsModel.jsonEqual(prevStructural, loadedStructural)) return
      root.committedBarConfig = loadedStructural
      if (!root._hasPendingBaseline || !root.hasPendingChanges || SettingsModel.jsonEqual(root.pendingBarConfig, prevStructural)) {
        var wasBarDirty = !SettingsModel.jsonEqual(root.draftBarConfig, root.pendingBarConfig)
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

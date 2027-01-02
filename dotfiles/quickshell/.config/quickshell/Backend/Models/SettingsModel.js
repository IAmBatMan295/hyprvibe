// Single-source declarative schema, metadata registries, bar-layout helpers,
// and 3-tier x 2-scope state-machine logic for SettingsService.
// Dual-compatible with QML (`import "../Models/SettingsModel.js" as SettingsModel`)
// and Node headless unit tests (`require("./SettingsModel.js")`).

var BUILT_IN_WIDGETS = [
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

// Canonical section registry driving sidebar nav, header title, and Pending labels.
var SECTIONS = [
  {
    id: "global_theme", group: "global", groupTitle: "GLOBAL",
    label: "Theme & Icons", fullTitle: "Theme & Icons", pendingLabel: "GLOBAL / Theme & Icons",
    icon: "\ue22b", scope: "global", tabKey: "", source: "Sections/GlobalThemeSection.qml"
  },
  {
    id: "global_display", group: "global", groupTitle: "GLOBAL",
    label: "Display & Geometry", fullTitle: "Display & Geometry", pendingLabel: "GLOBAL / Display & Geometry",
    icon: "\udb80\udf7d", scope: "global", tabKey: "", source: "Sections/GlobalDisplaySection.qml"
  },
  {
    id: "global_bar", group: "global", groupTitle: "GLOBAL",
    label: "Bar Layout", fullTitle: "Bar Layout", pendingLabel: "GLOBAL / Bar Layout",
    icon: "\udb81\uddae", scope: "global", tabKey: "", source: "Sections/GlobalBarSection.qml"
  },
  {
    id: "global_launcher", group: "global", groupTitle: "GLOBAL",
    label: "Launcher", fullTitle: "Launcher", pendingLabel: "GLOBAL / Launcher",
    icon: "\uf135", scope: "global", tabKey: "", source: "Sections/GlobalLauncherSection.qml"
  },
  {
    id: "global_screensaver", group: "global", groupTitle: "GLOBAL",
    label: "Screensaver", fullTitle: "Screensaver", pendingLabel: "GLOBAL / Screensaver",
    icon: "\udb80\udf79", scope: "global", tabKey: "", source: "Sections/DeclarativeSection.qml"
  },
  {
    id: "theme_fonts", group: "theme_scoped", groupTitle: "PER-THEME",
    label: "Fonts", fullTitle: "Fonts", pendingLabel: "PER-THEME / Fonts",
    icon: "\udb81\uded6", scope: "theme", tabKey: "fonts", source: "Sections/ThemeFontsSection.qml"
  },
  {
    id: "theme_surfaces", group: "theme_scoped", groupTitle: "PER-THEME",
    label: "Surfaces", fullTitle: "Surfaces & Transparency", pendingLabel: "PER-THEME / Surfaces & Transparency",
    icon: "\udb80\udf5c", scope: "theme", tabKey: "surfaces", source: "Sections/DeclarativeSection.qml"
  },
  {
    id: "theme_hyprland", group: "theme_scoped", groupTitle: "PER-THEME",
    label: "Hyprland & Effects", fullTitle: "Hyprland & Effects", pendingLabel: "PER-THEME / Hyprland & Effects",
    icon: "\uf359", scope: "theme", tabKey: "hyprland", source: "Sections/DeclarativeSection.qml"
  }
]

// Single declarative schema: key -> { section, store, type, label, unit? }.
// store: "global-shell" | "hypr-global" | "fonts.toml" | "theme.toml"
var SETTING_SCHEMA = {
  // Global / Theme & Icons
  "icons.base":                { section: "global_theme",       store: "global-shell", type: "string", label: "Icon pack" },
  "cursor.theme":              { section: "global_theme",       store: "global-shell", type: "string", label: "Cursor theme" },
  "cursor.size":               { section: "global_theme",       store: "global-shell", type: "int",    label: "Cursor size", unit: "px" },

  // Global / Display & Geometry
  "ui.scale":                  { section: "global_display",     store: "global-shell", type: "real",   label: "Quickshell UI scale" },
  "spacing.scale":             { section: "global_display",     store: "global-shell", type: "real",   label: "Shell spacing scale" },
  "panels.padding":            { section: "global_display",     store: "global-shell", type: "int",    label: "Inner padding" },
  "panels.max-height":         { section: "global_display",     store: "global-shell", type: "int",    label: "Max scroll viewport height" },
  "effects.animations":        { section: "global_display",     store: "global-shell", type: "bool",   label: "UI animations" },
  "monitor_scale":             { section: "global_display",     store: "hypr-global",  type: "real",   label: "Display scale" },
  "rounding":                  { section: "global_display",     store: "hypr-global",  type: "int",    label: "Window corner rounding" },
  "gaps_in":                   { section: "global_display",     store: "hypr-global",  type: "int",    label: "Inner gaps" },
  "gaps_out":                  { section: "global_display",     store: "hypr-global",  type: "int",    label: "Outer gaps" },
  "border_size":               { section: "global_display",     store: "hypr-global",  type: "int",    label: "Window border size" },
  "animations_enabled":        { section: "global_display",     store: "hypr-global",  type: "bool",   label: "Hyprland animations" },
  "vrr":                       { section: "global_display",     store: "hypr-global",  type: "choice", label: "Variable Refresh Rate" },
  "follow_mouse":              { section: "global_display",     store: "hypr-global",  type: "choice", label: "Mouse focus policy" },
  "natural_scroll":            { section: "global_display",     store: "hypr-global",  type: "bool",   label: "Touchpad natural scroll" },

  // Global / Bar Layout
  "bar.size-horizontal":       { section: "global_bar",         store: "global-shell", type: "int",    label: "Bar height" },
  "bar.size-vertical":         { section: "global_bar",         store: "global-shell", type: "int",    label: "Vertical bar width" },
  "bar.font-size":             { section: "global_bar",         store: "global-shell", type: "int",    label: "Bar text size" },
  "bar.icon-font":             { section: "global_bar",         store: "global-shell", type: "int",    label: "Bar icon size" },

  // Global / Launcher
  "launcher.anchor":           { section: "global_launcher",    store: "global-shell", type: "choice", label: "Default screen anchor" },
  "launcher.x-offset":         { section: "global_launcher",    store: "global-shell", type: "int",    label: "Horizontal offset (X)" },
  "launcher.y-offset":         { section: "global_launcher",    store: "global-shell", type: "int",    label: "Vertical offset (Y)" },
  "launcher.matching":         { section: "global_launcher",    store: "global-shell", type: "choice", label: "Matching mode" },
  "launcher.animation":        { section: "global_launcher",    store: "global-shell", type: "choice", label: "Open animation" },
  "launcher.font-size":        { section: "global_launcher",    store: "global-shell", type: "int",    label: "Launcher font size" },
  "launcher.border-width":     { section: "global_launcher",    store: "global-shell", type: "int",    label: "Card border width" },

  // Global / Screensaver
  "screensaver.speed-ms":      { section: "global_screensaver", store: "global-shell", type: "int",    label: "Snake step interval", unit: " ms" },
  "screensaver.max-length":    { section: "global_screensaver", store: "global-shell", type: "int",    label: "Max length before reset", unit: " seg" },
  "screensaver.dim-brightness":{ section: "global_screensaver", store: "global-shell", type: "int",    label: "Overlay brightness", unit: "%" },

  // Per-Theme / Fonts
  "roles.heading":             { section: "theme_fonts",        store: "fonts.toml",   type: "string", label: "Heading font" },
  "roles.body":                { section: "theme_fonts",        store: "fonts.toml",   type: "string", label: "Body font" },
  "roles.mono":                { section: "theme_fonts",        store: "fonts.toml",   type: "string", label: "Mono / Telemetry font" },
  "roles.clock":               { section: "theme_fonts",        store: "fonts.toml",   type: "string", label: "Clock font" },
  "apps.terminal":             { section: "theme_fonts",        store: "fonts.toml",   type: "string", label: "Terminal font (Foot)" },
  "apps.gtk":                  { section: "theme_fonts",        store: "fonts.toml",   type: "string", label: "GTK app font" },
  "sizes.heading":             { section: "theme_fonts",        store: "fonts.toml",   type: "int",    label: "Heading font size" },
  "sizes.body":                { section: "theme_fonts",        store: "fonts.toml",   type: "int",    label: "Body font size" },
  "sizes.mono":                { section: "theme_fonts",        store: "fonts.toml",   type: "int",    label: "Mono / Telemetry font size" },
  "sizes.clock":               { section: "theme_fonts",        store: "fonts.toml",   type: "int",    label: "Clock font size" },
  "sizes.terminal":            { section: "theme_fonts",        store: "fonts.toml",   type: "int",    label: "Terminal font size" },
  "sizes.gtk":                 { section: "theme_fonts",        store: "fonts.toml",   type: "int",    label: "GTK app font size" },
  "weights.heading":           { section: "theme_fonts",        store: "fonts.toml",   type: "string", label: "Heading font weight" },
  "weights.body":              { section: "theme_fonts",        store: "fonts.toml",   type: "string", label: "Body font weight" },
  "weights.mono":              { section: "theme_fonts",        store: "fonts.toml",   type: "string", label: "Mono / Telemetry font weight" },
  "weights.clock":             { section: "theme_fonts",        store: "fonts.toml",   type: "string", label: "Clock font weight" },
  "weights.terminal":          { section: "theme_fonts",        store: "fonts.toml",   type: "string", label: "Terminal font weight" },
  "weights.gtk":               { section: "theme_fonts",        store: "fonts.toml",   type: "string", label: "GTK app font weight" },

  // Per-Theme / Surfaces & Transparency
  "bar.transparent":           { section: "theme_surfaces",     store: "theme.toml",   type: "bool",   label: "Transparent bar surface" },
  "panels.background-alpha":   { section: "theme_surfaces",     store: "theme.toml",   type: "real",   label: "Background opacity" },
  "launcher.background-alpha": { section: "theme_surfaces",     store: "theme.toml",   type: "real",   label: "Launcher background opacity" },
  "polkit.background-alpha":   { section: "theme_surfaces",     store: "theme.toml",   type: "real",   label: "Polkit dialog opacity" },

  // Per-Theme / Hyprland & Effects
  "effects.enabled":           { section: "theme_hyprland",     store: "theme.toml",   type: "bool",   label: "Visual effects engine" },
  "effects.bar-glitch":        { section: "theme_hyprland",     store: "theme.toml",   type: "choice", label: "Bar glitch effect" },
  "hyprland.active_opacity":   { section: "theme_hyprland",     store: "theme.toml",   type: "real",   label: "Active window opacity" },
  "hyprland.inactive_opacity": { section: "theme_hyprland",     store: "theme.toml",   type: "real",   label: "Inactive window opacity" },
  "hyprland.blur_enabled":     { section: "theme_hyprland",     store: "theme.toml",   type: "bool",   label: "Compositor blur" },
  "hyprland.blur_size":        { section: "theme_hyprland",     store: "theme.toml",   type: "int",    label: "Blur radius" },
  "hyprland.blur_passes":      { section: "theme_hyprland",     store: "theme.toml",   type: "int",    label: "Blur passes" },
  "hyprland.shadow_enabled":   { section: "theme_hyprland",     store: "theme.toml",   type: "bool",   label: "Window shadows" }
}

// Legacy alias keys kept purely for formatting Pending labels on older overrides
var LEGACY_LABELS = {
  "hyprland.gaps_in": "Inner gaps",
  "hyprland.gaps_out": "Outer gaps",
  "hyprland.border_size": "Window border size"
}

// Declarative font role groups for ThemeFontsSection.qml
var FONT_ROLE_GROUPS = [
  {
    title: "THEME TYPOGRAPHY ROLES",
    roles: [
      {
        key: "roles.heading", sizeKey: "sizes.heading", weightKey: "weights.heading",
        label: "Heading font",
        hint: "Section titles, panel headers, Polkit & launcher header, lock date (fonts.toml [roles].heading)",
        sizeLabel: "Heading size",
        sizeHint: "Base heading pixel size; lockscreen date scales proportionally (default: 18 px)",
        defaultSize: 18, minSize: 10, maxSize: 32, suffix: " px"
      },
      {
        key: "roles.body", sizeKey: "sizes.body", weightKey: "weights.body",
        label: "Body font",
        hint: "UI labels, buttons, panels, notifications & lock inputs (fonts.toml [roles].body)",
        sizeLabel: "Body size",
        sizeHint: "Base body pixel size; captions/subtitles/lock status scale proportionally (default: 15 px)",
        defaultSize: 15, minSize: 10, maxSize: 24, suffix: " px"
      },
      {
        key: "roles.mono", sizeKey: "sizes.mono", weightKey: "weights.mono",
        label: "Mono / Telemetry font",
        hint: "CPU/RAM/workspaces, numeric readouts, diffs & action IDs (fonts.toml [roles].mono)",
        sizeLabel: "Mono / Telemetry size",
        sizeHint: "Telemetry & monospace widget pixel size (default: 15 px)",
        defaultSize: 15, minSize: 9, maxSize: 24, suffix: " px"
      }
    ]
  },
  {
    title: "CLOCK FONT",
    roles: [
      {
        key: "roles.clock", sizeKey: "sizes.clock", weightKey: "weights.clock",
        label: "Clock font",
        hint: "Status bar clock & lock screen clock (fonts.toml [roles].clock)",
        sizeLabel: "Clock size",
        sizeHint: "Bar clock pixel size; lockscreen clock scales proportionally (default: 16 px)",
        defaultSize: 16, minSize: 9, maxSize: 28, suffix: " px"
      }
    ]
  },
  {
    title: "APPLICATION FONTS",
    roles: [
      {
        key: "apps.terminal", sizeKey: "sizes.terminal", weightKey: "weights.terminal",
        label: "Terminal font (Foot)",
        hint: "Monospace font for Foot terminal sessions (fonts.toml [apps].terminal)",
        sizeLabel: "Terminal size",
        sizeHint: "Foot terminal point size (default: 13 pt)",
        defaultSize: 13, minSize: 8, maxSize: 24, suffix: " pt"
      },
      {
        key: "apps.gtk", sizeKey: "sizes.gtk", weightKey: "weights.gtk",
        label: "GTK app font",
        hint: "Interface font for GTK2/GTK3/GTK4 apps synced via GSettings (fonts.toml [apps].gtk)",
        sizeLabel: "GTK app size",
        sizeHint: "GTK2/GTK3/GTK4 & GSettings font point size (default: 12 pt)",
        defaultSize: 12, minSize: 8, maxSize: 20, suffix: " pt"
      }
    ]
  }
]

// Pure-declarative Settings sections rendered by DeclarativeSection.qml
var DECLARATIVE_SECTIONS = {
  global_screensaver: {
    description: "Global pixel-art OLED screensaver preferences (~/.config/hyprvibe/global-shell.toml). Interrupt only on keypress or mouse click.",
    groups: [
      {
        title: "SIMULATION & DISPLAY",
        items: [
          {
            kind: "slider", key: "screensaver.speed-ms", store: "global-shell", fallback: 40,
            hint: "Milliseconds per grid cell advance (lower is faster movement)",
            min: 20, max: 200, step: 5, integer: true, suffix: " ms"
          },
          {
            kind: "slider", key: "screensaver.max-length", store: "global-shell", fallback: 16,
            hint: "Segment count reached before snake respawns with a fresh theme accent color",
            min: 6, max: 40, step: 1, integer: true, suffix: " seg"
          },
          {
            kind: "slider", key: "screensaver.dim-brightness", store: "global-shell", fallback: 15,
            hint: "Backlight level applied while screensaver overlay is active (restored on close)",
            min: 5, max: 100, step: 5, integer: true, suffix: "%"
          }
        ]
      }
    ]
  },
  theme_surfaces: {
    description: "",
    groups: [
      {
        title: "BAR & OVERLAY SURFACES",
        items: [
          {
            kind: "toggle", key: "bar.transparent", store: "theme", fallback: false,
            hint: "Blend bar into wallpaper per theme instead of opaque surface fill"
          },
          {
            kind: "slider", key: "panels.background-alpha", store: "theme", fallback: 0.85,
            label: "Popup panels opacity",
            hint: "Translucent surface alpha behind Audio, Bluetooth, Network & Settings panels",
            min: 0.40, max: 1.0, step: 0.02, displayScale: 100, integer: true, suffix: "%"
          },
          {
            kind: "slider", key: "launcher.background-alpha", store: "theme", fallback: 0.85,
            hint: "Surface opacity for App Launcher, Clipboard, Theme & Helper menus",
            min: 0.40, max: 1.0, step: 0.02, displayScale: 100, integer: true, suffix: "%"
          },
          {
            kind: "slider", key: "polkit.background-alpha", store: "theme", fallback: 0.85,
            hint: "Surface opacity for the native privilege-elevation authentication dialog",
            min: 0.40, max: 1.0, step: 0.02, displayScale: 100, integer: true, suffix: "%"
          }
        ]
      }
    ]
  },
  theme_hyprland: {
    description: "",
    groups: [
      {
        title: "OPACITY, BLUR & SHADOWS",
        items: [
          {
            kind: "slider", key: "hyprland.active_opacity", store: "hypr-theme", field: "active_opacity",
            min: 0.60, max: 1.00, step: 0.02, displayScale: 100, integer: true, suffix: "%"
          },
          {
            kind: "slider", key: "hyprland.inactive_opacity", store: "hypr-theme", field: "inactive_opacity",
            min: 0.40, max: 1.00, step: 0.02, displayScale: 100, integer: true, suffix: "%"
          },
          {
            kind: "toggle", key: "hyprland.blur_enabled", store: "hypr-theme", field: "blur_enabled",
            hint: "Frosted blur behind translucent windows and Quickshell overlays"
          },
          {
            kind: "slider", key: "hyprland.blur_size", store: "hypr-theme", field: "blur_size",
            min: 1, max: 16, step: 1, integer: true, suffix: "px"
          },
          {
            kind: "slider", key: "hyprland.blur_passes", store: "hypr-theme", field: "blur_passes",
            min: 1, max: 5, step: 1, integer: true, suffix: ""
          },
          {
            kind: "toggle", key: "hyprland.shadow_enabled", store: "hypr-theme", field: "shadow_enabled"
          }
        ]
      },
      {
        title: "SPECIAL VISUAL EFFECTS",
        items: [
          {
            kind: "toggle", key: "effects.enabled", store: "theme", fallback: false,
            hint: "Master switch for glitch & CRT visual effects (OFF by default except iron-man)"
          },
          {
            kind: "choices", key: "effects.bar-glitch", store: "theme", fallback: "none",
            options: [
              { label: "Off", value: "none" },
              { label: "Spatial", value: "spatial" },
              { label: "Data", value: "data" },
              { label: "Combo", value: "combo" }
            ]
          }
        ]
      }
    ]
  }
}

// Derived compatibility maps generated directly from SECTIONS and SETTING_SCHEMA
var SECTION_BY_ID = {}
var SECTION_NAMES = {}
var TAB_KEYS = []
for (var _si = 0; _si < SECTIONS.length; _si++) {
  var _sec = SECTIONS[_si]
  SECTION_BY_ID[_sec.id] = _sec
  SECTION_NAMES[_sec.id] = _sec.pendingLabel
  if (_sec.tabKey) TAB_KEYS.push(_sec.tabKey)
}

var KEY_SECTIONS = {}
var KEY_LABELS = {}
var FONT_KEYS = []
for (var _sk in SETTING_SCHEMA) {
  var _entry = SETTING_SCHEMA[_sk]
  if (_entry.store !== "hypr-global") KEY_SECTIONS[_sk] = _entry.section
  KEY_LABELS[_sk] = _entry.label
  if (_entry.store === "fonts.toml") FONT_KEYS.push(_sk)
}
for (var _lk in LEGACY_LABELS) {
  if (!(_lk in KEY_LABELS)) KEY_LABELS[_lk] = LEGACY_LABELS[_lk]
}

function buildNavGroups() {
  var out = []
  var byGroup = {}
  for (var i = 0; i < SECTIONS.length; i++) {
    var s = SECTIONS[i]
    if (!byGroup[s.group]) {
      byGroup[s.group] = { id: s.group, title: s.groupTitle, items: [] }
      out.push(byGroup[s.group])
    }
    byGroup[s.group].items.push({
      id: s.id, label: s.label, icon: s.icon, fullTitle: s.fullTitle, source: s.source
    })
  }
  return out
}

function sectionMeta(secId) {
  return SECTION_BY_ID[normalizeSectionId(secId)] || SECTIONS[0]
}

function schemaEntry(key) {
  return SETTING_SCHEMA[String(key || "")] || null
}

function declarativeSection(secId) {
  return DECLARATIVE_SECTIONS[normalizeSectionId(secId)] || null
}

function cloneJson(v) {
  return JSON.parse(JSON.stringify(v === undefined ? null : v))
}

function jsonEqual(a, b) {
  return JSON.stringify(a === undefined ? null : a) === JSON.stringify(b === undefined ? null : b)
}

function scalarEqual(a, b) {
  var sa = String(a === undefined || a === null ? "" : a).trim()
  var sb = String(b === undefined || b === null ? "" : b).trim()
  if (sa === sb) return true
  var la = sa.toLowerCase()
  var lb = sb.toLowerCase()
  if (la === "true" || la === "false" || lb === "true" || lb === "false") {
    var ab = (la === "true" || la === "1") ? true : ((la === "false" || la === "0") ? false : null)
    var bb = (lb === "true" || lb === "1") ? true : ((lb === "false" || lb === "0") ? false : null)
    if (ab !== null && bb !== null) return ab === bb
  }
  var numRe = /^-?\d+(?:\.\d+)?$/
  if (numRe.test(sa) && numRe.test(sb)) return Math.abs(Number(sa) - Number(sb)) < 1e-6
  return false
}

function allKeys(m1, m2) {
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

function mapsEqual(m1, m2) {
  var keys = allKeys(m1, m2)
  for (var i = 0; i < keys.length; i++) {
    var k = keys[i]
    var in1 = m1 ? (k in m1) : false
    var in2 = m2 ? (k in m2) : false
    if (in1 !== in2) return false
    if (in1 && !scalarEqual(m1[k], m2[k])) return false
  }
  return true
}

function mergeMaps(a, b) {
  var out = {}
  var k
  if (a) { for (k in a) out[k] = a[k] }
  if (b) { for (k in b) out[k] = b[k] }
  return out
}

function splitThemeMap(map) {
  var fonts = {}
  var theme = {}
  var src = map || {}
  for (var k in src) {
    if (isFontKey(k)) fonts[k] = src[k]
    else theme[k] = src[k]
  }
  return { fonts: fonts, theme: theme }
}

function isFontKey(k) {
  var entry = SETTING_SCHEMA[k]
  if (entry) return entry.store === "fonts.toml"
  return k.indexOf("roles.") === 0 || k.indexOf("apps.") === 0 || k.indexOf("sizes.") === 0 || k.indexOf("weights.") === 0
}

function tabKeyForSection(secId) {
  return sectionMeta(secId).tabKey || ""
}

function sectionForTabKey(tabKey) {
  for (var i = 0; i < SECTIONS.length; i++) {
    if (SECTIONS[i].tabKey && SECTIONS[i].tabKey === tabKey) return SECTIONS[i].id
  }
  return ""
}

function defaultScope() {
  var out = {}
  for (var i = 0; i < TAB_KEYS.length; i++) out[TAB_KEYS[i]] = "per-theme"
  return out
}

function defaultGlobalOv() {
  var out = {}
  for (var i = 0; i < TAB_KEYS.length; i++) out[TAB_KEYS[i]] = {}
  return out
}

function normalizeSectionId(secId) {
  var s = String(secId || "").trim().toLowerCase()
  switch (s) {
    case "theme": case "global": case "global_theme": return "global_theme"
    case "display": case "input": case "behavior": case "hypr_behavior": case "global_display": return "global_display"
    case "bar": case "qs_bar": case "global_bar": return "global_bar"
    case "launcher": case "qs_launcher": case "global_launcher": return "global_launcher"
    case "screensaver": case "global_screensaver": return "global_screensaver"
    case "fonts": case "general": case "qs_general": case "theme_fonts": return "theme_fonts"
    case "surfaces": case "panels": case "qs_panels": case "theme_surfaces": return "theme_surfaces"
    case "hyprland": case "appearance": case "effects": case "hypr_appearance": case "theme_hyprland": return "theme_hyprland"
    default: return "global_theme"
  }
}

function sectionScope(secId) {
  return sectionMeta(secId).scope
}

function shellKeySection(fullKey) {
  var entry = SETTING_SCHEMA[String(fullKey || "")]
  return (entry && entry.store !== "hypr-global") ? entry.section : "theme_surfaces"
}

function sectionKeys(secId) {
  var out = []
  var target = normalizeSectionId(secId)
  for (var k in KEY_SECTIONS) {
    if (KEY_SECTIONS[k] === target) out.push(k)
  }
  return out
}

function widgetLabel(widgetId) {
  var id = String(widgetId || "")
  for (var i = 0; i < BUILT_IN_WIDGETS.length; i++) {
    if (BUILT_IN_WIDGETS[i].id === id) return BUILT_IN_WIDGETS[i].label
  }
  return id.indexOf("hyprvibe.") === 0 ? id.substr(9) : id
}

// --- Bar layout helpers (moved from C++ ConfigCodec/SystemCore) ---
function _entryIdOf(entry) {
  if (typeof entry === "string") return entry
  if (entry && typeof entry === "object" && entry.id !== undefined) return String(entry.id)
  return ""
}

function layoutHasWidget(layout, region, widgetId) {
  var list = (layout && Array.isArray(layout[region])) ? layout[region] : []
  for (var i = 0; i < list.length; i++) {
    if (_entryIdOf(list[i]) === widgetId) return true
  }
  return false
}

function toggleBarWidget(layout, region, widgetId, enabled) {
  var next = cloneJson(layout || {})
  var list = Array.isArray(next[region]) ? next[region].slice() : []
  var existsAt = -1
  for (var i = 0; i < list.length; i++) {
    if (_entryIdOf(list[i]) === widgetId) { existsAt = i; break }
  }
  if (enabled && existsAt < 0) list.push({ id: widgetId })
  else if (!enabled && existsAt >= 0) list.splice(existsAt, 1)
  next[region] = list
  return next
}

function moveBarWidget(layout, region, fromIndex, toIndex) {
  var next = cloneJson(layout || {})
  var list = Array.isArray(next[region]) ? next[region].slice() : []
  if (fromIndex >= 0 && fromIndex < list.length && toIndex >= 0 && toIndex < list.length && fromIndex !== toIndex) {
    var moved = list.splice(fromIndex, 1)[0]
    list.splice(toIndex, 0, moved)
    next[region] = list
  }
  return next
}

function formatVal(key, val) {
  if (key === "hypr_global:monitor_scale" || key === "monitor_scale") {
    var n = Number(val)
    return (isFinite(n) && n > 0) ? (n.toFixed(2) + "x") : "Auto (Hardware default)"
  }
  if (val === null) return "Theme default"
  if (val === undefined || String(val).trim() === "") return "Default"
  var entry = SETTING_SCHEMA[key]
  if (entry && entry.unit) return String(val) + entry.unit
  if (typeof val === "boolean") return val ? "On" : "Off"
  var s = String(val).trim().toLowerCase()
  if (s === "true") return "On"
  if (s === "false") return "Off"
  return String(val)
}

function renderScopeToml(scopeMap) {
  var s = scopeMap || {}
  var out = "[scope]\n"
  for (var i = 0; i < TAB_KEYS.length; i++) {
    var tab = TAB_KEYS[i]
    out += tab + " = \"" + (s[tab] === "global" ? "global" : "per-theme") + "\"\n"
  }
  return out
}

function scopeIsAllPerTheme(scopeMap) {
  var s = scopeMap || {}
  for (var i = 0; i < TAB_KEYS.length; i++) {
    if (s[TAB_KEYS[i]] === "global") return false
  }
  return true
}

function buildBuiltinThemeDefaults(canonMap, hyprThemeMap) {
  var c = canonMap || {}
  var ht = hyprThemeMap || {}
  function toBool(v, fb) {
    if (v === undefined || v === null || String(v).trim() === "") return fb
    var low = String(v).trim().toLowerCase()
    return low === "true" || low === "1" || low === "yes"
  }
  function toNum(v, fb) {
    var n = Number(v)
    return isFinite(n) ? n : fb
  }
  return {
    "bar.transparent": toBool(c["surfaces.bar-transparent"], false),
    "panels.background-alpha": toNum(c["surfaces.panels-alpha"], 0.85),
    "launcher.background-alpha": toNum(c["surfaces.launcher-alpha"], 0.85),
    "polkit.background-alpha": toNum(c["surfaces.polkit-alpha"], 0.85),
    "effects.enabled": toBool(c["effects.enabled"], false),
    "effects.bar-glitch": String(c["effects.bar-glitch"] || "none"),
    "hyprland.active_opacity": toNum(ht.active_opacity, 1.0),
    "hyprland.inactive_opacity": toNum(ht.inactive_opacity, 0.85),
    "hyprland.blur_enabled": toBool(ht.blur_enabled, true),
    "hyprland.blur_size": toNum(ht.blur_size, 6),
    "hyprland.blur_passes": toNum(ht.blur_passes, 2),
    "hyprland.shadow_enabled": toBool(ht.shadow_enabled, true)
  }
}

function builtinDefaultForKey(ctx, key) {
  if (isFontKey(key)) {
    var sizes = ctx.builtinFontSizeDefaults || {}
    if (key in sizes) return sizes[key]
    if (key.indexOf("weights.") === 0) return ""
    return ctx.defaultFontFamily || "JetBrainsMono Nerd Font"
  }
  var defs = ctx.builtinThemeSettingsDefaults || {}
  if (key in defs) return defs[key]
  return undefined
}

function baseValueForTheme(ctx, themeName, key) {
  var base = (ctx.committedThemeBases && ctx.committedThemeBases[themeName]) || {}
  if (isFontKey(key)) {
    var v = base[key]
    if (v !== undefined && v !== null && String(v).trim() !== "") return String(v).trim()
    var sizes = ctx.builtinFontSizeDefaults || {}
    if (key in sizes) return sizes[key]
    if (key.indexOf("weights.") === 0) return ""
    return ctx.defaultFontFamily || "JetBrainsMono Nerd Font"
  }
  if (key in base && base[key] !== undefined && base[key] !== null) return base[key]
  var defs = ctx.builtinThemeSettingsDefaults || {}
  if (key in defs) return defs[key]
  return undefined
}

function baseFontForTheme(ctx, themeName, key) { return baseValueForTheme(ctx, themeName, key) }
function baseSettingForTheme(ctx, themeName, key) { return baseValueForTheme(ctx, themeName, key) }

function _isLegacyCtx(ctx) {
  return !!(ctx && ("committedThemeFontsOv" in ctx || "pendingThemeFontsDelta" in ctx || "draftThemeFonts" in ctx))
}

function _unifiedFor(ctx, themeName, which) {
  if (_isLegacyCtx(ctx)) {
    var fMap = (which === "committed" ? ctx.committedThemeFontsOv : ctx.pendingThemeFontsDelta) || {}
    var oMap = (which === "committed" ? ctx.committedThemeOv : ctx.pendingThemeOvDelta) || {}
    return mergeMaps(fMap[themeName], oMap[themeName])
  }
  var src = (which === "committed" ? ctx.committedThemeOv : ctx.pendingThemeDelta) || {}
  return src[themeName] || {}
}

function _draftMap(ctx) {
  if (_isLegacyCtx(ctx)) return mergeMaps(ctx.draftThemeFonts, ctx.draftThemeSettings)
  return ctx.draftThemeOv || {}
}

function _isBlank(v) {
  return v === undefined || v === null || String(v).trim() === ""
}

function _valsEqual(a, b) {
  var aBlank = _isBlank(a)
  var bBlank = _isBlank(b)
  if (aBlank && bBlank) return true
  if (aBlank !== bBlank) return false
  return scalarEqual(a, b)
}

function effectivePendingVal(ctx, themeName, domainOrKey, maybeKey) {
  var key = (maybeKey !== undefined) ? maybeKey : domainOrKey
  var tDelta = _unifiedFor(ctx, themeName, "pending")
  var cOv = _unifiedFor(ctx, themeName, "committed")
  if (key in tDelta) {
    return tDelta[key] === null ? baseValueForTheme(ctx, themeName, key) : tDelta[key]
  }
  if (key in cOv) return cOv[key]
  return baseValueForTheme(ctx, themeName, key)
}

function effectiveGlobalVal(ctx, tabKey, key) {
  var gMap = (ctx.pendingGlobalOv && ctx.pendingGlobalOv[tabKey]) ? ctx.pendingGlobalOv[tabKey] : {}
  if (key in gMap && !_isBlank(gMap[key])) return gMap[key]
  return builtinDefaultForKey(ctx, key)
}

function effectiveCommittedVal(ctx, themeName, tabKey, key) {
  if (ctx.committedScope && ctx.committedScope[tabKey] === "global") {
    var cg = (ctx.committedGlobalOv && ctx.committedGlobalOv[tabKey]) ? ctx.committedGlobalOv[tabKey] : {}
    if (key in cg && !_isBlank(cg[key])) return cg[key]
    return builtinDefaultForKey(ctx, key)
  }
  var cOv = _unifiedFor(ctx, themeName, "committed")
  if (key in cOv) return cOv[key]
  return baseValueForTheme(ctx, themeName, key)
}

function isThemeSectionDirty(ctx, secId) {
  var tab = tabKeyForSection(secId)
  if (!tab) return false
  var pMode = (ctx.pendingScope && ctx.pendingScope[tab]) ? ctx.pendingScope[tab] : "per-theme"
  var dMode = (ctx.draftScope && ctx.draftScope[tab]) ? ctx.draftScope[tab] : "per-theme"
  if (dMode !== pMode) return true

  var t = ctx.effectiveTargetTheme
  var draft = _draftMap(ctx)
  var keys = sectionKeys(secId)
  for (var ki = 0; ki < keys.length; ki++) {
    var k = keys[ki]
    var pVal = (pMode === "global") ? effectiveGlobalVal(ctx, tab, k) : effectivePendingVal(ctx, t, k)
    if (!_valsEqual(draft[k], pVal)) return true
  }
  return false
}

function _buildUnifiedDeltaMap(ctx) {
  var themes = ctx.themes || []
  var out = {}
  for (var i = 0; i < themes.length; i++) {
    var tn = themes[i]
    out[tn] = cloneJson(_unifiedFor(ctx, tn, "pending"))
  }
  var extra = ctx.pendingThemeDelta || {}
  for (var k in extra) {
    if (!(k in out)) out[k] = cloneJson(extra[k])
  }
  return out
}

function _packThemeResult(ctx, nextScope, nextGlobalAll, nextDelta) {
  if (!_isLegacyCtx(ctx)) {
    return { pendingScope: nextScope, pendingGlobalOv: nextGlobalAll, pendingThemeDelta: nextDelta }
  }
  var nextPF = {}
  var nextPO = {}
  for (var tn in nextDelta) {
    var sp = splitThemeMap(nextDelta[tn])
    nextPF[tn] = sp.fonts
    nextPO[tn] = sp.theme
  }
  return {
    pendingScope: nextScope,
    pendingGlobalOv: nextGlobalAll,
    pendingThemeFontsDelta: nextPF,
    pendingThemeOvDelta: nextPO
  }
}

function stageThemeSectionDraft(ctx, secId) {
  var tab = tabKeyForSection(secId)
  var pMode = (ctx.pendingScope && ctx.pendingScope[tab]) ? ctx.pendingScope[tab] : "per-theme"
  var dMode = (ctx.draftScope && ctx.draftScope[tab]) ? ctx.draftScope[tab] : "per-theme"
  var sKeys = sectionKeys(secId)
  var themes = ctx.themes || []
  var nextScope = cloneJson(ctx.pendingScope || defaultScope())
  var nextGlobalAll = cloneJson(ctx.pendingGlobalOv || defaultGlobalOv())
  var nextDelta = _buildUnifiedDeltaMap(ctx)
  var draft = _draftMap(ctx)

  if (dMode === "global") {
    nextScope[tab] = "global"
    var nextGlobalMap = {}
    for (var gi = 0; gi < sKeys.length; gi++) {
      var gk = sKeys[gi]
      var dValG = draft[gk]
      var bValG = builtinDefaultForKey(ctx, gk)
      if (!_isBlank(dValG) && (_isBlank(bValG) || !scalarEqual(dValG, bValG))) {
        nextGlobalMap[gk] = dValG
      }
      for (var tiG = 0; tiG < themes.length; tiG++) {
        var tnG = themes[tiG]
        if (nextDelta[tnG]) delete nextDelta[tnG][gk]
      }
    }
    nextGlobalAll[tab] = nextGlobalMap
  } else if (pMode === "global") {
    nextScope[tab] = "per-theme"
    var snap = (ctx.draftDemotedGlobalSnapshot && ctx.draftDemotedGlobalSnapshot[tab]) ? ctx.draftDemotedGlobalSnapshot[tab] : null
    var curT = ctx.effectiveTargetTheme
    for (var tiD = 0; tiD < themes.length; tiD++) {
      var tnD = themes[tiD]
      if (!nextDelta[tnD]) nextDelta[tnD] = {}
      for (var siD = 0; siD < sKeys.length; siD++) {
        var skD = sKeys[siD]
        var valD = (tnD === curT)
          ? draft[skD]
          : ((snap && (skD in snap)) ? snap[skD] : effectiveGlobalVal(ctx, tab, skD))
        var baseD = baseValueForTheme(ctx, tnD, skD)
        nextDelta[tnD][skD] = _valsEqual(valD, baseD) ? null : valD
      }
    }
    nextGlobalAll[tab] = {}
  } else {
    var t = ctx.effectiveTargetTheme
    if (!nextDelta[t]) nextDelta[t] = {}
    for (var si = 0; si < sKeys.length; si++) {
      var sk = sKeys[si]
      var baseVal = baseValueForTheme(ctx, t, sk)
      var dVal = draft[sk]
      nextDelta[t][sk] = _valsEqual(dVal, baseVal) ? null : dVal
    }
  }

  return _packThemeResult(ctx, nextScope, nextGlobalAll, nextDelta)
}

function buildPendingThemeItems(ctx) {
  var out = []
  var themes = ctx.themes || []

  for (var sbi = 0; sbi < TAB_KEYS.length; sbi++) {
    var tab = TAB_KEYS[sbi]
    var secId = sectionForTabKey(tab)
    var cMode = (ctx.committedScope && ctx.committedScope[tab]) ? ctx.committedScope[tab] : "per-theme"
    var pMode = (ctx.pendingScope && ctx.pendingScope[tab]) ? ctx.pendingScope[tab] : "per-theme"
    if (cMode !== pMode) {
      out.push({
        id: "scope:" + tab, kind: "tabScope", scope: "global", scopeBadge: "SCOPE",
        tab: tab, sectionId: secId, sectionLabel: SECTION_NAMES[secId] || secId,
        key: tab, label: "Mode",
        fromText: cMode === "global" ? "Global (all themes)" : "Per-theme",
        toText: pMode === "global" ? "Global (all themes)" : "Per-theme"
      })
    }

    if (pMode === "global") {
      var cgMap = (ctx.committedGlobalOv && ctx.committedGlobalOv[tab]) ? ctx.committedGlobalOv[tab] : {}
      var pgMap = (ctx.pendingGlobalOv && ctx.pendingGlobalOv[tab]) ? ctx.pendingGlobalOv[tab] : {}
      var gTabKeys = allKeys(cgMap, pgMap)
      for (var gti = 0; gti < gTabKeys.length; gti++) {
        var gtk = gTabKeys[gti]
        var inCG = (cMode === "global") && (gtk in cgMap)
        var inPG = gtk in pgMap
        if (cMode === "global" && inCG === inPG && (!inCG || scalarEqual(cgMap[gtk], pgMap[gtk]))) continue
        if (cMode !== "global" && !inPG) continue
        var bDefG = builtinDefaultForKey(ctx, gtk)
        out.push({
          id: "globalTab:" + tab + ":" + gtk, kind: "globalTabKey", scope: "global", scopeBadge: "GLOBAL",
          tab: tab, sectionId: secId, sectionLabel: SECTION_NAMES[secId] || secId,
          key: gtk, label: KEY_LABELS[gtk] || gtk,
          fromText: inCG ? formatVal(gtk, cgMap[gtk]) : (cMode === "global" ? formatVal(gtk, bDefG) : "Per-theme"),
          toText: inPG ? formatVal(gtk, pgMap[gtk]) : (formatVal(gtk, bDefG) + " (Default)")
        })
      }
    }
  }

  for (var ti = 0; ti < themes.length; ti++) {
    var tn = themes[ti]
    var tMap = _unifiedFor(ctx, tn, "pending")
    var tKeys = Object.keys(tMap).sort()
    for (var tki = 0; tki < tKeys.length; tki++) {
      var tk = tKeys[tki]
      var tSec = shellKeySection(tk)
      var tTab = tabKeyForSection(tSec)
      var tPMode = (tTab && ctx.pendingScope && ctx.pendingScope[tTab]) ? ctx.pendingScope[tTab] : "per-theme"
      if (tPMode === "global") continue
      var tCMode = (tTab && ctx.committedScope && ctx.committedScope[tTab]) ? ctx.committedScope[tTab] : "per-theme"
      var fromVal = effectiveCommittedVal(ctx, tn, tTab, tk)
      var baseVal = baseValueForTheme(ctx, tn, tk)
      var toVal = (tMap[tk] === null) ? baseVal : tMap[tk]
      var same = (fromVal === undefined && toVal === undefined)
        || (fromVal !== undefined && toVal !== undefined && scalarEqual(fromVal, toVal))
      if (same) continue
      var itemKind = isFontKey(tk) ? "themeFont" : "themeSetting"
      out.push({
        id: itemKind + ":" + tn + ":" + tk, kind: itemKind,
        scope: tn, scopeBadge: tn.toUpperCase(), themeName: tn,
        sectionId: tSec, sectionLabel: SECTION_NAMES[tSec] || tSec,
        key: tk, label: KEY_LABELS[tk] || tk,
        fromText: formatVal(tk, fromVal),
        toText: tMap[tk] === null ? (formatVal(tk, baseVal) + (tCMode === "global" ? " (Theme default)" : " (Default)")) : formatVal(tk, toVal)
      })
    }
  }

  return out
}

function revertThemePendingItem(ctx, item) {
  var nextScope = cloneJson(ctx.pendingScope || defaultScope())
  var nextGlobalOv = cloneJson(ctx.pendingGlobalOv || defaultGlobalOv())
  var nextDelta = _buildUnifiedDeltaMap(ctx)
  var themes = ctx.themes || []

  if (item.kind === "tabScope") {
    var tabR = item.tab
    nextScope[tabR] = (ctx.committedScope && ctx.committedScope[tabR]) ? ctx.committedScope[tabR] : "per-theme"
    nextGlobalOv[tabR] = cloneJson((ctx.committedGlobalOv && ctx.committedGlobalOv[tabR]) ? ctx.committedGlobalOv[tabR] : {})
    var keysR = sectionKeys(sectionForTabKey(tabR))
    for (var tiR = 0; tiR < themes.length; tiR++) {
      var tnR = themes[tiR]
      if (!nextDelta[tnR]) continue
      for (var kiR = 0; kiR < keysR.length; kiR++) delete nextDelta[tnR][keysR[kiR]]
    }
  } else if (item.kind === "globalTabKey") {
    var tabG = item.tab
    if (!nextGlobalOv[tabG]) nextGlobalOv[tabG] = {}
    var cgMap2 = (ctx.committedGlobalOv && ctx.committedGlobalOv[tabG]) ? ctx.committedGlobalOv[tabG] : {}
    if (item.key in cgMap2) nextGlobalOv[tabG][item.key] = cgMap2[item.key]
    else delete nextGlobalOv[tabG][item.key]
  } else if (item.kind === "themeFont" || item.kind === "themeSetting") {
    var rTab = tabKeyForSection(item.sectionId || shellKeySection(item.key))
    var demotingFromGlobal = !!(rTab && ctx.committedScope && ctx.committedScope[rTab] === "global"
      && (!ctx.pendingScope || ctx.pendingScope[rTab] !== "global"))
    if (demotingFromGlobal) {
      var committedEff = effectiveCommittedVal(ctx, item.themeName, rTab, item.key)
      var baseVal = baseValueForTheme(ctx, item.themeName, item.key)
      if (!nextDelta[item.themeName]) nextDelta[item.themeName] = {}
      nextDelta[item.themeName][item.key] = _valsEqual(committedEff, baseVal) ? null : committedEff
    } else if (nextDelta[item.themeName]) {
      delete nextDelta[item.themeName][item.key]
    }
  }

  return _packThemeResult(ctx, nextScope, nextGlobalOv, nextDelta)
}

function computeNextThemeOverrideMap(ctx, themeName, domainOrNextScope, maybeNextScope) {
  var isLegacyCall = (maybeNextScope !== undefined)
  var domain = isLegacyCall ? domainOrNextScope : "all"
  var nextScope = isLegacyCall ? maybeNextScope : (domainOrNextScope || {})

  var cOv = cloneJson(_unifiedFor(ctx, themeName, "committed"))
  var tDelta = _unifiedFor(ctx, themeName, "pending")
  for (var k in tDelta) {
    if (_isBlank(tDelta[k])) delete cOv[k]
    else cOv[k] = tDelta[k]
  }

  for (var i = 0; i < TAB_KEYS.length; i++) {
    var tab = TAB_KEYS[i]
    if (nextScope[tab] === "global") {
      var sKeys = sectionKeys(sectionForTabKey(tab))
      for (var si = 0; si < sKeys.length; si++) delete cOv[sKeys[si]]
    }
  }

  for (var ck in cOv) {
    var bVal = baseValueForTheme(ctx, themeName, ck)
    if (bVal !== undefined && scalarEqual(cOv[ck], bVal)) delete cOv[ck]
  }

  if (domain === "fonts") return splitThemeMap(cOv).fonts
  if (domain === "theme") return splitThemeMap(cOv).theme
  return cOv
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    BUILT_IN_WIDGETS: BUILT_IN_WIDGETS,
    SECTIONS: SECTIONS,
    SETTING_SCHEMA: SETTING_SCHEMA,
    FONT_ROLE_GROUPS: FONT_ROLE_GROUPS,
    DECLARATIVE_SECTIONS: DECLARATIVE_SECTIONS,
    SECTION_NAMES: SECTION_NAMES,
    KEY_SECTIONS: KEY_SECTIONS,
    FONT_KEYS: FONT_KEYS,
    KEY_LABELS: KEY_LABELS,
    TAB_KEYS: TAB_KEYS,
    buildNavGroups: buildNavGroups,
    sectionMeta: sectionMeta,
    schemaEntry: schemaEntry,
    declarativeSection: declarativeSection,
    cloneJson: cloneJson,
    jsonEqual: jsonEqual,
    scalarEqual: scalarEqual,
    allKeys: allKeys,
    mapsEqual: mapsEqual,
    mergeMaps: mergeMaps,
    splitThemeMap: splitThemeMap,
    isFontKey: isFontKey,
    tabKeyForSection: tabKeyForSection,
    sectionForTabKey: sectionForTabKey,
    defaultScope: defaultScope,
    defaultGlobalOv: defaultGlobalOv,
    normalizeSectionId: normalizeSectionId,
    sectionScope: sectionScope,
    shellKeySection: shellKeySection,
    sectionKeys: sectionKeys,
    widgetLabel: widgetLabel,
    layoutHasWidget: layoutHasWidget,
    toggleBarWidget: toggleBarWidget,
    moveBarWidget: moveBarWidget,
    formatVal: formatVal,
    renderScopeToml: renderScopeToml,
    scopeIsAllPerTheme: scopeIsAllPerTheme,
    buildBuiltinThemeDefaults: buildBuiltinThemeDefaults,
    builtinDefaultForKey: builtinDefaultForKey,
    baseValueForTheme: baseValueForTheme,
    baseFontForTheme: baseFontForTheme,
    baseSettingForTheme: baseSettingForTheme,
    effectivePendingVal: effectivePendingVal,
    effectiveGlobalVal: effectiveGlobalVal,
    effectiveCommittedVal: effectiveCommittedVal,
    isThemeSectionDirty: isThemeSectionDirty,
    stageThemeSectionDraft: stageThemeSectionDraft,
    buildPendingThemeItems: buildPendingThemeItems,
    revertThemePendingItem: revertThemePendingItem,
    computeNextThemeOverrideMap: computeNextThemeOverrideMap
  }
}

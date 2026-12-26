pragma Singleton
import QtQuick
import qs.Backend.Config

// Dedicated stylesheet + preset resolver for the Launcher overlay.
// Resolves [launcher.<preset>.*] -> [launcher.*] -> [popups]/[menu]/[font]/[effects]/Style.
QtObject {
  id: root

  readonly property bool _explicitLauncherAlpha: ThemeStore.shellValues["launcher.background-alpha"] !== undefined
  readonly property int iconThemeGeneration: ThemeStore.iconThemeGeneration
  readonly property color _rawBg: ThemeStore.composedFrom(
    ["launcher.background", "popups.background"],
    ["launcher.background-alpha", "popups.background-alpha"],
    ThemeStore.background, 0.85
  )
  readonly property color _effBg: (_explicitLauncherAlpha || _rawBg.a < 0.999) ? _rawBg : Util.alpha(_rawBg, 0.85)
  readonly property color _darkBase: Qt.darker(ThemeStore.background, 1.35)

  readonly property var palette: ({
    background: _effBg,
    dark_background: Qt.rgba(_darkBase.r, _darkBase.g, _darkBase.b, Math.min(0.92, Math.max(0.75, _effBg.a))),
    lighter_background: ThemeStore.menu.selectedBackground,
    accent: ThemeStore.composedFrom(
      ["launcher.border", "popups.border"],
      ["launcher.border-alpha", "popups.border-alpha"],
      ThemeStore.accent, 1.0
    ),
    selection: ThemeStore.menu.selectedBackground.a > 0.01
      ? Qt.rgba(ThemeStore.accent.r, ThemeStore.accent.g, ThemeStore.accent.b, 0.28)
      : Style.selectionFill,
    muted: ThemeStore.muted,
    foreground: ThemeStore.colorFrom(["launcher.text", "popups.text"], ThemeStore.foreground),
    light_foreground: ThemeStore.brightForeground,
    red: ThemeStore.urgent,
    yellow: ThemeStore.accent
  })

  readonly property var anchorAliases: ({
    center: "center", north: "top", top: "top", south: "bottom", bottom: "bottom",
    west: "left", left: "left", east: "right", right: "right",
    northwest: "top-left", "top-left": "top-left",
    northeast: "top-right", "top-right": "top-right",
    southwest: "bottom-left", "bottom-left": "bottom-left",
    southeast: "bottom-right", "bottom-right": "bottom-right"
  })

  readonly property var presets: ({
    drun: {
      prompt: " ", placeholder: "Search applications...",
      width: 520, lines: 7, rowHeight: 48,
      showSearch: true, showNumbers: true, showIcons: true, showSubtext: false,
      showPrompt: true, centerText: false, allowCustom: false, sort: true
    },
    clipboard: {
      prompt: " ", placeholder: "Filter clipboard history...",
      emptyIcon: "󱘛", emptyTitle: "Clipboard is empty",
      width: 560, lines: 7, rowHeight: 48,
      showSearch: true, showNumbers: true, showIcons: false, showSubtext: false,
      showPrompt: true, centerText: false, allowCustom: false, sort: false
    },
    helpers: {
      prompt: " ", placeholder: "Select helper utility...",
      headerIcon: "",
      width: 480, lines: 5, rowHeight: 48,
      showSearch: true, showNumbers: true, showIcons: false, showSubtext: true,
      showPrompt: true, centerText: false, allowCustom: false, sort: true
    },
    power: {
      prompt: "System", placeholder: "",
      headerIcon: "",
      width: 300, lines: 4, rowHeight: 48,
      showSearch: false, showNumbers: false, showIcons: false, showSubtext: false,
      showPrompt: true, showFooter: false, centerText: true, allowCustom: false, sort: false
    },
    profiles: {
      prompt: "Power Profile", placeholder: "",
      headerIcon: "",
      width: 300, lines: 3, rowHeight: 48,
      showSearch: false, showNumbers: false, showIcons: false, showSubtext: false,
      showPrompt: true, showFooter: false, centerText: true, allowCustom: false, sort: false
    },
    record: {
      prompt: "Recording Profiles", placeholder: "",
      headerIcon: "",
      width: 300, lines: 2, rowHeight: 48,
      showSearch: false, showNumbers: false, showIcons: false, showSubtext: false,
      showPrompt: true, showFooter: false, centerText: true, allowCustom: false, sort: false
    },
    theme: {
      prompt: " ", placeholder: "Search themes...",
      width: 480, lines: 5, rowHeight: 48,
      showSearch: true, showNumbers: true, showIcons: false, showSubtext: false,
      showPrompt: true, centerText: false, allowCustom: false, sort: true
    },
    fonts: {
      prompt: "󰛖 ", placeholder: "Filter installed fonts...",
      headerIcon: "󰛖",
      width: 780, lines: 6, rowHeight: 48,
      showSearch: true, showNumbers: true, showIcons: false, showSubtext: true,
      showPrompt: true, showFooter: true, centerText: false, allowCustom: false, dynamicHeight: false, sort: false
    },
    icons: {
      prompt: "󰀻 ", placeholder: "Filter installed icon packs...",
      headerIcon: "󰀻",
      width: 780, lines: 6, rowHeight: 48,
      showSearch: true, showNumbers: true, showIcons: true, showSubtext: true,
      showPrompt: true, showFooter: true, centerText: false, allowCustom: false, dynamicHeight: false, sort: false
    },
    cursors: {
      prompt: " ", placeholder: "Filter installed cursor themes...",
      headerIcon: "",
      width: 780, lines: 6, rowHeight: 48,
      showSearch: true, showNumbers: true, showIcons: true, showSubtext: true,
      showPrompt: true, showFooter: true, centerText: false, allowCustom: false, dynamicHeight: false, sort: false
    },
    compact: {
      prompt: "❯", placeholder: "Type to filter...",
      width: 520, lines: 7, rowHeight: 48,
      showSearch: true, showNumbers: true, showIcons: false, showSubtext: false,
      showPrompt: true, centerText: false, allowCustom: true, sort: true
    }
  })

  function normalizeAnchor(a) {
    var key = String(a || "center").toLowerCase().trim()
    return root.anchorAliases[key] || "center"
  }

  function resolve(name, overrides) {
    var cfg = root.presets[name] || root.presets.compact
    var ov = overrides || {}
    var sec = "launcher." + name

    var animStyle = Style.effects.animations
      ? ThemeStore.valStr([sec + ".animation", "launcher.animation", "effects.launcher-animation"], "none").toLowerCase()
      : "none"

    var defaultAnchor = ThemeStore.valStr([sec + ".anchor", "launcher.anchor"], "center")
    var defaultFooter = (cfg.showFooter !== undefined) ? cfg.showFooter : ThemeStore.valBool(["launcher.show-footer"], false)
    var reqMode = ov.mode !== undefined ? String(ov.mode) : ""
    var effShowSearch = ov.showSearch !== undefined
      ? !!ov.showSearch
      : (reqMode === "list" ? false : (reqMode === "search" || reqMode === "prompt" ? true : ThemeStore.valBool([sec + ".show-search"], cfg.showSearch)))
    var effSort = ov.sort !== undefined
      ? !!ov.sort
      : (reqMode === "list" ? false : ThemeStore.valBool([sec + ".sort", "launcher.sort"], cfg.sort))
    var effAllowCustom = ov.allowCustom !== undefined
      ? !!ov.allowCustom
      : (reqMode === "prompt" ? true : (reqMode === "list" ? false : !!cfg.allowCustom))
    var effOnlyMatch = !!ov.onlyMatch || (reqMode === "list" && !effAllowCustom)

    return {
      presetName: name,
      printOnly: !!ov.printOnly,
      uiScale: Style.uiScale,
      fontFamily: Style.font.bodyFamily,
      headingFontFamily: Style.font.headingFamily,
      monoFontFamily: Style.font.monoFamily,
      iconFontFamily: Style.font.iconFamily,
      fontSize: Style.resolveUiScaledInt(ThemeStore.firstSetValue([sec + ".font-size", "launcher.font-size"]), Style.font.subtitle, 8),
      borderWidth: Math.max(1, ThemeStore.valInt([sec + ".border-width", "launcher.border-width"], 1)),
      borderRadius: Math.max(0, ThemeStore.valInt([sec + ".border-radius", "launcher.border-radius"], Style.cornerRadius)),
      animStyle: animStyle,
      animMs: Math.max(0, ThemeStore.valInt(["effects.launcher-animation-ms", "launcher.animation-ms"], 110)),
      prompt: ov.prompt !== undefined ? ov.prompt : ThemeStore.valStr([sec + ".prompt"], cfg.prompt),
      placeholder: ov.placeholder !== undefined ? ov.placeholder : ThemeStore.valStr([sec + ".placeholder"], cfg.placeholder),
      emptyIcon: cfg.emptyIcon || "󰍉",
      emptyTitle: cfg.emptyTitle || "No items",
      emptySubtitle: cfg.emptySubtitle || "",
      width: ov.width > 0 ? Math.max(180, Math.round(ov.width)) : Style.resolveUiScaledInt(ThemeStore.firstSetValue([sec + ".width", "launcher.width"]), Style.uiPx(cfg.width), 180),
      lines: ov.lines > 0 ? ov.lines : Math.max(1, ThemeStore.valInt([sec + ".lines", "launcher.lines"], cfg.lines)),
      rowHeight: Style.resolveUiScaledInt(ThemeStore.firstSetValue([sec + ".row-height", "launcher.row-height"]), Style.uiPx(cfg.rowHeight), 24),
      showSearch: effShowSearch,
      showNumbers: ov.showNumbers !== undefined ? !!ov.showNumbers : ThemeStore.valBool([sec + ".show-numbers"], cfg.showNumbers),
      showIcons: ov.showIcons !== undefined ? !!ov.showIcons : ThemeStore.valBool([sec + ".show-icons"], cfg.showIcons),
      showSubtext: ThemeStore.valBool([sec + ".show-subtext"], cfg.showSubtext),
      showPrompt: ThemeStore.valBool([sec + ".show-prompt"], cfg.showPrompt),
      showFooter: ov.showFooter !== undefined ? !!ov.showFooter : ThemeStore.valBool([sec + ".show-footer"], defaultFooter),
      dynamicHeight: (cfg.dynamicHeight !== undefined) ? cfg.dynamicHeight : ThemeStore.valBool([sec + ".dynamic-height", "launcher.dynamic-height"], false),
      centerText: ov.align === "center" ? true : (ov.align === "left" ? false : ThemeStore.valBool([sec + ".center-text"], cfg.centerText)),
      allowCustomInput: effAllowCustom,
      onlyMatch: effOnlyMatch,
      keyBinds: ov.binds !== undefined ? String(ov.binds) : "",
      resultFormat: ov.format !== undefined ? String(ov.format) : "s",
      benchAutoAck: !!ov.benchAutoAck,
      anchor: ov.anchor !== undefined ? root.normalizeAnchor(String(ov.anchor)) : root.normalizeAnchor(defaultAnchor),
      xOffset: ov.xOffset !== undefined ? Number(ov.xOffset) : ThemeStore.valInt([sec + ".x-offset", "launcher.x-offset"], 0),
      yOffset: ov.yOffset !== undefined ? Number(ov.yOffset) : ThemeStore.valInt([sec + ".y-offset", "launcher.y-offset"], 0),
      margin: (ov.margin !== undefined && Number(ov.margin) >= 0) ? Number(ov.margin) : Style.resolveUiScaledInt(ThemeStore.firstSetValue([sec + ".margin", "launcher.margin"]), Style.uiPx(16), 0),
      matchingMode: ov.matching !== undefined ? String(ov.matching) : ThemeStore.valStr([sec + ".matching", "launcher.matching"], "fuzzy"),
      caseSensitive: ov.caseSensitive !== undefined ? !!ov.caseSensitive : ThemeStore.valBool([sec + ".case-sensitive", "launcher.case-sensitive"], false),
      sortEnabled: effSort
    }
  }
}

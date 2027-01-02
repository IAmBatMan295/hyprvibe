pragma Singleton
import QtQuick
import qs.Backend.Config

// Dedicated stylesheet + preset resolver for the Launcher overlay.
// Resolves [launcher.<preset>.*] -> [launcher.*] -> [popups]/[menu]/[font]/[effects]/Style.
QtObject {
  id: root

  readonly property int iconThemeGeneration: ThemeStore.iconThemeGeneration
  readonly property color _effBg: ThemeStore.surfaceBackground(
    ["launcher.background", "popups.background"],
    ["launcher.background-alpha", "popups.background-alpha"],
    0.85
  )
  readonly property color _darkBase: ThemeStore.surfaceSunken

  readonly property var palette: ({
    background: _effBg,
    dark_background: Qt.rgba(_darkBase.r, _darkBase.g, _darkBase.b, Math.min(0.92, Math.max(0.75, _effBg.a))),
    lighter_background: ThemeStore.surfaceRaised,
    accent: ThemeStore.composedFrom(
      ["launcher.border", "popups.border"],
      ["launcher.border-alpha", "popups.border-alpha"],
      ThemeStore.borderFocused, 1.0
    ),
    accent_alt: ThemeStore.accentAlt,
    on_accent: ThemeStore.accentText,
    on_selection: ThemeStore.selectionText,
    selection: ThemeStore.menu.selectedBackground.a > 0.01
      ? Qt.rgba(ThemeStore.accent.r, ThemeStore.accent.g, ThemeStore.accent.b, 0.28)
      : Style.selectionFill,
    muted: ThemeStore.textSubtle,
    disabled: ThemeStore.textDisabled,
    divider: ThemeStore.divider,
    foreground: ThemeStore.colorFrom(["launcher.text", "popups.text"], ThemeStore.foreground),
    light_foreground: ThemeStore.title,
    red: ThemeStore.error,
    yellow: ThemeStore.warning,
    green: ThemeStore.success,
    info: ThemeStore.info
  })

  readonly property var anchorAliases: ({
    center: "center", north: "top", top: "top", south: "bottom", bottom: "bottom",
    west: "left", left: "left", east: "right", right: "right",
    northwest: "top-left", "top-left": "top-left",
    northeast: "top-right", "top-right": "top-right",
    southwest: "bottom-left", "bottom-left": "bottom-left",
    southeast: "bottom-right", "bottom-right": "bottom-right"
  })

  // Content-archetype sizing derived from resolvedFontSize (em) so width & row height
  // scale together with font size and ui.scale. Preview pickers keep fixed 780x48 defaults.
  readonly property var sizeTiers: ({
    menu:      { widthEm: 21, rowEm: 3.0 }, // short centered actions (power, profiles, record)
    search:    { widthEm: 32, rowEm: 3.1 }, // search lists (drun, helpers, theme, compact)
    clipboard: { widthEm: 44, rowEm: 3.4 }  // long text/snippet history
  })

  readonly property var presets: ({
    drun: {
      tier: "search",
      prompt: " ", placeholder: "Search applications...",
      lines: 10,
      showSearch: true, showNumbers: true, showIcons: true, showSubtext: false,
      showPrompt: true, centerText: false, allowCustom: false, sort: true
    },
    clipboard: {
      tier: "clipboard",
      prompt: " ", placeholder: "Filter clipboard history...",
      emptyIcon: "󱘛", emptyTitle: "Clipboard is empty",
      lines: 10,
      showSearch: true, showNumbers: true, showIcons: false, showSubtext: false,
      showPrompt: true, centerText: false, allowCustom: false, sort: false
    },
    helpers: {
      tier: "search",
      prompt: " ", placeholder: "Select helper utility...",
      lines: 5,
      showSearch: true, showNumbers: true, showIcons: false, showSubtext: true,
      showPrompt: true, centerText: false, allowCustom: false, sort: true
    },
    power: {
      tier: "menu",
      prompt: "System", placeholder: "",
      lines: 4,
      showSearch: false, showNumbers: false, showIcons: false, showSubtext: false,
      showPrompt: true, showFooter: false, centerText: true, allowCustom: false, sort: false
    },
    profiles: {
      tier: "menu",
      prompt: "Power Profile", placeholder: "",
      lines: 3,
      showSearch: false, showNumbers: false, showIcons: false, showSubtext: false,
      showPrompt: true, showFooter: false, centerText: true, allowCustom: false, sort: false
    },
    record: {
      tier: "menu",
      prompt: "Recording Profiles", placeholder: "",
      lines: 2,
      showSearch: false, showNumbers: false, showIcons: false, showSubtext: false,
      showPrompt: true, showFooter: false, centerText: true, allowCustom: false, sort: false
    },
    theme: {
      tier: "search",
      prompt: " ", placeholder: "Search themes...",
      lines: 6,
      showSearch: true, showNumbers: true, showIcons: false, showSubtext: false,
      showPrompt: true, centerText: false, allowCustom: false, sort: true
    },
    fonts: {
      prompt: "󰛖 ", placeholder: "Filter installed fonts...",
      width: 780, lines: 6, rowHeight: 48,
      showSearch: true, showNumbers: true, showIcons: false, showSubtext: true,
      showPrompt: true, showFooter: true, tabBarPosition: "footer",
      centerText: false, allowCustom: false, dynamicHeight: false, sort: false
    },
    icons: {
      prompt: "󰀻 ", placeholder: "Filter installed icon packs...",
      width: 780, lines: 6, rowHeight: 48,
      showSearch: true, showNumbers: true, showIcons: true, showSubtext: true,
      showPrompt: true, showFooter: true, centerText: false, allowCustom: false, dynamicHeight: false, sort: false
    },
    cursors: {
      prompt: " ", placeholder: "Filter installed cursor themes...",
      width: 780, lines: 6, rowHeight: 48,
      showSearch: true, showNumbers: true, showIcons: true, showSubtext: true,
      showPrompt: true, showFooter: true, centerText: false, allowCustom: false, dynamicHeight: false, sort: false
    },
    compact: {
      tier: "search",
      prompt: "❯", placeholder: "Type to filter...",
      lines: 7,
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
      ? ThemeStore.valStr([sec + ".animation", "launcher.animation", "effects.launcher-animation"], "pop").toLowerCase()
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

    var explicitFontSize = ThemeStore.firstSetValue([sec + ".font-size", "launcher.font-size"])
    var hasExplicitFontSize = explicitFontSize !== undefined && explicitFontSize !== null && String(explicitFontSize).trim() !== ""
    var resolvedFontSize = Style.resolveUiScaledInt(explicitFontSize, Style.font.subtitle, 8)
    var fontRatio = Style.font.subtitle > 0 ? (resolvedFontSize / Style.font.subtitle) : 1.0
    var resolvedHeadingSize = hasExplicitFontSize
      ? Math.max(10, Math.round(Style.font.heading * fontRatio))
      : Math.max(10, Style.font.heading)
    var resolvedMonoSize = hasExplicitFontSize
      ? Math.max(8, Math.round(Style.font.mono * fontRatio))
      : Math.max(8, Style.font.mono)

    var tier = cfg.tier ? root.sizeTiers[cfg.tier] : null
    var defaultWidth = cfg.width > 0 ? Style.uiPx(cfg.width) : Math.round(resolvedFontSize * (tier ? tier.widthEm : 32))
    var defaultRowHeight = cfg.rowHeight > 0 ? Style.uiPx(cfg.rowHeight) : Math.round(resolvedFontSize * (tier ? tier.rowEm : 3.1))

    return {
      presetName: name,
      printOnly: !!ov.printOnly,
      uiScale: Style.uiScale,
      fontFamily: Style.font.bodyFamily,
      headingFontFamily: Style.font.headingFamily,
      monoFontFamily: Style.font.monoFamily,
      iconFontFamily: Style.font.iconFamily,
      fontSize: resolvedFontSize,
      headingFontSize: resolvedHeadingSize,
      monoFontSize: resolvedMonoSize,
      borderWidth: Math.max(0, ThemeStore.valInt([sec + ".border-width", "launcher.border-width"], 1)),
      borderRadius: Math.max(0, ThemeStore.valInt([sec + ".border-radius", "launcher.border-radius"], Style.cornerRadius)),
      animStyle: animStyle,
      animMs: Math.max(0, ThemeStore.valInt(["effects.launcher-animation-ms", "launcher.animation-ms"], 110)),
      prompt: ov.prompt !== undefined ? ov.prompt : ThemeStore.valStr([sec + ".prompt"], cfg.prompt),
      placeholder: ov.placeholder !== undefined ? ov.placeholder : ThemeStore.valStr([sec + ".placeholder"], cfg.placeholder),
      emptyIcon: cfg.emptyIcon || "󰍉",
      emptyTitle: cfg.emptyTitle || "No items",
      width: ov.width > 0 ? Math.max(180, Math.round(ov.width)) : Style.resolveUiScaledInt(ThemeStore.firstSetValue([sec + ".width", "launcher.width"]), defaultWidth, 180),
      lines: ov.lines > 0 ? ov.lines : Math.max(1, ThemeStore.valInt([sec + ".lines", "launcher.lines"], cfg.lines)),
      rowHeight: Style.resolveUiScaledInt(ThemeStore.firstSetValue([sec + ".row-height", "launcher.row-height"]), defaultRowHeight, 24),
      showSearch: effShowSearch,
      showNumbers: ov.showNumbers !== undefined ? !!ov.showNumbers : ThemeStore.valBool([sec + ".show-numbers"], cfg.showNumbers),
      showIcons: ov.showIcons !== undefined ? !!ov.showIcons : ThemeStore.valBool([sec + ".show-icons"], cfg.showIcons),
      showSubtext: ThemeStore.valBool([sec + ".show-subtext"], cfg.showSubtext),
      showPrompt: ThemeStore.valBool([sec + ".show-prompt"], cfg.showPrompt),
      showFooter: ov.showFooter !== undefined ? !!ov.showFooter : ThemeStore.valBool([sec + ".show-footer"], defaultFooter),
      tabBarPosition: ov.tabBarPosition !== undefined ? String(ov.tabBarPosition) : (cfg.tabBarPosition || "none"),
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

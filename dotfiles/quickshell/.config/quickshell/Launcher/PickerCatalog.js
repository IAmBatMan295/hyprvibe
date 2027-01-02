// Pure item/tab builders for LauncherHost pickers and desktop entries.
// Dual-compatible with QML (`import "PickerCatalog.js" as PickerCatalog`)
// and Node headless unit tests (`require("./PickerCatalog.js")`).

function findActiveRow(items) {
  if (!items || !items.length) return 0
  for (var i = 0; i < items.length; ++i) {
    if (items[i] && items[i].isActive) return i
  }
  return 0
}

function buildFontPicker(roleKeyOrFamilies, currentFamily, discovered) {
  var cur = String(currentFamily || "").trim()
  var roleKey = (typeof roleKeyOrFamilies === "string") ? roleKeyOrFamilies.trim() : ""
  var isTerminal = (roleKey === "apps.terminal")

  var tabs = isTerminal
    ? [
        { id: "all", label: "All Mono" },
        { id: "plain", label: "Standard" },
        { id: "nerd", label: "Nerd" }
      ]
    : [
        { id: "all", label: "All" },
        { id: "mono", label: "Mono" },
        { id: "sans", label: "Sans" },
        { id: "serif", label: "Serif" },
        { id: "display", label: "Display" }
      ]
  var defaultTab = (!isTerminal && roleKey === "roles.mono") ? "mono" : "all"

  var items = []
  if (discovered && discovered.length > 0) {
    for (var i = 0; i < discovered.length; ++i) {
      var entry = discovered[i]
      var fam = String((entry && entry.family) || "").trim()
      if (!fam) continue
      var cat = String(entry.category || "sans")
      var catLbl = String(entry.categoryLabel || "Sans")
      var isNerd = !!entry.isNerd
      var isMono = !!entry.isMono
      var active = cur !== "" && fam === cur
      var tags = isTerminal
        ? ("mono," + (isNerd ? "nerd" : "plain"))
        : (cat + (isMono && cat !== "mono" ? ",mono" : "") + (isNerd ? ",nerd" : ",plain"))
      items.push({
        label: fam,
        subtext: (active ? "Active · " : "") + catLbl + " · AaBb 0123",
        icon: "",
        actionValue: fam,
        isActive: active,
        tags: tags,
        keywords: fam + " " + catLbl + (isNerd ? " nerd" : "")
      })
    }
  } else {
    var fallbackList = (Array.isArray(roleKeyOrFamilies) && roleKeyOrFamilies.length > 0)
      ? roleKeyOrFamilies
      : ["JetBrainsMono Nerd Font"]
    for (var fi = 0; fi < fallbackList.length; ++fi) {
      var ffam = String(fallbackList[fi] || "").trim()
      if (!ffam) continue
      var fact = cur !== "" && ffam === cur
      items.push({
        label: ffam,
        subtext: fact ? "Active · AaBb 0123" : "AaBb 0123 Telemetry",
        icon: "",
        actionValue: ffam,
        isActive: fact,
        tags: isTerminal ? "mono,plain" : "mono,sans,serif,display",
        keywords: ffam
      })
    }
  }

  var hasActive = false
  for (var ai = 0; ai < items.length; ++ai) {
    if (items[ai].isActive) { hasActive = true; break }
  }
  if (cur !== "" && !hasActive) {
    items.unshift({
      label: cur,
      subtext: "Active · AaBb 0123",
      icon: "",
      actionValue: cur,
      isActive: true,
      tags: isTerminal ? "mono,plain,nerd" : "mono,sans,serif,display",
      keywords: cur
    })
  }

  return {
    tabs: tabs,
    defaultTab: defaultTab,
    categoryFilter: (defaultTab === "all") ? "" : defaultTab,
    items: items,
    current: cur
  }
}

function buildIconPicker(packs, currentPack, defaultPack, discovered) {
  var defPack = String(defaultPack || "").trim()
  var cur = String(currentPack || defPack).trim() || defPack
  var items = (discovered && discovered.length > 0) ? discovered : []
  if (items.length === 0 && packs && packs.length > 0) {
    items = []
    for (var i = 0; i < packs.length; ++i) {
      var pk = String(packs[i] || "").trim()
      if (!pk) continue
      items.push({
        label: pk,
        subtext: pk === cur ? "Active · Stock icon theme" : "Stock icon theme",
        icon: "",
        actionValue: pk,
        isActive: pk === cur,
        keywords: pk
      })
    }
  }
  return {
    items: items,
    initialRow: findActiveRow(items)
  }
}

function buildCursorPicker(cursorThemes, currentCursor, discovered) {
  var cur = String(currentCursor || "Simp1e").trim() || "Simp1e"
  var items = (discovered && discovered.length > 0) ? discovered : []
  if (items.length === 0 && cursorThemes && cursorThemes.length > 0) {
    items = []
    for (var i = 0; i < cursorThemes.length; ++i) {
      var ct = String(cursorThemes[i] || "").trim()
      if (!ct) continue
      items.push({
        label: ct,
        subtext: ct === cur ? "Active · XCursor theme" : "XCursor theme",
        icon: "",
        actionValue: ct,
        isActive: ct === cur,
        keywords: ct
      })
    }
  }
  return {
    items: items,
    initialRow: findActiveRow(items)
  }
}

function buildDesktopEntries(entries) {
  var apps = []
  var list = entries || []
  for (var i = 0; i < list.length; ++i) {
    var d = list[i]
    if (!d || d.noDisplay) continue
    var idStem = String(d.id || "").replace(/\.desktop$/i, "")
    var kw = d.keywords && typeof d.keywords.join === "function" ? d.keywords.join(" ") : ""
    var cats = d.categories && typeof d.categories.join === "function" ? d.categories.join(" ") : ""
    apps.push({
      label: d.name || d.id,
      subtext: d.genericName || d.comment || "",
      icon: d.icon || "",
      actionValue: d.id,
      keywords: (kw + " " + cats + " " + idStem).trim()
    })
  }
  return apps
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    findActiveRow: findActiveRow,
    buildFontPicker: buildFontPicker,
    buildIconPicker: buildIconPicker,
    buildCursorPicker: buildCursorPicker,
    buildDesktopEntries: buildDesktopEntries
  }
}

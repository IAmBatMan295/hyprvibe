// Pure-JS 2D keyboard cursor model shared by Network, Bluetooth, and Audio panels.
// No Qt dependencies so Node tests can require() this directly.
//
// Section descriptor:
//   {
//     id: string,
//     count: number,        // item count in this section (0..count-1)
//     floor: number,        // -1 when section has a slider / auto-toggle row above items, else 0
//     horizontal: "none" | "action" | "index"
//   }
//
// Cursor state:
//   {
//     section: string,      // "header" or section.id
//     index: number,        // row index (or -1 for slider / auto-toggle row)
//     headerIndex: number,  // active action inside "header"
//     actionFocused: bool,  // right-edge inline action focused (Forget / Unpair)
//     active: bool          // whether keyboard/hover cursor highlight is shown
//   }

function _clone(state) {
  return {
    section: state && state.section !== undefined ? state.section : "header",
    index: state && typeof state.index === "number" ? state.index : 0,
    headerIndex: state && typeof state.headerIndex === "number" ? state.headerIndex : 0,
    actionFocused: !!(state && state.actionFocused),
    active: !!(state && state.active)
  }
}

function findSectionIndex(sections, id) {
  if (!sections) return -1
  for (var i = 0; i < sections.length; i++) {
    if (sections[i] && sections[i].id === id) return i
  }
  return -1
}

function findSection(sections, id) {
  var idx = findSectionIndex(sections, id)
  return idx >= 0 ? sections[idx] : null
}

function clampHeaderIndex(headerIndex, headerCount) {
  var max = Math.max(0, (Number(headerCount) || 0) - 1)
  var idx = Number(headerIndex) || 0
  if (idx < 0) return 0
  if (idx > max) return max
  return idx
}

function _sectionFloor(sec) {
  return sec && typeof sec.floor === "number" ? sec.floor : 0
}

function _sectionCount(sec) {
  return sec && sec.count > 0 ? sec.count : 0
}

function initialState(sections, headerCount, opts) {
  var o = opts || {}
  var list = sections || []
  var preferEmptyToHeader = o.emptyToHeader !== false
  if (list.length === 0) {
    return {
      section: preferEmptyToHeader ? "header" : "",
      index: -1,
      headerIndex: 0,
      actionFocused: false,
      active: false
    }
  }
  var first = list[0]
  var count = _sectionCount(first)
  var floor = _sectionFloor(first)
  var idx = floor < 0 ? floor : (count > 0 ? 0 : -1)
  return {
    section: first.id,
    index: idx,
    headerIndex: clampHeaderIndex(0, headerCount),
    actionFocused: false,
    active: false
  }
}

function clampState(state, sections, headerCount, opts) {
  var o = opts || {}
  var next = _clone(state)
  var list = sections || []
  next.headerIndex = clampHeaderIndex(next.headerIndex, headerCount)

  if (next.section === "header") {
    next.actionFocused = false
    return next
  }
  if (list.length === 0) {
    if (o.emptyToHeader) next.section = "header"
    next.index = o.emptyIndex !== undefined ? o.emptyIndex : 0
    next.actionFocused = false
    return next
  }

  var sIdx = findSectionIndex(list, next.section)
  if (sIdx < 0) {
    var fallback = list[0]
    next.section = fallback.id
    var fbCount = _sectionCount(fallback)
    var fbFloor = _sectionFloor(fallback)
    next.index = fbFloor < 0 ? fbFloor : (fbCount > 0 ? 0 : -1)
    next.actionFocused = false
    return next
  }

  var sec = list[sIdx]
  var count = _sectionCount(sec)
  var floor = _sectionFloor(sec)
  if (count === 0 && floor >= 0) {
    var prevIdx = sIdx > 0 ? sIdx - 1 : 0
    var target = list[prevIdx]
    next.section = target.id
    var tCount = _sectionCount(target)
    var tFloor = _sectionFloor(target)
    next.index = tCount > 0 ? tCount - 1 : (tFloor < 0 ? tFloor : 0)
    next.actionFocused = false
    return next
  }

  var max = count - 1
  if (next.index > max) next.index = Math.max(floor, max)
  if (next.index < floor) next.index = floor
  if (sec.horizontal !== "action" || next.index < 0 || next.index >= count) {
    next.actionFocused = false
  }
  return next
}

function moveVertical(state, delta, sections, headerCount, opts) {
  var o = opts || {}
  var next = _clone(state)
  var list = sections || []
  var d = Number(delta) || 0
  if (d === 0) return next

  if (next.section === "header") {
    if (d > 0 && list.length > 0) {
      var first = list[0]
      next.section = first.id
      var fFloor = _sectionFloor(first)
      var fCount = _sectionCount(first)
      next.index = fFloor < 0 ? fFloor : (fCount > 0 ? 0 : -1)
      next.actionFocused = false
    }
    return next
  }

  if (list.length === 0) {
    if (o.emptyToHeader) {
      next.section = "header"
      if (o.resetHeaderOnEnter) next.headerIndex = 0
    }
    next.actionFocused = false
    return next
  }

  var sIdx = findSectionIndex(list, next.section)
  if (sIdx < 0) {
    var head = list[0]
    next.section = head.id
    next.index = _sectionFloor(head) < 0 ? _sectionFloor(head) : (_sectionCount(head) > 0 ? 0 : -1)
    next.actionFocused = false
    return next
  }

  var sec = list[sIdx]
  var count = _sectionCount(sec)
  var floor = _sectionFloor(sec)
  var max = count - 1

  if (d > 0) {
    if (next.index < max) {
      next.index = next.index < floor ? floor : next.index + 1
      next.actionFocused = false
      return next
    }
    if (sIdx < list.length - 1) {
      var downSec = list[sIdx + 1]
      var dFloor = _sectionFloor(downSec)
      var dCount = _sectionCount(downSec)
      next.section = downSec.id
      next.index = dFloor < 0 ? dFloor : (dCount > 0 ? 0 : -1)
      next.actionFocused = false
    }
    return next
  }

  // d < 0
  if (next.index > floor) {
    next.index = next.index - 1
    next.actionFocused = false
    return next
  }
  if (sIdx > 0) {
    var upSec = list[sIdx - 1]
    var uCount = _sectionCount(upSec)
    var uFloor = _sectionFloor(upSec)
    next.section = upSec.id
    if (o.enterUpIndex !== undefined && typeof o.enterUpIndex === "function") {
      next.index = o.enterUpIndex(upSec)
    } else {
      next.index = uCount > 0 ? uCount - 1 : uFloor
    }
    next.actionFocused = false
    return next
  }

  if (!o.requireHeaderCount || (Number(headerCount) || 0) > 0) {
    next.section = "header"
    if (o.resetHeaderOnEnter) next.headerIndex = 0
    next.headerIndex = clampHeaderIndex(next.headerIndex, headerCount)
    next.actionFocused = false
  }
  return next
}

function moveHorizontal(state, delta, sections, headerCount, canActionFn) {
  var next = _clone(state)
  var d = Number(delta) || 0
  if (d === 0) return next

  if (next.section === "header") {
    next.headerIndex = clampHeaderIndex(next.headerIndex + d, headerCount)
    next.actionFocused = false
    return next
  }

  var sec = findSection(sections, next.section)
  if (!sec) return next

  if (sec.horizontal === "index") {
    if (next.index < 0 || sec.count <= 0) return next
    var ni = next.index + d
    if (ni < 0) ni = 0
    if (ni > sec.count - 1) ni = sec.count - 1
    next.index = ni
    next.actionFocused = false
    return next
  }

  if (sec.horizontal === "action") {
    if (next.index < 0 || next.index >= sec.count) {
      next.actionFocused = false
      return next
    }
    if (typeof canActionFn === "function" && !canActionFn(sec.id, next.index)) {
      next.actionFocused = false
      return next
    }
    if (d > 0) next.actionFocused = true
    else if (d < 0) next.actionFocused = false
  }

  return next
}

function reselectByKey(state, sections, headerCount, key, findInSectionFn, opts) {
  if (!key) return clampState(state, sections, headerCount, opts)
  var list = sections || []
  for (var s = 0; s < list.length; s++) {
    var sec = list[s]
    var hit = findInSectionFn(sec.id, key)
    if (hit >= 0) {
      var next = _clone(state)
      next.section = sec.id
      next.index = hit
      return clampState(next, list, headerCount, opts)
    }
  }
  return clampState(state, list, headerCount, opts)
}

function scrollRowIndex(section, selectedIndex, rows) {
  if (!rows || !rows.length || selectedIndex < 0) return -1
  var pos = 0
  for (var i = 0; i < rows.length; i++) {
    if (rows[i] && rows[i].section === section) {
      if (pos === selectedIndex) return i
      pos++
    }
  }
  return -1
}

if (typeof module !== "undefined") {
  module.exports = {
    findSectionIndex: findSectionIndex,
    findSection: findSection,
    clampHeaderIndex: clampHeaderIndex,
    initialState: initialState,
    clampState: clampState,
    moveVertical: moveVertical,
    moveHorizontal: moveHorizontal,
    reselectByKey: reselectByKey,
    scrollRowIndex: scrollRowIndex
  }
}

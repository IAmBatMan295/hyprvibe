.pragma library

var DX = [1, 0, -1, 0]
var DY = [0, 1, 0, -1]
var SNAKE_MAX = 8192

var DEFAULT_PALETTE = [
  "#cc241d", "#98971a", "#d79921", "#458588", "#b16286", "#689d6a",
  "#fb4934", "#b8bb26", "#fabd2f", "#83a598", "#d3869b", "#8ec07c"
]

function snapPx(val, px) {
  return Math.round(val / px) * px
}

function snapDevicePx(val, dpr) {
  var scale = (dpr && dpr > 0) ? dpr : 1.0
  return Math.round(val * scale) / scale
}

function _parseIntBounded(val, fallback, lo, hi) {
  var m = String(val === undefined || val === null ? "" : val).match(/-?\d+/)
  if (!m) return fallback
  var n = parseInt(m[0], 10)
  if (!isFinite(n)) return fallback
  return Math.max(lo, Math.min(hi, n))
}

function normalizeConfig(values) {
  var m = values || {}
  var speedVal = m["screensaver.speed-ms"] !== undefined ? m["screensaver.speed-ms"] : m.speedMs
  var maxLenVal = m["screensaver.max-length"] !== undefined ? m["screensaver.max-length"] : m.maxLength
  var defLenVal = m["screensaver.default-length"] !== undefined ? m["screensaver.default-length"] : m.defaultLength
  var dimVal = m["screensaver.dim-brightness"] !== undefined ? m["screensaver.dim-brightness"] : m.dimBrightness

  var defaultLength = _parseIntBounded(defLenVal, 5, 2, 20)
  var maxLength = _parseIntBounded(maxLenVal, 16, Math.max(6, defaultLength + 1), 100)
  return {
    speedMs: _parseIntBounded(speedVal, 40, 16, 500),
    defaultLength: defaultLength,
    maxLength: maxLength,
    dimBrightness: _parseIntBounded(dimVal, 15, 5, 100)
  }
}

function tintDarkHex(hex, factor) {
  var s = String(hex || "#458588").replace(/^#/, "")
  if (s.length !== 6) return "#0c1617"
  var r = Math.max(0, Math.min(255, Math.round(parseInt(s.slice(0, 2), 16) * factor)))
  var g = Math.max(0, Math.min(255, Math.round(parseInt(s.slice(2, 4), 16) * factor)))
  var b = Math.max(0, Math.min(255, Math.round(parseInt(s.slice(4, 6), 16) * factor)))
  function h2(n) { return (n < 16 ? "0" : "") + n.toString(16) }
  return "#" + h2(r) + h2(g) + h2(b)
}

function normalizePalette(palette) {
  var src = (palette && palette.length > 0) ? palette : DEFAULT_PALETTE
  var out = []
  for (var i = 0; i < src.length; i++) {
    var c = String(src[i] || "").trim()
    var low = c.toLowerCase()
    if (!c || low === "#000000" || low === "#ffffff") continue
    out.push(c)
  }
  return out.length > 0 ? out : DEFAULT_PALETTE.slice()
}

function pickNextColor(palette, lastIdx) {
  var pool = normalizePalette(palette)
  var idx = Math.floor(Math.random() * pool.length)
  if (pool.length > 1 && idx === lastIdx) {
    idx = (idx + 1 + Math.floor(Math.random() * (pool.length - 1))) % pool.length
  }
  var stroke = pool[idx]
  return {
    idx: idx,
    stroke: stroke,
    fill: tintDarkHex(stroke, 0.18)
  }
}

// Octant-symmetric 14x14 pixelated shaded orb centered inside the 16x16 px cell (margin = 1px)
// Row widths: [4, 8, 10, 12, 12, 14, 14, 14, 14, 12, 12, 10, 8, 4] (38 spans <= foodPoolSize 48)
function computeFoodSpans(cellSize, px) {
  var sub = 14
  var margin = px
  var lx = -0.5, ly = -0.5, lz = 0.707
  var half = (sub - 1) / 2.0
  var radius = 6.8
  var spans = []

  for (var r = 0; r < sub; r++) {
    var y = (r - half) / radius
    var rowStart = -1
    var rowColor = ""
    for (var c = 0; c < sub; c++) {
      var x = (c - half) / radius
      var col = ""
      var r2 = x * x + y * y
      if (r2 <= 1.0) {
        var z = Math.sqrt(Math.max(0.0, 1.0 - r2))
        var dot = x * lx + y * ly + z * lz
        col = dot > 0.4 ? "#ffffff"
          : (dot > 0.0 ? "#c8c8c8"
          : (dot > -0.4 ? "#888888" : "#444444"))
      }
      if (col !== rowColor) {
        if (rowColor !== "") {
          spans.push({
            dx: margin + rowStart * px,
            dy: margin + r * px,
            w: (c - rowStart) * px,
            h: px,
            color: rowColor
          })
        }
        rowStart = c
        rowColor = col
      }
    }
    if (rowColor !== "") {
      spans.push({
        dx: margin + rowStart * px,
        dy: margin + r * px,
        w: (sub - rowStart) * px,
        h: px,
        color: rowColor
      })
    }
  }
  return spans
}

function computeGrid(width, height) {
  var w = Math.max(320, Math.floor(width || 1440))
  var h = Math.max(200, Math.floor(height || 900))
  var targetCell = Math.max(32, Math.floor(w / 26))
  // 16x16 pixel grid with 2px borders -> 12x12 even interior for crisp symmetric blocky 4x4 eyes
  var px = Math.max(3, Math.round(targetCell / 16))
  var cellSize = px * 16
  var borderPx = px * 2
  var gridW = Math.max(6, Math.floor(w / cellSize))
  var gridH = Math.max(4, Math.floor(h / cellSize))
  var offsetX = snapPx(Math.max(0, Math.floor((w - gridW * cellSize) / 2)), px)
  var offsetY = snapPx(Math.max(0, Math.floor((h - gridH * cellSize) / 2)), px)
  return {
    width: w,
    height: h,
    px: px,
    cellSize: cellSize,
    borderPx: borderPx,
    gridW: gridW,
    gridH: gridH,
    offsetX: offsetX,
    offsetY: offsetY,
    foodTemplate: computeFoodSpans(cellSize, px)
  }
}

function snakeAt(eng, offset) {
  var idx = (eng.shead - eng.slen + 1 + offset + SNAKE_MAX) % SNAKE_MAX
  return { x: eng.sx[idx], y: eng.sy[idx] }
}

function onSnake(eng, gx, gy) {
  for (var i = 0; i < eng.slen; i++) {
    var idx = (eng.shead - eng.slen + 1 + i + SNAKE_MAX) % SNAKE_MAX
    if (eng.sx[idx] === gx && eng.sy[idx] === gy) return true
  }
  return false
}

function spawnFood(eng) {
  var gw = eng.grid.gridW
  var gh = eng.grid.gridH
  for (var attempt = 0; attempt < 5000; attempt++) {
    var fx = Math.floor(Math.random() * gw)
    var fy = Math.floor(Math.random() * gh)
    if (!onSnake(eng, fx, fy)) {
      eng.foodX = fx
      eng.foodY = fy
      return
    }
  }
  for (var y = 0; y < gh; y++) {
    for (var x = 0; x < gw; x++) {
      if (!onSnake(eng, x, y)) {
        eng.foodX = x
        eng.foodY = y
        return
      }
    }
  }
}

function resetSnake(eng, changeColor) {
  if (changeColor) {
    var c = pickNextColor(eng.palette, eng.colorIdx)
    eng.colorIdx = c.idx
    eng.strokeColor = c.stroke
    eng.fillColor = c.fill
  }
  var gw = eng.grid.gridW
  var gh = eng.grid.gridH
  var cx = Math.floor(gw / 2)
  var cy = Math.floor(gh / 2)
  var slen = eng.cfg.defaultLength
  if (slen > gw - 2) slen = gw - 2
  if (slen < 2) slen = 2
  eng.slen = slen
  eng.sdir = 0
  eng.shead = slen - 1

  var startX = cx - (slen - 1)
  if (startX < 1) startX = 1
  if (startX + slen - 1 >= gw - 1) startX = Math.max(0, gw - slen - 1)
  for (var i = 0; i < slen; i++) {
    eng.sx[i] = startX + i
    eng.sy[i] = cy
  }
  eng.stepPrevHeadX = eng.sx[slen - 2]
  eng.stepPrevHeadY = eng.sy[slen - 2]
  eng.pendingGrowth = 0.0
  eng.tailOffset = 0.0
  eng.stepTailStart = 0.0
  eng.stepTailAdvance = 0.0
  spawnFood(eng)
}

function createEngine(grid, cfg, palette) {
  var total = Math.max(16, grid.gridW * grid.gridH)
  var colorPick = pickNextColor(palette, -1)
  var eng = {
    grid: grid,
    cfg: cfg || normalizeConfig({}),
    palette: normalizePalette(palette),
    colorIdx: colorPick.idx,
    strokeColor: colorPick.stroke,
    fillColor: colorPick.fill,
    sx: new Int32Array(SNAKE_MAX),
    sy: new Int32Array(SNAKE_MAX),
    shead: 0,
    slen: 2,
    sdir: 0,
    stepPrevHeadX: 0,
    stepPrevHeadY: 0,
    pendingGrowth: 0.0,
    tailOffset: 0.0,
    stepTailStart: 0.0,
    stepTailAdvance: 0.0,
    foodX: 0,
    foodY: 0,
    bfsVis: new Int32Array(total),
    bfsQx: new Int32Array(total),
    bfsQy: new Int32Array(total),
    bfsQd: new Int32Array(total),
    bfsCap: total,
    // Reusable zero-GC render frame pools (eliminates ~12,000 obj allocs/sec at 120 Hz)
    _fillPool: [],
    _borderPool: [],
    _eyePool: [],
    _foodPool: [],
    _frameObj: {
      strokeColor: colorPick.stroke,
      fillColor: colorPick.fill,
      fills: [],
      borders: [],
      eyes: [],
      foodSpans: []
    },
    _lastFoodFx: -1,
    _lastFoodFy: -1
  }
  resetSnake(eng, false)
  return eng
}

function updatePalette(eng, palette) {
  if (!eng) return
  eng.palette = normalizePalette(palette)
  var c = pickNextColor(eng.palette, -1)
  eng.colorIdx = c.idx
  eng.strokeColor = c.stroke
  eng.fillColor = c.fill
}

function resizeEngine(eng, grid) {
  if (!eng || !grid) return
  eng.grid = grid
  var total = Math.max(16, grid.gridW * grid.gridH)
  if (total > eng.bfsCap) {
    eng.bfsVis = new Int32Array(total)
    eng.bfsQx = new Int32Array(total)
    eng.bfsQy = new Int32Array(total)
    eng.bfsQd = new Int32Array(total)
    eng.bfsCap = total
  }
  eng._lastFoodFx = -1
  eng._lastFoodFy = -1
  resetSnake(eng, false)
}

function isBody(eng, gx, gy, ignoreTail) {
  if (gx < 0 || gx >= eng.grid.gridW || gy < 0 || gy >= eng.grid.gridH) return true
  for (var i = ignoreTail; i < eng.slen; i++) {
    var idx = (eng.shead - eng.slen + 1 + i + SNAKE_MAX) % SNAKE_MAX
    if (eng.sx[idx] === gx && eng.sy[idx] === gy) return true
  }
  return false
}

function bfsDist(eng, startX, startY, targetX, targetY, ignoreTail) {
  var gw = eng.grid.gridW
  var gh = eng.grid.gridH
  var total = gw * gh
  var unreach = total + 1000
  if (total <= 0 || total > eng.bfsCap) return unreach
  if (startX === targetX && startY === targetY) return 0

  var vis = eng.bfsVis
  vis.fill(0, 0, total)
  var si = startY * gw + startX
  if (si < 0 || si >= total) return unreach
  vis[si] = 1

  var qx = eng.bfsQx
  var qy = eng.bfsQy
  var qd = eng.bfsQd
  var qfront = 0
  var qback = 0
  qx[qback] = startX
  qy[qback] = startY
  qd[qback] = 0
  qback++

  while (qfront < qback) {
    var cx = qx[qfront]
    var cy = qy[qfront]
    var cd = qd[qfront]
    qfront++

    for (var d = 0; d < 4; d++) {
      var nx = cx + DX[d]
      var ny = cy + DY[d]
      if (nx < 0 || nx >= gw || ny < 0 || ny >= gh) continue
      if (nx === targetX && ny === targetY) return cd + 1
      var ni = ny * gw + nx
      if (vis[ni]) continue
      if (isBody(eng, nx, ny, ignoreTail)) continue
      vis[ni] = 1
      qx[qback] = nx
      qy[qback] = ny
      qd[qback] = cd + 1
      qback++
    }
  }
  return unreach
}

function step(eng) {
  // Retire completed tail cell(s) from the previous step so tailOffset stays in [0, 1)
  var drop = Math.floor(eng.tailOffset + 1e-9)
  if (drop > 0) {
    if (drop > eng.slen - 2) drop = Math.max(0, eng.slen - 2)
    eng.slen -= drop
    eng.tailOffset -= drop
    if (eng.tailOffset < 1e-9) eng.tailOffset = 0.0
  }

  var headIdx = eng.shead
  var headX = eng.sx[headIdx]
  var headY = eng.sy[headIdx]
  var totalCells = eng.grid.gridW * eng.grid.gridH
  var unreach = totalCells + 1000

  var bestDir = -1
  var minFoodDist = unreach
  var bestSafeStallDir = -1
  var maxTailDistSafe = -1
  var bestUnsafeDir = -1
  var maxTailDistUnsafe = -1

  var tail0Idx = (eng.shead - eng.slen + 1 + SNAKE_MAX) % SNAKE_MAX
  var tail1Idx = (eng.shead - eng.slen + 2 + SNAKE_MAX) % SNAKE_MAX
  var canClearTail0 = (eng.tailOffset <= 1e-6 && eng.pendingGrowth <= 1e-6)

  for (var i = 0; i < 4; i++) {
    var turn = (i === 0) ? 0 : (i === 1) ? 1 : (i === 2) ? 3 : 2
    var d = (eng.sdir + turn) % 4
    var nx = headX + DX[d]
    var ny = headY + DY[d]
    var ateFood = (nx === eng.foodX && ny === eng.foodY)
    var ignoreTail = (canClearTail0 && !ateFood) ? 1 : 0

    if (isBody(eng, nx, ny, ignoreTail)) continue

    var dFood = bfsDist(eng, nx, ny, eng.foodX, eng.foodY, ignoreTail)
    var ntx = ignoreTail ? eng.sx[tail1Idx] : eng.sx[tail0Idx]
    var nty = ignoreTail ? eng.sy[tail1Idx] : eng.sy[tail0Idx]
    var dTail = bfsDist(eng, nx, ny, ntx, nty, ignoreTail)
    var safe = (dTail < unreach) || (nx === ntx && ny === nty)

    if (safe) {
      if (dFood < minFoodDist) {
        minFoodDist = dFood
        bestDir = d
      }
      if (dTail > maxTailDistSafe) {
        maxTailDistSafe = (dTail === unreach) ? 0 : dTail
        bestSafeStallDir = d
      }
    } else {
      if (dTail > maxTailDistUnsafe) {
        maxTailDistUnsafe = (dTail === unreach) ? 0 : dTail
        bestUnsafeDir = d
      }
    }
  }

  if (bestDir === -1) {
    if (bestSafeStallDir !== -1) bestDir = bestSafeStallDir
    else if (bestUnsafeDir !== -1) bestDir = bestUnsafeDir
  }
  if (bestDir === -1) {
    for (var d2 = 0; d2 < 4; d2++) {
      if (!isBody(eng, headX + DX[d2], headY + DY[d2], 0)) {
        bestDir = d2
        break
      }
    }
  }

  if (bestDir === -1 || eng.slen >= totalCells - 1 || eng.slen >= SNAKE_MAX - 2) {
    resetSnake(eng, true)
    return true
  }

  eng.sdir = bestDir
  var nnx = headX + DX[bestDir]
  var nny = headY + DY[bestDir]
  var ate = (nnx === eng.foodX && nny === eng.foodY)

  eng.stepPrevHeadX = headX
  eng.stepPrevHeadY = headY
  eng.shead = (eng.shead + 1) % SNAKE_MAX
  eng.sx[eng.shead] = nnx
  eng.sy[eng.shead] = nny
  eng.slen++

  if (ate) {
    eng.pendingGrowth += 1.0
    spawnFood(eng)
  }

  // Spread each +1 growth smoothly across 4 steps (75% tail speed) so rear never freezes
  var growNow = 0.0
  if (eng.pendingGrowth > 1e-9) {
    growNow = Math.min(eng.pendingGrowth, 0.25)
    eng.pendingGrowth -= growNow
    if (eng.pendingGrowth < 1e-9) eng.pendingGrowth = 0.0
  }
  var adv = 1.0 - growNow
  eng.stepTailStart = eng.tailOffset
  eng.stepTailAdvance = adv
  eng.tailOffset = eng.stepTailStart + adv

  var visibleLen = eng.slen - eng.tailOffset
  if (visibleLen >= eng.cfg.maxLength - 1e-6) {
    resetSnake(eng, true)
    return true
  }
  return false
}

function _pushRect(out, pool, idx, x, y, w, h, color) {
  var obj = pool[idx]
  if (!obj) {
    obj = { x: x, y: y, w: w, h: h, color: color || "" }
    pool[idx] = obj
  } else {
    obj.x = x
    obj.y = y
    obj.w = w
    obj.h = h
    if (color !== undefined) obj.color = color
  }
  out[idx] = obj
  return idx + 1
}

function appendOpenBorders(out, pool, bCount, x0, y0, x1, y1, b, openUp, openDown, openLeft, openRight) {
  if (x1 <= x0 || y1 <= y0) return bCount
  var w = x1 - x0
  var h = y1 - y0
  if (!openUp) bCount = _pushRect(out, pool, bCount, x0, y0, w, Math.min(b, h))
  if (!openDown) bCount = _pushRect(out, pool, bCount, x0, Math.max(y0, y1 - b), w, Math.min(b, h))
  if (!openLeft) bCount = _pushRect(out, pool, bCount, x0, y0, Math.min(b, w), h)
  if (!openRight) bCount = _pushRect(out, pool, bCount, Math.max(x0, x1 - b), y0, Math.min(b, w), h)

  if (openUp && openLeft) bCount = _pushRect(out, pool, bCount, x0, y0, Math.min(b, w), Math.min(b, h))
  if (openUp && openRight) bCount = _pushRect(out, pool, bCount, Math.max(x0, x1 - b), y0, Math.min(b, w), Math.min(b, h))
  if (openDown && openLeft) bCount = _pushRect(out, pool, bCount, x0, Math.max(y0, y1 - b), Math.min(b, w), Math.min(b, h))
  if (openDown && openRight) bCount = _pushRect(out, pool, bCount, Math.max(x0, x1 - b), Math.max(y0, y1 - b), Math.min(b, w), Math.min(b, h))
  return bCount
}

function buildRenderFrame(eng, grid, tRaw, dprRaw) {
  var t = tRaw < 0.0 ? 0.0 : (tRaw > 1.0 ? 1.0 : tRaw)
  var dpr = (dprRaw && dprRaw > 0) ? dprRaw : 1.0
  var px = grid.px
  var cell = grid.cellSize
  var b = grid.borderPx
  var ox = grid.offsetX
  var oy = grid.offsetY

  var frame = eng._frameObj
  var fills = frame.fills
  var borders = frame.borders
  var eyes = frame.eyes
  var fPool = eng._fillPool
  var bPool = eng._borderPool
  var ePool = eng._eyePool
  var fCount = 0
  var bCount = 0
  var eCount = 0

  var fx = eng.foodX * cell + ox
  var fy = eng.foodY * cell + oy

  if (eng.slen >= 2) {
    var cur = eng.stepTailStart + eng.stepTailAdvance * t
    var maxBase = Math.max(0, eng.slen - 2)
    var baseIdx = Math.min(maxBase, Math.floor(cur + 1e-9))
    var sliceFrac = cur - baseIdx
    var trim = sliceFrac > 1e-6 ? snapDevicePx(sliceFrac * cell, dpr) : 0
    if (trim >= cell && baseIdx < maxBase) {
      baseIdx += 1
      trim = 0
    }

    // 1. Continuous receding tail slice heading toward path[baseIdx + 1]
    var anchorStart = baseIdx
    if (trim > 0 && trim < cell && baseIdx < eng.slen - 1) {
      var tp0 = snakeAt(eng, baseIdx)
      var tp1 = snakeAt(eng, baseIdx + 1)
      var tx0 = tp0.x * cell + ox
      var ty0 = tp0.y * cell + oy
      var tx1 = tx0 + cell
      var ty1 = ty0 + cell
      var tdx = tp1.x - tp0.x
      var tdy = tp1.y - tp0.y
      if (tdx > 0) tx0 += trim
      else if (tdx < 0) tx1 -= trim
      else if (tdy > 0) ty0 += trim
      else if (tdy < 0) ty1 -= trim
      if (tx1 > tx0 && ty1 > ty0) {
        fCount = _pushRect(fills, fPool, fCount, tx0, ty0, tx1 - tx0, ty1 - ty0)
        bCount = appendOpenBorders(borders, bPool, bCount, tx0, ty0, tx1, ty1, b, tdy < 0, tdy > 0, tdx < 0, tdx > 0)
      }
      anchorStart = baseIdx + 1
    }

    // 2. Tail anchor & body segments up to neck (slen - 2)
    for (var i = anchorStart; i <= eng.slen - 2; i++) {
      var p = snakeAt(eng, i)
      var next = snakeAt(eng, i + 1)
      var sx = p.x * cell + ox
      var sy = p.y * cell + oy
      fCount = _pushRect(fills, fPool, fCount, sx, sy, cell, cell)

      var toDx = next.x - p.x
      var toDy = next.y - p.y
      if (i === baseIdx && trim <= 0) {
        bCount = appendOpenBorders(borders, bPool, bCount, sx, sy, sx + cell, sy + cell, b, toDy < 0, toDy > 0, toDx < 0, toDx > 0)
      } else {
        var prev = snakeAt(eng, i - 1)
        var fromDx = p.x - prev.x
        var fromDy = p.y - prev.y
        var openR = (toDx > 0 || fromDx < 0)
        var openL = (toDx < 0 || fromDx > 0)
        var openD = (toDy > 0 || fromDy < 0)
        var openU = (toDy < 0 || fromDy > 0)
        bCount = appendOpenBorders(borders, bPool, bCount, sx, sy, sx + cell, sy + cell, b, openU, openD, openL, openR)
      }
    }

    // 3. Hardware-pixel smooth sliding head (zero corner seam slice across all 4 turn directions)
    var head = snakeAt(eng, eng.slen - 1)
    var moveDx = head.x - eng.stepPrevHeadX
    var moveDy = head.y - eng.stepPrevHeadY
    var shift = snapDevicePx(t * cell, dpr)
    var nx0 = eng.stepPrevHeadX * cell + ox
    var ny0 = eng.stepPrevHeadY * cell + oy
    var hx = nx0 + moveDx * shift
    var hy = ny0 + moveDy * shift

    var neckPrev = (eng.slen >= 3) ? snakeAt(eng, eng.slen - 3) : snakeAt(eng, 0)
    var neckFromDx = eng.stepPrevHeadX - neckPrev.x
    var neckFromDy = eng.stepPrevHeadY - neckPrev.y

    fCount = _pushRect(fills, fPool, fCount, hx, hy, cell, cell)

    var hOpenU = (moveDy > 0)
    var hOpenD = (moveDy < 0)
    var hOpenL = (moveDx > 0)
    var hOpenR = (moveDx < 0)

    if (!hOpenL) bCount = _pushRect(borders, bPool, bCount, hx, hy, b, cell)
    if (!hOpenR) bCount = _pushRect(borders, bPool, bCount, hx + cell - b, hy, b, cell)

    if (!hOpenU) {
      var topX0 = hx
      var topX1 = hx + cell
      if (moveDx > 0 && neckFromDy > 0) topX0 = Math.max(hx, nx0 + cell - b)
      if (moveDx < 0 && neckFromDy > 0) topX1 = Math.min(hx + cell, nx0 + b)
      if (topX1 > topX0) bCount = _pushRect(borders, bPool, bCount, topX0, hy, topX1 - topX0, b)
    }
    if (!hOpenD) {
      var botX0 = hx
      var botX1 = hx + cell
      if (moveDx > 0 && neckFromDy < 0) botX0 = Math.max(hx, nx0 + cell - b)
      if (moveDx < 0 && neckFromDy < 0) botX1 = Math.min(hx + cell, nx0 + b)
      if (botX1 > botX0) bCount = _pushRect(borders, bPool, bCount, botX0, hy + cell - b, botX1 - botX0, b)
    }
    if (hOpenU && moveDy > 0) {
      if (neckFromDx > 0) {
        bCount -= 2
        var lTopD = Math.max(hy, ny0 + cell - b)
        if (hy + cell > lTopD) bCount = _pushRect(borders, bPool, bCount, hx, lTopD, b, hy + cell - lTopD)
        bCount = _pushRect(borders, bPool, bCount, hx + cell - b, hy, b, cell)
      } else if (neckFromDx < 0) {
        bCount -= 2
        var rTopD = Math.max(hy, ny0 + cell - b)
        bCount = _pushRect(borders, bPool, bCount, hx, hy, b, cell)
        if (hy + cell > rTopD) bCount = _pushRect(borders, bPool, bCount, hx + cell - b, rTopD, b, hy + cell - rTopD)
      }
    }
    if (hOpenD && moveDy < 0) {
      if (neckFromDx > 0) {
        bCount -= 2
        var lBotU = Math.min(hy + cell, ny0 + b)
        if (lBotU > hy) bCount = _pushRect(borders, bPool, bCount, hx, hy, b, lBotU - hy)
        bCount = _pushRect(borders, bPool, bCount, hx + cell - b, hy, b, cell)
      } else if (neckFromDx < 0) {
        bCount -= 2
        var rBotU = Math.min(hy + cell, ny0 + b)
        bCount = _pushRect(borders, bPool, bCount, hx, hy, b, cell)
        if (rBotU > hy) bCount = _pushRect(borders, bPool, bCount, hx + cell - b, hy, b, rBotU - hy)
      }
    }

    // 4. Bold blocky 4x4 px square eyes cleanly centered in the 12x12 px interior
    //    (1px margin from outer 2px border, 2px symmetric bridge between eyes) +
    //    true 8-way integer-grid 2x2 px food-tracking pupils (0, 1, or 2 px offset — never half-px).
    var eyeSize = 4 * px
    var pupSize = 2 * px
    var eyeX1, eyeY1, eyeX2, eyeY2

    if (moveDx !== 0) {
      var snoutX = (moveDx > 0) ? (hx + 9 * px) : (hx + 3 * px)
      eyeX1 = snoutX; eyeY1 = hy + 3 * px
      eyeX2 = snoutX; eyeY2 = hy + 9 * px
    } else {
      var snoutY = (moveDy > 0) ? (hy + 9 * px) : (hy + 3 * px)
      eyeX1 = hx + 3 * px; eyeY1 = snoutY
      eyeX2 = hx + 9 * px; eyeY2 = snoutY
    }

    // Continuous head-center to food-center vector for true 8-way gaze tracking
    var vx = (fx + cell * 0.5) - (hx + cell * 0.5)
    var vy = (fy + cell * 0.5) - (hy + cell * 0.5)
    var dz = cell * 0.35
    var pupStepX = 1
    var pupStepY = 1
    if (Math.abs(vx) < dz && Math.abs(vy) < dz) {
      // About to eat food: lock gaze forward in movement direction
      pupStepX = (moveDx > 0) ? 2 : (moveDx < 0 ? 0 : 1)
      pupStepY = (moveDy > 0) ? 2 : (moveDy < 0 ? 0 : 1)
    } else {
      pupStepX = (vx > dz) ? 2 : (vx < -dz ? 0 : 1)
      pupStepY = (vy > dz) ? 2 : (vy < -dz ? 0 : 1)
    }

    var pOffX = pupStepX * px
    var pOffY = pupStepY * px
    eCount = _pushRect(eyes, ePool, eCount, eyeX1, eyeY1, eyeSize, eyeSize, "#ffffff")
    eCount = _pushRect(eyes, ePool, eCount, eyeX2, eyeY2, eyeSize, eyeSize, "#ffffff")
    eCount = _pushRect(eyes, ePool, eCount, eyeX1 + pOffX, eyeY1 + pOffY, pupSize, pupSize, "#09090b")
    eCount = _pushRect(eyes, ePool, eCount, eyeX2 + pOffX, eyeY2 + pOffY, pupSize, pupSize, "#09090b")
  }

  fills.length = fCount
  borders.length = bCount
  eyes.length = eCount

  if (eng._lastFoodFx !== fx || eng._lastFoodFy !== fy) {
    eng._lastFoodFx = fx
    eng._lastFoodFy = fy
    var foodSpans = frame.foodSpans
    var fdPool = eng._foodPool
    var tpl = grid.foodTemplate
    var fdCount = 0
    for (var fi = 0; fi < tpl.length; fi++) {
      var s = tpl[fi]
      fdCount = _pushRect(foodSpans, fdPool, fdCount, fx + s.dx, fy + s.dy, s.w, s.h, s.color)
    }
    foodSpans.length = fdCount
  }

  frame.strokeColor = eng.strokeColor
  frame.fillColor = eng.fillColor
  return frame
}

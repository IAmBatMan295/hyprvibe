-- Framed Poster dashboard (77-col rounded frame, centered 70-col NEOVIM logo,
-- 2x5 key matrix covering all preset keys, startup stats in bottom border).
local WIDTH = 77
local INNER_W = WIDTH - 2
local BORDER_HL = "NonText"
local HEADER_HL = "SnacksDashboardHeader"
local HIDDEN_CURSOR_HL = "HyprVibeDashHiddenCursor"

local saved_guicursor = nil

local function sync_cursor()
  local buf = vim.api.nvim_get_current_buf()
  local on_dash = vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].filetype == "snacks_dashboard"
  if on_dash then
    vim.api.nvim_set_hl(0, HIDDEN_CURSOR_HL, { blend = 100, nocombine = true })
    if not saved_guicursor then
      saved_guicursor = vim.o.guicursor
      vim.o.guicursor = saved_guicursor .. ",n:block-" .. HIDDEN_CURSOR_HL
    end
  elseif saved_guicursor then
    vim.o.guicursor = saved_guicursor
    saved_guicursor = nil
  end
end

local function setup_hidden_cursor()
  local group = vim.api.nvim_create_augroup("HyprVibeDashHiddenCursor", { clear = true })
  vim.api.nvim_create_autocmd("FileType", {
    group = group,
    pattern = "snacks_dashboard",
    callback = sync_cursor,
  })
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = { "SnacksDashboardOpened", "SnacksDashboardUpdate" },
    callback = function()
      vim.schedule(sync_cursor)
    end,
  })
  vim.api.nvim_create_autocmd({ "BufEnter", "WinEnter", "ColorScheme" }, {
    group = group,
    callback = sync_cursor,
  })
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = group,
    callback = function()
      if saved_guicursor then
        vim.o.guicursor = saved_guicursor
        saved_guicursor = nil
      end
    end,
  })
  sync_cursor()
end

local LOGO_LINES = {
  "####    ### ########## ########  ###     ### ########### ####     ####",
  "#####   ### ###       ###    ### ###     ###     ###     ###### ######",
  "######  ### ###       ###    ### ###     ###     ###     ### ##### ###",
  "### ### ### ########  ###    ### ###     ###     ###     ###  ###  ###",
  "###  ###### ###       ###    ###  ###   ###      ###     ###       ###",
  "###   ##### ###       ###    ###   #######       ###     ###       ###",
  "###    #### ########## ########      ###     ########### ###       ###",
}

local function dw(s)
  return vim.api.nvim_strwidth(s or "")
end

local function segs_dw(segs)
  local w = 0
  for _, seg in ipairs(segs) do
    w = w + dw(seg[1])
  end
  return w
end

local function append_segs(dst, src)
  for _, s in ipairs(src) do
    dst[#dst + 1] = s
  end
  return dst
end

local function pad_right(segs, width)
  local out = vim.deepcopy(segs)
  local rem = width - segs_dw(out)
  if rem > 0 then
    out[#out + 1] = { string.rep(" ", rem) }
  end
  return out
end

local function trunc(s, max_w)
  if dw(s) <= max_w then
    return s
  end
  if max_w <= 1 then
    return s:sub(1, max_w)
  end
  local out = ""
  for _, ch in ipairs(vim.fn.split(s, "\\zs")) do
    if dw(out .. ch) >= max_w then
      break
    end
    out = out .. ch
  end
  return out .. "…"
end

local function box_row(segs)
  local line = { { "│", hl = BORDER_HL } }
  append_segs(line, pad_right(segs, INNER_W))
  line[#line + 1] = { "│", hl = BORDER_HL }
  return { text = line }
end

local function hrule(lchar, rchar)
  return { text = { { lchar .. string.rep("─", INNER_W) .. rchar, hl = BORDER_HL } } }
end

local function resolve_keys(self)
  local snacks_sections = require("snacks.dashboard").sections
  local out = {}
  for _, raw in ipairs((self.opts.preset and self.opts.preset.keys) or {}) do
    local item = vim.deepcopy(raw)
    if item.section and snacks_sections[item.section] then
      item = snacks_sections[item.section](item)
    end
    if item then
      out[#out + 1] = {
        icon = item.icon or "",
        key = item.key or "",
        desc = item.desc or "",
        action = item.action,
      }
    end
  end
  return out
end

local function startup_segs()
  local sd = require("snacks.dashboard")
  sd.lazy_stats = sd.lazy_stats and sd.lazy_stats.startuptime > 0 and sd.lazy_stats or require("lazy.stats").stats()
  local ms = (math.floor(sd.lazy_stats.startuptime * 100 + 0.5) / 100)
  return {
    { "⚡ ", hl = "SnacksDashboardSpecial" },
    { "Neovim loaded ", hl = "SnacksDashboardFooter" },
    { sd.lazy_stats.loaded .. "/" .. sd.lazy_stats.count, hl = "SnacksDashboardSpecial" },
    { " plugins in ", hl = "SnacksDashboardFooter" },
    { ms .. "ms", hl = "SnacksDashboardSpecial" },
  }
end

local function cell_segs(k, cw)
  local icon = k.icon ~= "" and (k.icon .. " ") or ""
  local ktxt = "[" .. k.key .. "]"
  local desc = trunc(k.desc, math.max(4, cw - dw(icon) - dw(ktxt) - 1))
  local gap = math.max(1, cw - dw(icon) - dw(desc) - dw(ktxt))
  local segs = {}
  if icon ~= "" then
    segs[#segs + 1] = { icon, hl = "SnacksDashboardIcon" }
  end
  segs[#segs + 1] = { desc, hl = "SnacksDashboardDesc" }
  segs[#segs + 1] = { string.rep(" ", gap) }
  segs[#segs + 1] = { ktxt, hl = "SnacksDashboardKey" }
  return pad_right(segs, cw)
end

local function poster_section(self)
  local keys = resolve_keys(self)
  local items = {
    hrule("╭", "╮"),
    box_row({}),
  }
  local logo_w = 0
  for _, line in ipairs(LOGO_LINES) do
    logo_w = math.max(logo_w, dw(line))
  end
  local logo_pad = string.rep(" ", math.max(0, math.floor((INNER_W - logo_w) / 2)))
  for _, line in ipairs(LOGO_LINES) do
    items[#items + 1] = box_row({ { logo_pad }, { line, hl = HEADER_HL } })
  end
  items[#items + 1] = box_row({})
  items[#items + 1] = hrule("├", "┤")
  items[#items + 1] = box_row({})

  -- 2-column matrix: 2 + 33 + 5 ("  │  ") + 33 + 2 = 75 (INNER_W)
  local cw = 33
  for row = 0, math.ceil(#keys / 2) - 1 do
    local line = { { "│  ", hl = BORDER_HL } }
    for col = 1, 2 do
      local k = keys[row * 2 + col]
      if k then
        append_segs(line, cell_segs(k, cw))
      else
        line[#line + 1] = { string.rep(" ", cw) }
      end
      if col == 1 then
        line[#line + 1] = { "  │  ", hl = BORDER_HL }
      end
    end
    line[#line + 1] = { "  │", hl = BORDER_HL }
    items[#items + 1] = { text = line }
  end

  items[#items + 1] = box_row({})
  local st = startup_segs()
  local rem = math.max(0, INNER_W - (segs_dw(st) + 2))
  local left_dash = math.floor(rem / 2)
  local bot = { { "╰" .. string.rep("─", left_dash) .. " ", hl = BORDER_HL } }
  append_segs(bot, st)
  bot[#bot + 1] = { " " .. string.rep("─", rem - left_dash) .. "╯", hl = BORDER_HL }
  items[#items + 1] = { text = bot }

  for _, k in ipairs(keys) do
    items[#items + 1] = { key = k.key, action = k.action, desc = k.desc, hidden = true }
  end
  return items
end

return {
  {
    "folke/snacks.nvim",
    init = setup_hidden_cursor,
    opts = {
      dashboard = {
        width = WIDTH,
        preset = { header = table.concat(LOGO_LINES, "\n") },
        sections = { poster_section },
      },
    },
  },
}

-- HyprVibe Dynamic Theme Loader for Neovim
local M = {}

M.theme_file = vim.fn.expand("~/.local/state/hyprvibe/current/theme.name")
M.colors_file = vim.fn.expand("~/.local/state/hyprvibe/current/colors.toml")
M.active_theme = nil
M.last_state_theme = nil

M.theme_map = {
  ["catppuccin"] = "catppuccin-mocha",
  ["monochrome"] = "immortal",
  -- Intentional: keep Neovim on dark black-metal (immortal) under monochrome-light
  ["monochrome-light"] = "immortal",
  ["flexoki-light"] = "flexoki-light",
  ["iron-man"] = "ashen",
  ["everforest"] = "everforest",
  ["gruvbox"] = "gruvbox",
}

M.plugin_map = {
  ["catppuccin-mocha"] = "catppuccin",
  ["immortal"] = "black-metal",
  ["flexoki-light"] = "flexoki",
  ["ashen"] = "ashen",
  ["everforest"] = "everforest",
  ["gruvbox"] = "gruvbox",
}

M.light_colorschemes = {
  ["flexoki-light"] = true,
}

function M.read_disk_theme()
  if vim.fn.filereadable(M.theme_file) == 1 then
    local lines = vim.fn.readfile(M.theme_file)
    if #lines > 0 and lines[1] ~= "" then
      return vim.trim(lines[1])
    end
  end
  return nil
end

function M.get_hyprvibe_theme()
  local disk_theme = M.read_disk_theme()

  -- Detect external system theme changes
  if disk_theme and disk_theme ~= M.last_state_theme then
    M.last_state_theme = disk_theme
    M.active_theme = disk_theme
    return disk_theme
  end

  return M.active_theme or disk_theme or "monochrome"
end

function M.sync_terminal_bg()
  if #vim.api.nvim_list_uis() == 0 then
    return
  end
  local normal_hl = vim.api.nvim_get_hl(0, { name = "Normal" })
  local bg = normal_hl.bg
  if bg then
    local r = bit.band(bit.rshift(bg, 16), 0xff)
    local g = bit.band(bit.rshift(bg, 8), 0xff)
    local b = bit.band(bg, 0xff)
    local osc11 = string.format("\x1b]11;rgb:%02x%02x/%02x%02x/%02x%02x\x1b\\", r, r, g, g, b, b)
    local seq = os.getenv("TMUX") and ("\x1bPtmux;\x1b" .. osc11:gsub("\x1b", "\x1b\x1b") .. "\x1b\\") or osc11
    pcall(function()
      io.stdout:write(seq)
      io.stdout:flush()
    end)
  end
end

function M.read_colors_overrides(path)
  local target = path or M.colors_file
  local out = {}
  if not target or vim.fn.filereadable(target) ~= 1 then
    return out
  end
  for _, raw in ipairs(vim.fn.readfile(target)) do
    local line = vim.trim(raw)
    if line ~= "" and line:sub(1, 1) ~= "#" then
      local key, val = line:match("^([%w_.-]+)%s*=%s*(.+)$")
      if key == "nvim_colorscheme" or key == "nvim_plugin" or key == "nvim_background" then
        local v = vim.trim(val)
        local dq = v:match('^"([^"]*)"')
        local sq = v:match("^'([^']*)'")
        v = dq or sq or vim.trim((v:gsub("#.*$", "")))
        if v ~= "" then
          if key == "nvim_colorscheme" then
            out.colorscheme = v
          elseif key == "nvim_plugin" then
            out.plugin = v
          elseif v == "light" or v == "dark" then
            out.background = v
          end
        end
      end
    end
  end
  return out
end

function M.apply_theme(name)
  local disk_theme = M.read_disk_theme()
  local theme_name = name or M.get_hyprvibe_theme()
  M.active_theme = theme_name
  local overrides = {}
  if name == nil or (disk_theme and name == disk_theme) then
    overrides = M.read_colors_overrides()
  end
  local cs = overrides.colorscheme or M.theme_map[theme_name] or theme_name or "immortal"

  local function apply_monochrome_fallback()
    vim.g.colors_name = nil
    vim.o.background = "dark"
    if package.loaded["lazy"] then
      pcall(require("lazy").load, { plugins = { "black-metal" } })
    end
    local fb_ok = pcall(vim.cmd.colorscheme, "immortal")
    if not fb_ok then
      pcall(vim.cmd.colorscheme, "default")
    end
  end

  -- Ensure lazy plugin is loaded (its colorschemes.lua spec configures plugin opts once)
  local plugin_pkg = overrides.plugin or M.plugin_map[cs]
  if plugin_pkg and package.loaded["lazy"] then
    pcall(require("lazy").load, { plugins = { plugin_pkg } })
  end

  vim.g.colors_name = nil
  vim.o.background = overrides.background or (M.light_colorschemes[cs] and "light" or "dark")
  local ok = pcall(vim.cmd.colorscheme, cs)
  if not ok then
    apply_monochrome_fallback()
  end

  -- Live reload Lualine without wiping custom opts
  if package.loaded["lualine"] then
    pcall(function()
      require("lualine").refresh()
    end)
  end
end

return M

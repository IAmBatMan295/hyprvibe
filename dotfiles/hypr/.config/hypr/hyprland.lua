-- #######################################################################################
-- HYPRVIBE HYPRLAND LUA CONFIG
-- #######################################################################################

local home_dir = os.getenv("HOME") or ""
local function try_dofile(path)
  local fh = io.open(path, "r")
  if not fh then return false end
  fh:close()
  local ok, err = pcall(dofile, path)
  if not ok then
    io.stderr:write(path .. " error: " .. tostring(err) .. "\n")
  end
  return true
end

-- Single source of truth for per-machine monitor rules (~/.config/hyprvibe/monitors.lua)
-- with optional global scale override invoked declaratively by hypr-global.lua.
local function apply_monitors(scale_override)
  local orig_monitor = hl.monitor
  if type(scale_override) == "number" and scale_override > 0 then
    hl.monitor = function(opts)
      if type(opts) == "table" then
        opts.scale = scale_override
      end
      return orig_monitor(opts)
    end
  end
  if not try_dofile(home_dir .. "/.config/hyprvibe/monitors.lua") then
    package.loaded["config.monitors"] = nil
    if not try_dofile(home_dir .. "/.config/hypr/config/monitors.lua") and not pcall(require, "config.monitors") then
      hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1.0 })
    end
  end
  hl.monitor = orig_monitor
end

_G.hyprvibe_apply_monitor_scale = apply_monitors

package.loaded["config.autostart"] = nil
package.loaded["config.environment"] = nil
package.loaded["config.theme"] = nil
package.loaded["config.inputs"] = nil
package.loaded["config.rules"] = nil
package.loaded["config.binds"] = nil

apply_monitors(nil)
require("config.autostart")
require("config.environment")
require("config.theme")
require("config.inputs")
require("config.rules")
require("config.binds")

-- Load cursor env, per-theme Hyprland appearance overrides, and global hardware/input overrides.
try_dofile(home_dir .. "/.local/state/hyprvibe/current/hypr-cursor.lua")
try_dofile(home_dir .. "/.local/state/hyprvibe/current/hypr-theme.lua")
try_dofile(home_dir .. "/.config/hyprvibe/hypr-global.lua")

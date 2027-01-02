hl.config({
	general = {
		gaps_in = 3,
		gaps_out = 5,
		border_size = 2,
		col = {
			active_border = "rgba(4e4e4eff)",
			inactive_border = "rgba(1a1a1aff)",
		},
		resize_on_border = false,
		allow_tearing = true,
		layout = "dwindle",
	},
	decoration = {
		rounding = 0,
		rounding_power = 4.0,
		active_opacity = 1.0,
		inactive_opacity = 0.85,
		shadow = {
			enabled = true,
			range = 4,
			render_power = 3,
			color = "rgba(1a1a1aee)",
		},
		blur = {
			enabled = true,
			size = 6,
			passes = 2,
			vibrancy = 0.1696,
			ignore_opacity = true,
		},
	},
	animations = { enabled = true },
	dwindle = { preserve_split = true },
	master = { new_status = "master" },
	misc = {
		force_default_wallpaper = 0,
		disable_hyprland_logo = true,
		disable_splash_rendering = true,
		vrr = 2,
		key_press_enables_dpms = true,
		mouse_move_enables_dpms = true,
	},
	render = {
		direct_scanout = 2,
		cm_auto_hdr = 2,
	},
	xwayland = { force_zero_scaling = true },
})

-- Crisp 120Hz Curves (immediate frame-1 response, clean decisive settle, zero crawl tail)
hl.curve("ease_out_expo", { type = "bezier", points = { { 0.16, 1.0 }, { 0.30, 1.0 } } })
hl.curve("ease_out_slide", { type = "bezier", points = { { 0.22, 1.0 }, { 0.36, 1.0 } } })
hl.curve("ease_out_exit", { type = "bezier", points = { { 0.20, 0.9 }, { 0.35, 1.0 } } })

-- Fluid Snappy 120Hz Animation Tree (1 unit = 100ms; redundant child leaves inherit from parent)
hl.animation({ leaf = "global", enabled = true, speed = 2.0, bezier = "ease_out_expo" })
hl.animation({ leaf = "border", enabled = true, speed = 1.6, bezier = "ease_out_expo" })
hl.animation({ leaf = "windows", enabled = true, speed = 1.8, bezier = "ease_out_expo", style = "popin 88%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 1.3, bezier = "ease_out_exit", style = "popin 88%" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 2.0, bezier = "ease_out_slide", style = "slide" })
hl.animation({ leaf = "fade", enabled = true, speed = 1.6, bezier = "ease_out_expo" })
hl.animation({ leaf = "fadeOut", enabled = true, speed = 1.2, bezier = "ease_out_exit" })
hl.animation({ leaf = "layers", enabled = true, speed = 1.6, bezier = "ease_out_expo", style = "popin 90%" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 1.2, bezier = "ease_out_exit", style = "popin 90%" })
hl.animation({ leaf = "fadeLayersIn", enabled = true, speed = 1.4, bezier = "ease_out_expo" })
hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 1.1, bezier = "ease_out_exit" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 2.1, bezier = "ease_out_slide", style = "slide" })
hl.animation({ leaf = "zoomFactor", enabled = true, speed = 1.8, bezier = "ease_out_expo" })

-- Dynamic Theme Integration
local home = os.getenv("HOME") or ""
local state_theme = home .. "/.local/state/hyprvibe/current/hyprland.lua"
local f = io.open(state_theme, "r")

if not f then
	local function run_ok(cmd)
		local res = os.execute(cmd)
		return res == true or res == 0
	end

	-- Try resolving hyprvibe-theme binary via symlink or standard paths
	local repo_bin = ""
	local p = io.popen('readlink -f "$HOME/.config/hypr/config/theme.lua" 2>/dev/null', "r")
	if p then
		local real_path = p:read("*l") or ""
		p:close()
		if real_path ~= "" then
			repo_bin = real_path:gsub("/dotfiles/hypr/.config/hypr/config/theme%.lua$", "/bin/hyprvibe-theme")
		end
	end

	local candidates = {
		repo_bin,
		home .. "/hyprvibe/bin/hyprvibe-theme",
		home .. "/.local/bin/hyprvibe-theme",
		"hyprvibe-theme",
	}

	for _, bin in ipairs(candidates) do
		if bin and bin ~= "" then
			local check = (
				bin:sub(1, 1) == "/" and string.format("test -x %q", bin)
				or string.format("command -v %q >/dev/null 2>&1", bin)
			)
			if run_ok(check) then
				run_ok(string.format("%q set monochrome >/dev/null 2>&1", bin))
				break
			end
		end
	end
	f = io.open(state_theme, "r")
end

if f then
	f:close()
	dofile(state_theme)
end

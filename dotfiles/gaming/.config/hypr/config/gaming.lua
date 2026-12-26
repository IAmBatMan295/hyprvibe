-- Optional gaming window rules (stowed only in Full / Opinionated profile).
hl.window_rule({
	match = { class = "^(steam_app_.*|gamescope|wine.*|.*\\.exe)$" },
	-- Request async tearing (no VSync wait), direct-scanout eligibility, and idle inhibit during fullscreen gaming
	immediate = true,
	idle_inhibit = "fullscreen",
	no_blur = true,
	no_shadow = true,
	no_anim = true,
	rounding = 0,
	border_size = 0,
})

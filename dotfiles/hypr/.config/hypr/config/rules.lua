-- Layer Rules for Blur & Animations
hl.layer_rule({ match = { namespace = "hyprvibe-bar" }, blur = true, ignore_alpha = 0.5 })
hl.layer_rule({ match = { namespace = "notifications" }, blur = true, ignore_alpha = 0.5 })
hl.layer_rule({ match = { namespace = "hyprvibe-launcher" }, blur = true, ignore_alpha = 0.5 })
hl.layer_rule({ match = { namespace = "hyprvibe-settings" }, blur = true, ignore_alpha = 0.5 })
hl.layer_rule({ match = { namespace = "hyprvibe-polkit" }, blur = true, ignore_alpha = 0.5 })
hl.layer_rule({ match = { namespace = "hyprvibe-keyboard-panel.*" }, no_anim = true, blur = true, ignore_alpha = 0.5 })

hl.window_rule({
	match = { class = "^hyprvibe-helper$" },
	float = true,
	center = true,
})

hl.window_rule({
	match = { class = "^madsnake$" },
	fullscreen = true,
	no_anim = true,
})

hl.window_rule({
	match = { class = "^(steam_app_.*|gamescope|heroic|lutris|wine.*|.*\\.exe)$" },
	-- Request async tearing (no VSync wait) for lowest game latency when driver/display supports it
	immediate = true,
	no_blur = true,
	no_shadow = true,
	no_anim = true,
})

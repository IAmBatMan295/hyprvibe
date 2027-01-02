local function setup_if_installed(name, opts)
	local ok, mod = pcall(require, name)
	if ok and type(mod) == "table" and type(mod.setup) == "function" then
		mod:setup(opts)
	end
end

-- Crisp rectangular borders matching HyprVibe sharp geometry (Yazi 26.8.15+ `set` API)
setup_if_installed("full-border", {
	set = "plain",
})

-- GVFS device/MTP/network mount integration (boydaihungst/gvfs)
setup_if_installed("gvfs", {})

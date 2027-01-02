hl.on("hyprland.start", function()
	local home = os.getenv("HOME") or ""
	hl.exec_cmd(home .. "/.config/hypr/scripts/wallpaper-changer.sh &")
	hl.exec_cmd("quickshell &")
	hl.exec_cmd("hypridle &")
	hl.exec_cmd("dunst &")
	hl.exec_cmd("hyprsunset &")

	-- Clipboard Manager
	hl.exec_cmd("wl-paste --type text --watch cliphist store &")
	hl.exec_cmd("wl-paste --type image --watch cliphist store &")
	hl.exec_cmd("command -v wl-clip-persist >/dev/null 2>&1 && wl-clip-persist --clipboard regular &")
end)

-- Optional extra app window rules.

-- Keep MarkText (Electron/Flatpak) from triggering auto-HDR when fullscreen without affecting mpv or other HDR apps
hl.window_rule({
	name = "marktext-no-auto-hdr",
	match = { class = "^(marktext)$" },
	no_auto_hdr = true,
})

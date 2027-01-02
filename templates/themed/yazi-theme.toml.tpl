#:schema https://yazi-rs.github.io/schemas/theme.json

# HyprVibe Dynamic Yazi Theme Template
# Rendered to ~/.local/state/hyprvibe/current/yazi-theme.toml by hyprvibe-theme.
# Keeps overall background unset so foot translucency and blur remain intact.
# Follows Yazi / Catppuccin / Gruvbox conventions using only HyprVibe palette tokens.

[flavor]
dark  = ""
light = ""

[app]
overall = {}

[mgr]
cwd = { fg = "{{ title }}", bold = true }

# Find
find_keyword  = { fg = "{{ on_warning }}", bg = "{{ warning }}", bold = true }
find_position = { fg = "{{ bright_yellow }}", bg = "reset", bold = true, italic = true }

# Symlink
symlink_target = { fg = "{{ text_subtle }}", italic = true }

# Markers
marker_copied   = { fg = "{{ bright_green }}",  bg = "{{ bright_green }}" }
marker_cut      = { fg = "{{ bright_red }}",    bg = "{{ bright_red }}" }
marker_marked   = { fg = "{{ bright_cyan }}",   bg = "{{ bright_cyan }}" }
marker_selected = { fg = "{{ bright_yellow }}", bg = "{{ bright_yellow }}" }
marker_symbol   = "│"

# Counts
count_copied   = { fg = "{{ on_success }}", bg = "{{ success }}", bold = true }
count_cut      = { fg = "{{ on_error }}",   bg = "{{ error }}",   bold = true }
count_selected = { fg = "{{ on_warning }}", bg = "{{ warning }}", bold = true }

# Pane borders
border_symbol = "│"
border_style  = { fg = "{{ border }}" }

syntect_theme = ""

[tabs]
active   = { fg = "{{ on_accent }}", bg = "{{ accent }}", bold = true }
inactive = { fg = "{{ text_subtle }}", bg = "{{ surface_sunken }}" }

sep_inner = { open = " ", close = " " }
sep_outer = { open = " ", close = " " }

[mode]
normal_main = { fg = "{{ on_accent }}", bg = "{{ accent }}", bold = true }
normal_alt  = { fg = "{{ foreground }}", bg = "{{ surface_sunken }}" }

select_main = { fg = "{{ on_warning }}", bg = "{{ warning }}", bold = true }
select_alt  = { fg = "{{ warning }}", bg = "{{ surface_sunken }}" }

unset_main  = { fg = "{{ on_error }}", bg = "{{ error }}", bold = true }
unset_alt   = { fg = "{{ error }}", bg = "{{ surface_sunken }}" }

[indicator]
parent  = { fg = "{{ on_selection }}", bg = "{{ selection }}" }
current = { reversed = true, bold = true }
preview = { underline = true }
padding = { open = " ", close = " " }

[status]
overall   = {}
sep_left  = { open = " ", close = " " }
sep_right = { open = " ", close = " " }

perm_sep   = { fg = "{{ divider }}" }
perm_type  = { fg = "{{ title }}" }
perm_read  = { fg = "{{ bright_yellow }}" }
perm_write = { fg = "{{ bright_red }}" }
perm_exec  = { fg = "{{ bright_green }}" }

progress_label  = { fg = "{{ title }}", bold = true }
progress_normal = { fg = "{{ on_accent }}", bg = "{{ accent }}" }
progress_error  = { fg = "{{ on_error }}", bg = "{{ error }}", bold = true }

[which]
border          = { fg = "{{ border_focused }}" }
cols            = 3
mask            = {}
cand            = { fg = "{{ accent_alt }}", bold = true }
rest            = { fg = "{{ text_subtle }}" }
desc            = { fg = "{{ foreground }}" }
separator       = "  "
separator_style = { fg = "{{ text_disabled }}" }

[confirm]
border     = { fg = "{{ border_focused }}" }
title      = { fg = "{{ title }}", bold = true }
body       = { fg = "{{ foreground }}" }
list       = { fg = "{{ foreground }}" }
btn_yes    = { fg = "{{ on_accent }}", bg = "{{ accent }}", bold = true }
btn_no     = { fg = "{{ text_subtle }}", bg = "{{ surface_sunken }}" }
btn_labels = [ "  [Y]es  ", "  (N)o  " ]

[spot]
border   = { fg = "{{ border_focused }}" }
title    = { fg = "{{ title }}", bold = true }
tbl_col  = { fg = "{{ text_subtle }}", bold = true }
tbl_cell = { fg = "{{ on_selection }}", bg = "{{ selection }}", bold = true }

[notify]
title_info  = { fg = "{{ info }}",    bold = true }
title_warn  = { fg = "{{ warning }}", bold = true }
title_error = { fg = "{{ error }}",   bold = true }

icon_info  = ""
icon_warn  = ""
icon_error = ""

[pick]
border   = { fg = "{{ border_focused }}" }
active   = { fg = "{{ on_selection }}", bg = "{{ selection }}", bold = true }
inactive = { fg = "{{ foreground }}" }

[input]
border   = { fg = "{{ border_focused }}" }
title    = { fg = "{{ title }}", bold = true }
value    = { fg = "{{ foreground }}" }
selected = { fg = "{{ on_selection }}", bg = "{{ selection }}" }

[cmp]
border   = { fg = "{{ border_focused }}" }
active   = { fg = "{{ on_selection }}", bg = "{{ selection }}", bold = true }
inactive = { fg = "{{ foreground }}" }

icon_file    = ""
icon_folder  = ""
icon_command = ""

[tasks]
border  = { fg = "{{ border_focused }}" }
title   = { fg = "{{ title }}", bold = true }
hovered = { fg = "{{ on_selection }}", bg = "{{ selection }}", bold = true }

[help]
border  = { fg = "{{ border_focused }}" }
chord   = { fg = "{{ accent_alt }}", bold = true }
action  = { fg = "{{ foreground }}" }
hovered = { fg = "{{ on_selection }}", bg = "{{ selection }}", bold = true }

[filetype]
rules = [
	# Media
	{ mime = "**/image/*", fg = "{{ bright_cyan }}" },
	{ mime = "**/{audio,video}/*", fg = "{{ bright_magenta }}" },

	# Archives
	{ mime = "**/application/{zip,rar,7z*,tar,gzip,xz,zstd,bzip*,lzma,compress,archive,cpio,arj,xar,ms-cab*}", fg = "{{ bright_red }}" },

	# Documents
	{ mime = "**/application/{pdf,doc,rtf,msword,epub+zip,vnd.oasis.opendocument*,vnd.openxmlformats-officedocument*}", fg = "{{ bright_green }}" },

	# Code & scripts
	{ url = "*.{rs,c,cpp,cc,cxx,h,hpp,py,js,ts,jsx,tsx,go,lua,sh,zsh,bash,fish,sql,java,kt,zig,qml}", fg = "{{ bright_blue }}" },

	# Config, data & markup
	{ url = "*.{toml,yaml,yml,json,jsonc,ini,conf,cfg,xml,css,html,md,markdown,nix}", fg = "{{ bright_yellow }}" },

	# Special states
	{ mime = "vfs/{absent,stale}", fg = "{{ text_subtle }}" },
	{ url = "*",  is = "orphan", fg = "{{ error }}", italic = true },
	{ url = "*",  is = "exec",   fg = "{{ bright_green }}" },
	{ url = "*",  is = "dummy",  fg = "{{ error }}", italic = true },
	{ url = "*/", is = "dummy",  fg = "{{ error }}", italic = true },

	# Normal directories (foreground only) & fallback files (title)
	{ url = "*/", fg = "{{ foreground }}", bold = true },
	{ url = "*",  fg = "{{ title }}" },
]

[icon]
prepend_dirs = [
	{ name = ".config",     text = "", fg = "{{ bright_yellow }}" },
	{ name = ".git",        text = "", fg = "{{ bright_red }}" },
	{ name = ".github",     text = "", fg = "{{ title }}" },
	{ name = ".npm",        text = "", fg = "{{ bright_red }}" },
	{ name = "Desktop",     text = "", fg = "{{ bright_blue }}" },
	{ name = "Development", text = "", fg = "{{ bright_blue }}" },
	{ name = "Documents",   text = "", fg = "{{ bright_blue }}" },
	{ name = "Downloads",   text = "", fg = "{{ bright_cyan }}" },
	{ name = "Library",     text = "", fg = "{{ bright_magenta }}" },
	{ name = "Movies",      text = "", fg = "{{ bright_magenta }}" },
	{ name = "Music",       text = "", fg = "{{ bright_magenta }}" },
	{ name = "Pictures",    text = "", fg = "{{ bright_cyan }}" },
	{ name = "Public",      text = "", fg = "{{ bright_green }}" },
	{ name = "Templates",   text = "", fg = "{{ bright_yellow }}" },
	{ name = "Videos",      text = "", fg = "{{ bright_magenta }}" },
]

prepend_files = [
	{ name = ".gitignore",     text = "", fg = "{{ bright_red }}" },
	{ name = ".gitattributes", text = "", fg = "{{ bright_red }}" },
	{ name = ".gitconfig",     text = "", fg = "{{ bright_red }}" },
	{ name = ".zshrc",         text = "", fg = "{{ bright_green }}" },
	{ name = ".bashrc",        text = "", fg = "{{ bright_green }}" },
	{ name = ".profile",       text = "", fg = "{{ bright_green }}" },
	{ name = "Cargo.toml",     text = "", fg = "{{ bright_yellow }}" },
	{ name = "Cargo.lock",     text = "", fg = "{{ text_subtle }}" },
	{ name = "CMakeLists.txt", text = "", fg = "{{ bright_blue }}" },
	{ name = "Makefile",       text = "", fg = "{{ bright_yellow }}" },
	{ name = "README.md",      text = "", fg = "{{ bright_yellow }}" },
	{ name = "LICENSE",        text = "", fg = "{{ bright_yellow }}" },
]

prepend_exts = [
	# Code & scripts
	{ name = "rs",   text = "", fg = "{{ bright_yellow }}" },
	{ name = "c",    text = "", fg = "{{ bright_blue }}" },
	{ name = "cpp",  text = "", fg = "{{ bright_blue }}" },
	{ name = "h",    text = "", fg = "{{ bright_magenta }}" },
	{ name = "hpp",  text = "", fg = "{{ bright_magenta }}" },
	{ name = "py",   text = "", fg = "{{ bright_yellow }}" },
	{ name = "go",   text = "", fg = "{{ bright_cyan }}" },
	{ name = "lua",  text = "", fg = "{{ bright_blue }}" },
	{ name = "js",   text = "", fg = "{{ bright_yellow }}" },
	{ name = "ts",   text = "", fg = "{{ bright_blue }}" },
	{ name = "jsx",  text = "", fg = "{{ bright_cyan }}" },
	{ name = "tsx",  text = "", fg = "{{ bright_cyan }}" },
	{ name = "java", text = "", fg = "{{ bright_red }}" },
	{ name = "qml",  text = "", fg = "{{ bright_green }}" },
	{ name = "zig",  text = "", fg = "{{ bright_yellow }}" },
	{ name = "sql",  text = "", fg = "{{ bright_blue }}" },
	{ name = "sh",   text = "", fg = "{{ bright_green }}" },
	{ name = "zsh",  text = "", fg = "{{ bright_green }}" },
	{ name = "bash", text = "", fg = "{{ bright_green }}" },
	{ name = "fish", text = "", fg = "{{ bright_green }}" },

	# Config, data & markup
	{ name = "toml", text = "", fg = "{{ bright_yellow }}" },
	{ name = "yaml", text = "", fg = "{{ bright_yellow }}" },
	{ name = "yml",  text = "", fg = "{{ bright_yellow }}" },
	{ name = "json", text = "", fg = "{{ bright_yellow }}" },
	{ name = "ini",  text = "", fg = "{{ bright_yellow }}" },
	{ name = "conf", text = "", fg = "{{ bright_yellow }}" },
	{ name = "xml",  text = "󰗀", fg = "{{ bright_yellow }}" },
	{ name = "html", text = "", fg = "{{ bright_red }}" },
	{ name = "css",  text = "", fg = "{{ bright_cyan }}" },
	{ name = "md",   text = "", fg = "{{ bright_yellow }}" },
	{ name = "nix",  text = "", fg = "{{ bright_blue }}" },

	# Documents, logs & plain text
	{ name = "pdf",  text = "", fg = "{{ bright_green }}" },
	{ name = "doc",  text = "󰈬", fg = "{{ bright_green }}" },
	{ name = "docx", text = "󰈬", fg = "{{ bright_green }}" },
	{ name = "rtf",  text = "", fg = "{{ bright_green }}" },
	{ name = "epub", text = "", fg = "{{ bright_green }}" },
	{ name = "txt",  text = "", fg = "{{ title }}" },
	{ name = "log",  text = "", fg = "{{ text_subtle }}" },
	{ name = "lock", text = "", fg = "{{ text_subtle }}" },

	# Images
	{ name = "png",  text = "", fg = "{{ bright_cyan }}" },
	{ name = "jpg",  text = "", fg = "{{ bright_cyan }}" },
	{ name = "jpeg", text = "", fg = "{{ bright_cyan }}" },
	{ name = "webp", text = "", fg = "{{ bright_cyan }}" },
	{ name = "gif",  text = "", fg = "{{ bright_cyan }}" },
	{ name = "svg",  text = "󰜡", fg = "{{ bright_cyan }}" },
	{ name = "avif", text = "", fg = "{{ bright_cyan }}" },

	# Audio & video
	{ name = "mp3",  text = "", fg = "{{ bright_magenta }}" },
	{ name = "flac", text = "", fg = "{{ bright_magenta }}" },
	{ name = "wav",  text = "", fg = "{{ bright_magenta }}" },
	{ name = "ogg",  text = "", fg = "{{ bright_magenta }}" },
	{ name = "opus", text = "", fg = "{{ bright_magenta }}" },
	{ name = "m4a",  text = "", fg = "{{ bright_magenta }}" },
	{ name = "mp4",  text = "", fg = "{{ bright_magenta }}" },
	{ name = "mkv",  text = "", fg = "{{ bright_magenta }}" },
	{ name = "webm", text = "", fg = "{{ bright_magenta }}" },
	{ name = "mov",  text = "", fg = "{{ bright_magenta }}" },
	{ name = "avi",  text = "", fg = "{{ bright_magenta }}" },

	# Archives
	{ name = "zip", text = "", fg = "{{ bright_red }}" },
	{ name = "tar", text = "", fg = "{{ bright_red }}" },
	{ name = "gz",  text = "", fg = "{{ bright_red }}" },
	{ name = "xz",  text = "", fg = "{{ bright_red }}" },
	{ name = "zst", text = "", fg = "{{ bright_red }}" },
	{ name = "bz2", text = "", fg = "{{ bright_red }}" },
	{ name = "7z",  text = "", fg = "{{ bright_red }}" },
	{ name = "rar", text = "", fg = "{{ bright_red }}" },
]

prepend_conds = [
	{ if = "orphan", text = "", fg = "{{ bright_red }}" },
	{ if = "link",   text = "", fg = "{{ bright_cyan }}" },
	{ if = "block",  text = "", fg = "{{ bright_yellow }}" },
	{ if = "char",   text = "", fg = "{{ bright_yellow }}" },
	{ if = "fifo",   text = "", fg = "{{ bright_yellow }}" },
	{ if = "sock",   text = "", fg = "{{ bright_yellow }}" },
	{ if = "sticky", text = "", fg = "{{ bright_yellow }}" },
	{ if = "dummy",  text = "", fg = "{{ bright_red }}" },

	{ if = "dir & hovered", text = "" },
	{ if = "dir",           text = "", fg = "{{ text_subtle }}" },
	{ if = "exec",          text = "", fg = "{{ bright_green }}" },
	{ if = "!dir",          text = "", fg = "{{ title }}" },
]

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
cwd = { fg = "{{ light_foreground }}", bold = true }

# Find
find_keyword  = { fg = "{{ darker_background }}", bg = "{{ bright_yellow }}", bold = true }
find_position = { fg = "{{ bright_yellow }}", bg = "reset", bold = true, italic = true }

# Symlink
symlink_target = { fg = "{{ muted }}", italic = true }

# Markers
marker_copied   = { fg = "{{ bright_green }}",  bg = "{{ bright_green }}" }
marker_cut      = { fg = "{{ bright_red }}",    bg = "{{ bright_red }}" }
marker_marked   = { fg = "{{ bright_cyan }}",   bg = "{{ bright_cyan }}" }
marker_selected = { fg = "{{ bright_yellow }}", bg = "{{ bright_yellow }}" }
marker_symbol   = "│"

# Counts
count_copied   = { fg = "{{ darker_background }}", bg = "{{ bright_green }}",  bold = true }
count_cut      = { fg = "{{ darker_background }}", bg = "{{ bright_red }}",    bold = true }
count_selected = { fg = "{{ darker_background }}", bg = "{{ bright_yellow }}", bold = true }

# Pane borders
border_symbol = "│"
border_style  = { fg = "{{ lighter_background }}" }

syntect_theme = ""

[tabs]
active   = { fg = "{{ darker_background }}", bg = "{{ foreground }}", bold = true }
inactive = { fg = "{{ muted }}",             bg = "{{ darker_background }}" }

sep_inner = { open = " ", close = " " }
sep_outer = { open = " ", close = " " }

[mode]
normal_main = { fg = "{{ darker_background }}", bg = "{{ foreground }}", bold = true }
normal_alt  = { fg = "{{ foreground }}",        bg = "{{ dark_background }}" }

select_main = { fg = "{{ darker_background }}", bg = "{{ bright_yellow }}", bold = true }
select_alt  = { fg = "{{ bright_yellow }}",     bg = "{{ dark_background }}" }

unset_main  = { fg = "{{ darker_background }}", bg = "{{ bright_red }}", bold = true }
unset_alt   = { fg = "{{ bright_red }}",        bg = "{{ dark_background }}" }

[indicator]
parent  = { fg = "{{ foreground }}", bg = "{{ selection }}" }
current = { reversed = true, bold = true }
preview = { underline = true }
padding = { open = " ", close = " " }

[status]
overall   = {}
sep_left  = { open = " ", close = " " }
sep_right = { open = " ", close = " " }

perm_sep   = { fg = "{{ muted }}" }
perm_type  = { fg = "{{ light_foreground }}" }
perm_read  = { fg = "{{ bright_yellow }}" }
perm_write = { fg = "{{ bright_red }}" }
perm_exec  = { fg = "{{ bright_green }}" }

progress_label  = { fg = "{{ bright_foreground }}", bold = true }
progress_normal = { fg = "{{ darker_background }}", bg = "{{ foreground }}" }
progress_error  = { fg = "{{ darker_background }}", bg = "{{ bright_red }}", bold = true }

[which]
border          = { fg = "{{ accent }}" }
cols            = 3
mask            = {}
cand            = { fg = "{{ bright_yellow }}", bold = true }
rest            = { fg = "{{ muted }}" }
desc            = { fg = "{{ foreground }}" }
separator       = "  "
separator_style = { fg = "{{ muted }}" }

[confirm]
border     = { fg = "{{ accent }}" }
title      = { fg = "{{ light_foreground }}", bold = true }
body       = { fg = "{{ foreground }}" }
list       = { fg = "{{ foreground }}" }
btn_yes    = { fg = "{{ darker_background }}", bg = "{{ foreground }}", bold = true }
btn_no     = { fg = "{{ muted }}",             bg = "{{ dark_background }}" }
btn_labels = [ "  [Y]es  ", "  (N)o  " ]

[spot]
border   = { fg = "{{ accent }}" }
title    = { fg = "{{ light_foreground }}", bold = true }
tbl_col  = { fg = "{{ muted }}", bold = true }
tbl_cell = { fg = "{{ darker_background }}", bg = "{{ foreground }}", bold = true }

[notify]
title_info  = { fg = "{{ bright_green }}",  bold = true }
title_warn  = { fg = "{{ bright_yellow }}", bold = true }
title_error = { fg = "{{ bright_red }}",    bold = true }

icon_info  = ""
icon_warn  = ""
icon_error = ""

[pick]
border   = { fg = "{{ accent }}" }
active   = { fg = "{{ darker_background }}", bg = "{{ foreground }}", bold = true }
inactive = { fg = "{{ foreground }}" }

[input]
border   = { fg = "{{ accent }}" }
title    = { fg = "{{ light_foreground }}", bold = true }
value    = { fg = "{{ foreground }}" }
selected = { fg = "{{ darker_background }}", bg = "{{ foreground }}" }

[cmp]
border   = { fg = "{{ accent }}" }
active   = { fg = "{{ darker_background }}", bg = "{{ foreground }}", bold = true }
inactive = { fg = "{{ foreground }}" }

icon_file    = ""
icon_folder  = ""
icon_command = ""

[tasks]
border  = { fg = "{{ accent }}" }
title   = { fg = "{{ light_foreground }}", bold = true }
hovered = { fg = "{{ darker_background }}", bg = "{{ foreground }}", bold = true }

[help]
border  = { fg = "{{ accent }}" }
chord   = { fg = "{{ bright_yellow }}", bold = true }
action  = { fg = "{{ foreground }}" }
hovered = { fg = "{{ darker_background }}", bg = "{{ foreground }}", bold = true }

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
	{ mime = "vfs/{absent,stale}", fg = "{{ muted }}" },
	{ url = "*",  is = "orphan", fg = "{{ red }}", italic = true },
	{ url = "*",  is = "exec",   fg = "{{ bright_green }}" },
	{ url = "*",  is = "dummy",  fg = "{{ red }}", italic = true },
	{ url = "*/", is = "dummy",  fg = "{{ red }}", italic = true },

	# Normal directories (foreground only) & fallback files (bright_foreground)
	{ url = "*/", fg = "{{ foreground }}", bold = true },
	{ url = "*",  fg = "{{ bright_foreground }}" },
]

[icon]
prepend_dirs = [
	{ name = ".config",     text = "", fg = "{{ bright_yellow }}" },
	{ name = ".git",        text = "", fg = "{{ bright_red }}" },
	{ name = ".github",     text = "", fg = "{{ bright_foreground }}" },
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
	{ name = "Cargo.lock",     text = "", fg = "{{ muted }}" },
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
	{ name = "txt",  text = "", fg = "{{ bright_foreground }}" },
	{ name = "log",  text = "", fg = "{{ muted }}" },
	{ name = "lock", text = "", fg = "{{ muted }}" },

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
	{ if = "dir",           text = "", fg = "{{ muted }}" },
	{ if = "exec",          text = "", fg = "{{ bright_green }}" },
	{ if = "!dir",          text = "", fg = "{{ bright_foreground }}" },
]

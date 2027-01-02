# HyprVibe Quickshell surfaces.
# Colors derive from colors.toml.

[bar]
background       = "{{ surface }}"
background-alpha = 1.0
text             = "{{ foreground }}"
active           = "{{ error }}"
scale-with-font  = true
size-horizontal  = 26
size-vertical    = 28
icon-slot        = 24
icon-canvas      = 18
icon-font        = 13

[hyprland]
active-border            = "{{ border_focused }}"
active-border-foreground = "{{ title }}"

[controls]
normal-color        = "{{ foreground }}"
normal-fill-alpha   = 0.04
normal-border       = "{{ foreground }}"
normal-border-width = 1
normal-border-alpha = 0.4

hover-cursor-color        = "{{ foreground }}"
hover-cursor-fill-alpha   = 0.08
hover-cursor-border       = "{{ foreground }}"
hover-cursor-border-width = 1
hover-cursor-border-alpha = 0.25

focus-color        = "{{ foreground }}"
focus-fill-alpha   = 0.08
focus-border       = "{{ foreground }}"
focus-border-width = 1
focus-border-alpha = 0.25

selected-color        = "{{ foreground }}"
selected-fill-alpha   = 0.18
selected-border       = "{{ foreground }}"
selected-border-width = 0
selected-border-alpha = 1.0

pressed-fill-alpha   = 0.22
selection-fill-alpha = 0.35

[spacing]
scale = 1.0
scale-with-font = true

[font]
family = "{{ font_body }}"
heading-family = "{{ font_heading }}"
body-family = "{{ font_body }}"
mono-family = "{{ font_mono }}"
clock-family = "{{ font_clock }}"
heading-size = {{ font_heading_size }}
body-size = {{ font_body_size }}
mono-size = {{ font_mono_size }}
clock-size = {{ font_clock_size }}

[popups]
background       = "{{ surface }}"
background-alpha = 1.0
text             = "{{ foreground }}"
border           = "{{ border_focused }}"
border-alpha     = 1.0

[tooltip]
background       = "{{ surface }}"
background-alpha = 0.97
text             = "{{ foreground }}"
border           = "{{ border }}"
border-alpha     = 1.0

[notifications]
background       = "{{ surface }}"
background-alpha = 1.0
text             = "{{ foreground }}"
border           = "{{ border_focused }}"
border-alpha     = 1.0
countdown        = "{{ accent }}"

[menu]
background                = "{{ surface }}"
background-alpha          = 1.0
text                      = "{{ foreground }}"
border                    = "{{ border }}"
border-alpha              = 1.0
scrim                     = "{{ surface_sunken }}"
scrim-alpha               = 0.5
selected-background       = "{{ foreground }}"
selected-background-alpha = 0.08
selected-text             = "{{ accent }}"
selected-border           = "{{ border_focused }}"
selected-border-alpha     = 0.25

[polkit]
background       = "{{ surface }}"
background-alpha = 0.85
text             = "{{ foreground }}"
text-error       = "{{ error }}"
border           = "{{ border_focused }}"
border-error     = "{{ error }}"
border-alpha     = 1.0
scrim            = "{{ surface_sunken }}"
scrim-alpha      = 0.5
accent           = "{{ accent }}"

[lock]
background       = "{{ surface }}"
background-alpha = 0.8
text             = "{{ foreground }}"
placeholder      = "{{ text_disabled }}"
text-error       = "{{ error }}"
border           = "{{ border }}"
border-active    = "{{ border_focused }}"
border-error     = "{{ error }}"
border-alpha     = 1.0
selection        = "{{ accent }}"
selection-alpha  = 0.45

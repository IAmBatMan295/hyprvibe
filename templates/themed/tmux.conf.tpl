# HyprVibe Dynamic Theme for tmux
# Status bar general
set -g status on
set -g status-interval 5
set -g status-justify absolute-centre
set -g status-position top

# Colors
set -g status-style "bg={{ surface_sunken }},fg={{ text_subtle }}"

# Left side: Session name
set -g status-left-length 40
set -g status-left "#[fg={{ on_accent }},bg={{ accent }},bold] #S "

# Right side: Spacer to balance left side for proper centering
set -g status-right-length 40
set -g status-right ""

# Window list (center)
set -g window-status-separator ""

# Inactive windows (blend with status bar)
set -g window-status-format "#[fg={{ text_subtle }},bg={{ surface_sunken }}] #I:#W "

# Active/current window
set -g window-status-current-style none
set -g window-status-current-format "#[fg={{ on_accent }},bg={{ accent }},bold] #I:#W#{?window_zoomed_flag, Z,} "

# Pane borders
set -g pane-border-style "fg={{ border }}"
set -g pane-active-border-style "fg={{ border_focused }}"

# Message styling
set -g message-style "bg={{ selection }},fg={{ on_selection }}"
set -g message-command-style "bg={{ selection }},fg={{ on_selection }}"

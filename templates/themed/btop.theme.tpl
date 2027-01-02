# HyprVibe dynamic btop theme template
# Main background, empty for terminal default, need to be empty if you want transparent background
theme[main_bg]="{{ surface }}"

# Main text color
theme[main_fg]="{{ foreground }}"

# Title color for boxes
theme[title]="{{ title }}"

# Highlight color for keyboard shortcuts
theme[hi_fg]="{{ accent_alt }}"

# Background color of selected items
theme[selected_bg]="{{ selection }}"

# Foreground color of selected items
theme[selected_fg]="{{ on_selection }}"

# Color of inactive/disabled text
theme[inactive_fg]="{{ text_disabled }}"

# Color of text appearing on top of graphs, i.e uptime and current network graph scaling
theme[graph_text]="{{ foreground }}"

# Misc colors for processes box including mini cpu graphs, details memory graph and details status text
theme[proc_misc]="{{ info }}"

# Cpu box outline color
theme[cpu_box]="{{ border }}"

# Memory/disks box outline color
theme[mem_box]="{{ border }}"

# Net up/down box outline color
theme[net_box]="{{ border }}"

# Processes box outline color
theme[proc_box]="{{ border }}"

# Box divider line and small boxes line color
theme[div_line]="{{ divider }}"

# Temperature graph colors
theme[temp_start]="{{ success }}"
theme[temp_mid]="{{ warning }}"
theme[temp_end]="{{ error }}"

# CPU graph colors
theme[cpu_start]="{{ success }}"
theme[cpu_mid]="{{ warning }}"
theme[cpu_end]="{{ error }}"

# Mem/Disk free meter
theme[free_start]="{{ error }}"
theme[free_mid]="{{ warning }}"
theme[free_end]="{{ success }}"

# Mem/Disk cached meter
theme[cached_start]="{{ blue }}"
theme[cached_mid]="{{ info }}"
theme[cached_end]="{{ success }}"

# Mem/Disk available meter
theme[available_start]="{{ success }}"
theme[available_mid]="{{ warning }}"
theme[available_end]="{{ error }}"

# Mem/Disk used meter
theme[used_start]="{{ success }}"
theme[used_mid]="{{ warning }}"
theme[used_end]="{{ error }}"

# Download graph colors
theme[download_start]="{{ info }}"
theme[download_mid]="{{ blue }}"
theme[download_end]="{{ magenta }}"

# Upload graph colors
theme[upload_start]="{{ warning }}"
theme[upload_mid]="{{ orange }}"
theme[upload_end]="{{ error }}"

# Process box color gradient for threads, mem and cpu usage
theme[process_start]="{{ success }}"
theme[process_mid]="{{ warning }}"
theme[process_end]="{{ error }}"

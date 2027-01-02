# Dynamic Theme Import for Dunst
[global]
    frame_color = "{{ border_focused }}"
    separator_color = "{{ divider }}"
    highlight = "{{ accent }}"

[urgency_low]
    background = "{{ surface }}d9"
    foreground = "{{ foreground }}"
    frame_color = "{{ border }}"
    highlight = "{{ text_subtle }}"

[urgency_normal]
    background = "{{ surface }}d9"
    foreground = "{{ foreground }}"
    frame_color = "{{ border_focused }}"
    highlight = "{{ accent }}"

[urgency_critical]
    background = "{{ surface }}d9"
    foreground = "{{ foreground }}"
    frame_color = "{{ error }}"
    highlight = "{{ error }}"

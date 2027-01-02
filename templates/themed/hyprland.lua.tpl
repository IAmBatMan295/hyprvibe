local active_border_color = "rgba({{ border_focused_strip }}ff)"
local inactive_border_color = "rgba({{ border_strip }}ff)"

hl.config({
  general = {
    col = {
      active_border = active_border_color,
      inactive_border = inactive_border_color,
    },
  },
})

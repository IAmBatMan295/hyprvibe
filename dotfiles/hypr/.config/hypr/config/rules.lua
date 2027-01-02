-- Layer Rules for Blur & Animations (opaque screensaver and invisible dismiss catchers stay unblurred)
hl.layer_rule({ match = { namespace = "hyprvibe-bar" }, blur = true, ignore_alpha = 0.5 })
hl.layer_rule({ match = { namespace = "notifications" }, blur = true, ignore_alpha = 0.5 })
hl.layer_rule({ match = { namespace = "hyprvibe-launcher" }, no_anim = true, blur = true, ignore_alpha = 0.5 })
hl.layer_rule({ match = { namespace = "hyprvibe-polkit" }, no_anim = true, blur = true, ignore_alpha = 0.5 })
hl.layer_rule({ match = { namespace = "hyprvibe-screensaver" }, no_anim = true })
hl.layer_rule({ match = { namespace = "hyprvibe-keyboard-panel" }, no_anim = true, blur = true, ignore_alpha = 0.5 })
hl.layer_rule({ match = { namespace = "hyprvibe-keyboard-panel-dismiss" }, no_anim = true })

-- Load optional window rule modules when present
package.loaded["config.gaming"] = nil
pcall(require, "config.gaming")
package.loaded["config.extras"] = nil
pcall(require, "config.extras")

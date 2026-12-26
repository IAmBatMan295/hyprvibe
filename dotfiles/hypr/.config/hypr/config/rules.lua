-- Layer Rules for Blur & Animations (no blur on panel/polkit/settings cards for crisp Split Ledger surfaces)
hl.layer_rule({ match = { namespace = "hyprvibe-bar" }, blur = true, ignore_alpha = 0.5 })
hl.layer_rule({ match = { namespace = "notifications" }, blur = true, ignore_alpha = 0.5 })
hl.layer_rule({ match = { namespace = "hyprvibe-launcher" }, no_anim = true, blur = true, ignore_alpha = 0.5 })
hl.layer_rule({ match = { namespace = "hyprvibe-settings" }, no_anim = true })
hl.layer_rule({ match = { namespace = "hyprvibe-polkit" }, no_anim = true })
hl.layer_rule({ match = { namespace = "hyprvibe-screensaver" }, no_anim = true })
hl.layer_rule({ match = { namespace = "hyprvibe-keyboard-panel.*" }, no_anim = true })

-- Load optional gaming window rules when stowed (Full / Opinionated profile)
package.loaded["config.gaming"] = nil
pcall(require, "config.gaming")

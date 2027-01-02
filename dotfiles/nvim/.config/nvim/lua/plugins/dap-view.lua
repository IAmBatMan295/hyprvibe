-- Single-window DAP UI (nvim-dap-view) replacing LazyVim's default nvim-dap-ui.
return {
  {
    "mfussenegger/nvim-dap",
    dependencies = {
      "igorlfs/nvim-dap-view",
    },
  },

  {
    "igorlfs/nvim-dap-view",
    version = "1.*",
    cmd = { "DapViewOpen", "DapViewClose", "DapViewToggle", "DapViewHover", "DapViewWatch" },
    keys = {
      { "<leader>du", "<cmd>DapViewToggle<cr>", desc = "Dap View" },
      { "<leader>de", function() require("dap-view").hover() end, desc = "Eval / Hover" },
      {
        "<leader>de",
        function()
          require("dap-view").hover(require("dap-view.util.exprs").get_trimmed_selection())
        end,
        desc = "Eval / Hover",
        mode = "x",
      },
    },
    opts = {
      auto_toggle = true,
      windows = {
        position = "right",
        size = 0.38,
        terminal = {
          position = "above",
          size = 0.5,
        },
      },
      winbar = {
        default_section = "scopes",
        controls = {
          enabled = true,
        },
      },
      -- Keep LazyVim's nvim-dap-virtual-text as the single inline source.
      virtual_text = {
        enabled = false,
      },
    },
  },

  {
    "rcarriga/nvim-dap-ui",
    enabled = false,
  },
}

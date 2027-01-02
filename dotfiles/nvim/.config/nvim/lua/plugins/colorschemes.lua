-- HyprVibe Neovim colorschemes (lazy-loaded; activated on demand by config/theme.lua)
return {
  {
    "ficcdaf/ashen.nvim",
    name = "ashen",
    lazy = true,
    priority = 1000,
    opts = {},
  },
  {
    "metalelf0/black-metal-theme-neovim",
    name = "black-metal",
    lazy = true,
    priority = 1000,
    opts = {
      theme = "immortal",
      variant = "dark",
      transparent = false,
      alt_bg = false,
      term_colors = true,
      diagnostics = {
        darker = true,
        undercurl = true,
        background = true,
      },
      plugin = {
        lualine = {
          bold = true,
          plain = false,
        },
      },
    },
    config = function(_, opts)
      require("black-metal").setup(opts)
    end,
  },
  {
    "catppuccin/nvim",
    name = "catppuccin",
    lazy = true,
    priority = 1000,
    opts = {
      flavour = "mocha",
      transparent_background = false,
      integrations = {
        blink_cmp = true,
        bufferline = true,
        cmp = true,
        flash = true,
        gitsigns = true,
        lualine = {},
        mason = true,
        mini = true,
        noice = true,
        notify = true,
        snacks = true,
        treesitter = true,
        which_key = true,
      },
    },
  },
  {
    "sainnhe/everforest",
    lazy = true,
    priority = 1000,
    init = function()
      vim.g.everforest_background = "hard"
      vim.g.everforest_transparent_background = 0
      vim.g.everforest_enable_italic = true
      vim.g.everforest_better_performance = 1
    end,
  },
  {
    "ellisonleao/gruvbox.nvim",
    name = "gruvbox",
    lazy = true,
    priority = 1000,
    opts = {
      terminal_colors = true,
      undercurl = true,
      underline = true,
      bold = true,
      italic = {
        strings = true,
        emphasis = true,
        comments = true,
        operators = false,
        folds = true,
      },
      strikethrough = true,
      invert_selection = false,
      invert_signs = false,
      invert_tabline = false,
      inverse = true,
      contrast = "hard",
      palette_overrides = {},
      overrides = {},
      dim_inactive = false,
      transparent_mode = false,
    },
    config = function(_, opts)
      vim.o.background = "dark"
      require("gruvbox").setup(opts)
    end,
  },
  {
    "kepano/flexoki-neovim",
    name = "flexoki",
    lazy = true,
    priority = 1000,
  },
}

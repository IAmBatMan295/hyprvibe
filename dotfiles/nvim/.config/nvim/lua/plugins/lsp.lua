-- Consolidated LSP, signature/hover, inlay-hint, and Rust/Clangd overrides
return {
  {
    "neovim/nvim-lspconfig",
    opts = function(_, opts)
      opts.servers = opts.servers or {}
      -- Use system /usr/bin/clangd instead of downloading a duplicate Mason binary
      opts.servers.clangd = vim.tbl_deep_extend("force", opts.servers.clangd or {}, { mason = false })
      -- Disable inlay hints by default (same as <leader>uh toggle)
      opts.inlay_hints = vim.tbl_deep_extend("force", opts.inlay_hints or {}, { enabled = false })
      -- Live diagnostics in Insert mode
      opts.diagnostics = vim.tbl_deep_extend("force", opts.diagnostics or {}, { update_in_insert = true })
      -- Disable LSP signature help globally
      vim.lsp.handlers["textDocument/signatureHelp"] = function() end
    end,
  },
  {
    "folke/noice.nvim",
    optional = true,
    opts = {
      lsp = {
        signature = { enabled = false },
        hover = { enabled = false },
      },
    },
  },
  {
    "mrcjkb/rustaceanvim",
    opts = {
      server = {
        default_settings = {
          ["rust-analyzer"] = {
            check = { command = "clippy" },
          },
        },
      },
    },
  },
}

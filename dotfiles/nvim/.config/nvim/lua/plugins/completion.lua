-- Keep LSP/buffer/path popup completion, without inline ghost text or snippet spam
return {
  {
    "rafamadriz/friendly-snippets",
    enabled = false,
  },
  {
    "saghen/blink.cmp",
    opts = function(_, opts)
      opts.completion = opts.completion or {}
      opts.completion.ghost_text = { enabled = false }
      opts.completion.documentation = { auto_show = false }

      opts.sources = opts.sources or {}
      if opts.sources.default then
        opts.sources.default = vim.tbl_filter(function(source)
          return source ~= "snippets"
        end, opts.sources.default)
      end
    end,
  },
}

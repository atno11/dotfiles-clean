local gh = require 'plugins.github'

do
  -- [[ Formatting ]]
  vim.pack.add { gh 'stevearc/conform.nvim' }
  require('conform').setup {
    notify_on_error = false,
    format_on_save = function(bufnr)
      if vim.b[bufnr].hybrid_autosave_writing then
        return nil
      end

      -- You can specify filetypes to autoformat on save here:
      local enabled_filetypes = {
        cs = true,
        go = true,
        json = true,
        jsonc = true,
        javascript = true,
        javascriptreact = true,
        typescript = true,
        typescriptreact = true,
        vue = true,
        html = true,
        css = true,
        scss = true,
        -- lua = true,
        -- python = true,
      }

      if enabled_filetypes[vim.bo[bufnr].filetype] then
        return { timeout_ms = 3000 }
      else
        return nil
      end
    end,
    default_format_opts = {
      lsp_format = 'fallback', -- Use external formatters if configured below, otherwise use LSP formatting. Set to `false` to disable LSP formatting entirely.
    },
    -- You can also specify external formatters in here.
    formatters_by_ft = {
      cs = { 'csharpier' },
      go = { 'gofmt' },
      lua = { 'stylua' },
      json = { 'prettier' },
      jsonc = { 'prettier' },
      javascript = { 'prettier' },
      javascriptreact = { 'prettier' },
      typescript = { 'prettier' },
      typescriptreact = { 'prettier' },
      vue = { 'prettier' },
      html = { 'prettier' },
      css = { 'prettier' },
      scss = { 'prettier' },
      -- rust = { 'rustfmt' },
      -- Conform can also run multiple formatters sequentially
      -- python = { "isort", "black" },
      --
      -- You can use 'stop_after_first' to run the first available formatter from the list
      -- javascript = { "prettierd", "prettier", stop_after_first = true },
    },
  }

  vim.keymap.set({ 'n', 'v' }, '<leader>f', function() require('conform').format { async = true } end, { desc = '[F]ormat buffer' })
end

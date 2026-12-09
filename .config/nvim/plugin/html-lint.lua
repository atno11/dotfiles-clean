-- HTML, CSS, SCSS and Markdown linting.
-- Loaded automatically by Neovim.

local gh = require 'plugins.github'

vim.pack.add { gh 'mfussenegger/nvim-lint' }

local lint = require 'lint'

local stylelint = lint.linters.stylelint

stylelint.args = vim.list_extend(stylelint.args, {
  '--config',
  vim.fn.stdpath('config') .. '/stylelint/stylelint.config.mjs',
})

lint.linters_by_ft.html = { 'htmlhint' }
lint.linters_by_ft.css = { 'stylelint' }
lint.linters_by_ft.scss = { 'stylelint' }
lint.linters_by_ft.markdown = { 'markdownlint' }

local group = vim.api.nvim_create_augroup('nvim-lint', { clear = true })

vim.api.nvim_create_autocmd({ 'FileType', 'BufEnter', 'BufWritePost', 'InsertLeave' }, {
  group = group,
  callback = function(event)
    if not vim.bo[event.buf].modifiable then return end

    local filetype = vim.bo[event.buf].filetype
    if not lint.linters_by_ft[filetype] then return end

    lint.try_lint()
  end,
})

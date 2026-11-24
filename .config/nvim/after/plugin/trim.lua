-- ============================================================
-- TRIM.NVIM - WHITESPACE CLEANUP
-- ============================================================
-- Automatically removes unnecessary whitespace and blank
-- lines at the beginning and end of files on save.
--
-- Commands:
--   :Trim       - Clean the current buffer manually
--   :TrimToggle - Toggle automatic cleanup
--
-- Markdown is excluded to preserve intentional line breaks.
-- ============================================================

vim.pack.add({
  'https://github.com/cappyzawa/trim.nvim',
})

-- Keep Trim/TrimToggle and manual writes intact. Its BufWritePre callback
-- calls this function, so the buffer-local autosave guard skips only cleanup.
local trimmer = require('trim.trimmer')
local trim = trimmer.trim
trimmer.trim = function(...)
  if vim.b.hybrid_autosave_writing then
    return
  end
  return trim(...)
end

require('trim').setup({
  trim_on_write = true,

  -- Remove trailing whitespace from every line.
  trim_trailing = true,
  trim_current_line = true,

  -- Remove unnecessary blank lines at file boundaries.
  trim_first_line = true,
  trim_last_line = true,

  -- Preserve intentional spacing in Markdown.
  ft_blocklist = {
    'markdown',
  },

  -- Do not collapse blank lines inside code.
  patterns = {},

  highlight = false,
  notifications = true,
})

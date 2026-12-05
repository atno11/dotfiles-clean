-- HTML linting with HTMLHint.
-- Loaded after the central nvim-lint configuration.

local lint = require 'lint'

lint.linters_by_ft.html = { 'htmlhint' }

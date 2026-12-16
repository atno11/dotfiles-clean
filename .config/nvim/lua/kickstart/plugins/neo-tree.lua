-- Neo-tree is a Neovim plugin to browse the file system
-- https://github.com/nvim-neo-tree/neo-tree.nvim

vim.pack.add {
  { src = 'https://github.com/nvim-neo-tree/neo-tree.nvim', version = vim.version.range '*' },
  'https://github.com/nvim-lua/plenary.nvim',
  'https://github.com/MunifTanjim/nui.nvim',
}

vim.keymap.set('n', '\\', '<Cmd>Neotree reveal<CR>', {
  desc = 'NeoTree reveal',
  silent = true,
})

-- Use a floating preview only when the editor has enough room for two panes.
-- On narrow/short terminals, preview in the existing editing window instead.
local function get_preview_config()
  return {
    use_float = false,
    use_snacks_image = false,
    use_image_nvim = false,
  }
end

-- Start a floating preview on the first navigation movement.
-- Neo-tree updates the active preview on subsequent movements.
local function move_with_preview(key)
  return function(state)
    vim.cmd.normal { key, bang = true }

    local preview = require('neo-tree.sources.common.preview')

    if preview.is_active() then
      return
    end

    local node = state.tree:get_node()

    if not node or node.type ~= 'file' then
      return
    end

    state.config = get_preview_config()
    state.commands.toggle_preview(state)
  end
end

-- Expand a closed directory without toggling an already expanded one.
local function expand_closed_directory(state)
  local node = state.tree:get_node()

  if node and node.type == 'directory' and not node:is_expanded() then
    state.commands.open(state)
  end
end

-- Create a file and focus it as soon as the filesystem tree has refreshed.
local function add_file_with_preview(state)
  require('neo-tree.sources.common.commands').add(state, function(destination)
    local stat = vim.uv.fs_stat(destination)

    if not stat or stat.type ~= 'file' then
      require('neo-tree.sources.filesystem').show_new_children(state, destination)
      return
    end

    require('neo-tree.sources.filesystem').navigate(state, nil, destination, function()
      local node = state.tree:get_node(destination)

      if node then
        require('neo-tree.ui.renderer').focus_node(state, destination)
        state.config = get_preview_config()
        require('neo-tree.sources.common.preview').show(state)
      end
    end, false)
  end)
end

require('neo-tree').setup {
  filesystem = {
    window = {
      mappings = {
        ['\\'] = 'close_window',

        ['d'] = 'add_directory',
        ['f'] = add_file_with_preview,
        ['D'] = 'delete',

        -- Automatic preview with Vim navigation keys.
        ['j'] = move_with_preview('j'),
        ['k'] = move_with_preview('k'),

        -- Automatic preview with arrow keys.
        ['<Down>'] = move_with_preview('j'),
        ['<Up>'] = move_with_preview('k'),
        ['<Right>'] = expand_closed_directory,
        ['<Left>'] = 'close_node',

        ['<CR>'] = 'open',

        ['P'] = function(state)
          state.config = get_preview_config()
          state.commands.toggle_preview(state)
        end,

        -- Rename and keep focus on the renamed node.
        ['r'] = function(state)
          require('neo-tree.sources.common.commands').rename(state, function(_, destination)
            require('neo-tree.sources.filesystem')._navigate_internal(
              state,
              nil,
              destination,
              nil,
              false
            )
          end)
        end,

        ['m'] = 'move',
      },
    },
  },

  event_handlers = {
    {
      event = 'file_opened',
      handler = function()
        require('neo-tree.command').execute {
          action = 'close',
          source = 'filesystem',
        }
      end,
    },
  },
}

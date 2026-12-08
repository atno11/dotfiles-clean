-- ============================================================
-- TYPESCRIPT AND JAVASCRIPT DEVELOPMENT
-- Neovim 0.11+ / Mason
-- ============================================================

-- ============================================================
-- 1. LANGUAGE SERVER
-- ============================================================

-- Uses the ts_ls configuration provided by nvim-lspconfig.
-- Supports JavaScript, JSX, TypeScript and TSX.
vim.lsp.enable('ts_ls')

-- ============================================================
-- 2. MASON TOOLCHAIN
-- ============================================================

local registry = require('mason-registry')
local package_name = 'typescript-language-server'

registry.refresh(function()
  if not registry.has_package(package_name) then
    vim.schedule(function()
      vim.notify(
        'TypeScript: Mason package not found: ' .. package_name,
        vim.log.levels.ERROR
      )
    end)
    return
  end

  local package = registry.get_package(package_name)

  if package:is_installed() or package:is_installing() then
    return
  end

  local ok, err = pcall(function()
    package:install({}, function(success, result)
      if not success then
        vim.schedule(function()
          vim.notify(
            'TypeScript: installation failed: '
              .. vim.inspect(result),
            vim.log.levels.ERROR
          )
        end)
      end
    end)
  end)

  if not ok then
    vim.schedule(function()
      vim.notify(
        'TypeScript: unable to start installation: '
          .. tostring(err),
        vim.log.levels.ERROR
      )
    end)
  end
end)

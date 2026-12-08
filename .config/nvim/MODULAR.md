# Mapa da configuração

`init.lua` carrega os módulos em ordem explícita. Edite:

- `lua/config/options.lua`: opções e líderes.
- `lua/config/diagnostics.lua`: configuração inicial dos diagnósticos.
- `lua/config/keymaps.lua`: atalhos gerais e estilo VS Code.
- `lua/config/autocmds.lua`: destaque ao copiar e criação de diretórios ao salvar.
- `lua/config/autosave.lua`: salvamento automático após 30 segundos sem edição em modo Normal.
- `lua/plugins/manager.lua`: hooks de instalação/atualização do `vim.pack`.
- `lua/plugins/ui.lua`: interface, Gitsigns, Which-key, mini.nvim e indentação. Carrega `plugins.theme` na posição original.
- `lua/plugins/theme.lua`: Catppuccin Mocha.
- `lua/plugins/telescope.lua`: busca, atalhos e mapeamentos de `LspAttach`.
- `lua/plugins/lsp.lua`: Mason, servidores e mapeamentos de `LspAttach`.
- `lua/plugins/formatting.lua`: Conform e seus formatos gerais.
- `lua/plugins/completion.lua`: LuaSnip, Blink e autopairs.
- `lua/plugins/treesitter.lua`: instalação e ativação de parsers.
- `lua/plugins/github.lua`: auxiliar de URL compartilhado pelos módulos de plugins.
- `lua/config/call-info.lua`: Signature Help persistente, documentação da assinatura e destaque do parâmetro ativo.

`lua/kickstart/plugins/neo-tree.lua` continua carregado explicitamente após Treesitter, seguido por `config.call-info`. O arquivo `plugin/html-lint.lua` e os arquivos em `after/plugin/` são carregados automaticamente pelo runtime do Neovim, portanto não devem receber um `require()` adicional. Entre eles estão lint de HTML/Markdown, navegação por setas, Ctrl+Backspace, apresentação de diagnósticos, TypeScript, Go, Prettier e Trim. Os exemplos em `lua/kickstart/plugins/` e o carregador `lua/custom/plugins/init.lua` continuam inativos.

A ordem do `init.lua` é: opções; diagnósticos; atalhos; autocomandos; autosave; hook `PackChanged`; plugins de UI e tema; Telescope; LSP/Mason (`pack.add`, `setup`, `lsp.config`, `lsp.enable`); Conform; LuaSnip/Blink; Treesitter; Neo-tree; Call Info. Os arquivos de `plugin/` e `after/plugin/` são carregados pelo runtime. TypeScript e Go estendem Conform depois de seu `setup`, e a apresentação em `after/plugin/diagnostic-display.lua` sobrepõe apenas as opções de exibição dos diagnósticos.

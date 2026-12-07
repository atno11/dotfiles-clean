-- Persistent function call information.
-- Language-independent core using Tree-sitter and LSP.

local M = {}

local CALL_NODES = {
  call_expression = true,
  function_call = true,
  method_invocation = true,
  invocation_expression = true,
}

local ARGUMENT_NODES = {
  arguments = true,
  argument_list = true,
}

local highlight_ns = vim.api.nvim_create_namespace('call-info')

local current = {
  buf = nil,
  win = nil,
  token = 0,
  client_id = nil,
  request_id = nil,
}

local function cancel_request()
  if current.client_id and current.request_id then
    local client = vim.lsp.get_client_by_id(current.client_id)

    if client then
      client:cancel_request(current.request_id)
    end
  end

  current.client_id = nil
  current.request_id = nil
end

local function close_window()
  cancel_request()

  if current.win and vim.api.nvim_win_is_valid(current.win) then
    vim.api.nvim_win_close(current.win, true)
  end

  current.win = nil
  current.buf = nil
end

local function get_call_node(bufnr, position)
  local node = vim.treesitter.get_node({
    bufnr = bufnr,
    pos = position,
    ignore_injections = true,
  })

  while node do
    if CALL_NODES[node:type()] then
      local _, _, end_row, end_col = node:range()

      local after_end = position[1] > end_row
        or (position[1] == end_row and position[2] > end_col)

      if not after_end then
        return node
      end
    end

    node = node:parent()
  end
end

local function find_arguments(node)
  for child in node:iter_children() do
    if ARGUMENT_NODES[child:type()] then
      return child
    end

    local nested = find_arguments(child)

    if nested then
      return nested
    end
  end
end

function M.inspect_call(bufnr, position)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  position = position or vim.api.nvim_win_get_cursor(0)

  local point = { position[1] - 1, position[2] }

  local ok, call = pcall(get_call_node, bufnr, point)

  -- Tree-sitter may not resolve the node immediately after ')'.
  if (not ok or not call) and point[2] > 0 then
    local previous_point = { point[1], point[2] - 1 }

    ok, call = pcall(get_call_node, bufnr, previous_point)

    if ok and call then
      local _, _, end_row, end_col = call:range()

      -- Accept only when the cursor is exactly after the call.
      if end_row ~= point[1] or end_col ~= point[2] then
        call = nil
      end
    end
  end

  if not ok or not call then
    return nil
  end

  local arguments = find_arguments(call)
  local start_row, start_col, end_row, end_col = call:range()

  return {
    node = call,
    arguments = arguments,
    node_type = call:type(),
    range = {
      start_row = start_row,
      start_col = start_col,
      end_row = end_row,
      end_col = end_col,
    },
    text = vim.treesitter.get_node_text(call, bufnr),
  }
end

local function documentation_lines(documentation)
  if type(documentation) == 'string' then
    return vim.split(documentation, '\n', { plain = true })
  end

  if type(documentation) == 'table' and documentation.value then
    return vim.split(documentation.value, '\n', { plain = true })
  end

  return {}
end

local function parameter_byte_range(label, parameter_label)
  if type(parameter_label) == 'table' then
    -- LSP parameter label ranges use UTF-16 code units.
    local first = vim.str_byteindex(label, parameter_label[1], true)
    local last = vim.str_byteindex(label, parameter_label[2], true)

    return first, last
  end

  if type(parameter_label) == 'string' then
    local first, last = label:find(parameter_label, 1, true)

    if first then
      return first - 1, last
    end
  end
end

local function render(signature, active_parameter, token)
  if token ~= current.token then
    return
  end

  local label = signature.label or ''
  local lines = { label }

  local docs = documentation_lines(signature.documentation)

  if #docs > 0 and docs[1] ~= '' then
    table.insert(lines, '')
    vim.list_extend(lines, docs)
  end

  local width = 1

  for _, line in ipairs(lines) do
    width = math.max(width, vim.fn.strdisplaywidth(line))
  end

  width = math.min(width, math.max(30, vim.o.columns - 4))

  local buf = current.buf

  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    buf = vim.api.nvim_create_buf(false, true)
    current.buf = buf
  end

  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].modifiable = true

  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)

  vim.bo[buf].modifiable = false

  -- Remove the previous active parameter highlight.
  vim.api.nvim_buf_clear_namespace(buf, highlight_ns, 0, -1)

  local win_config = {
    relative = 'cursor',
    row = 1,
    col = 0,
    width = width,
    height = #lines,
    style = 'minimal',
    border = 'rounded',
    focusable = false,
    noautocmd = true,
  }

  if current.win and vim.api.nvim_win_is_valid(current.win) then
    vim.api.nvim_win_set_config(current.win, win_config)
  else
    current.win = vim.api.nvim_open_win(buf, false, win_config)
  end

  vim.wo[current.win].wrap = true
  vim.wo[current.win].winhighlight =
    'Normal:NormalFloat,FloatBorder:FloatBorder'

  -- activeParameter is provided by SignatureHelp.
  -- Some servers also provide it inside SignatureInformation.
  if active_parameter == nil then
    active_parameter = signature.activeParameter
  end

  if active_parameter == nil then
    active_parameter = signature.active_parameter
  end

  local parameters = signature.parameters or {}
  local parameter = parameters[active_parameter and active_parameter + 1]

  if parameter then
    local first, last = parameter_byte_range(label, parameter.label)

    if first and last then
      pcall(
        vim.api.nvim_buf_add_highlight,
        buf,
        highlight_ns,
        'LspSignatureActiveParameter',
        0,
        first,
        last
      )
    end
  end
end

local function request_signature(bufnr, call)
  cancel_request()

  current.token = current.token + 1

  local token = current.token

  local clients = vim.lsp.get_clients({
    bufnr = bufnr,
    method = 'textDocument/signatureHelp',
  })

  if #clients == 0 then
    close_window()
    return
  end

  local client = clients[1]

  local params = vim.lsp.util.make_position_params(
    0,
    client.offset_encoding
  )

  -- When the cursor is immediately after ')',
  -- request Signature Help at the closing parenthesis.
  local cursor = vim.api.nvim_win_get_cursor(0)
  local cursor_row = cursor[1] - 1
  local cursor_col = cursor[2]

  if cursor_row == call.range.end_row
    and cursor_col == call.range.end_col
    and params.position.character > 0 then
    params.position.character = params.position.character - 1
  end

  local success, request_id = client:request(
    'textDocument/signatureHelp',
    params,
    function(err, result)
      if token ~= current.token then
        return
      end

      current.client_id = nil
      current.request_id = nil

      if err or not result or not result.signatures
        or #result.signatures == 0 then
        vim.schedule(function()
          if token == current.token then
            close_window()
          end
        end)

        return
      end

      local signature = result.signatures[
        (result.activeSignature or 0) + 1
      ]

      if not signature then
        vim.schedule(function()
          if token == current.token then
            close_window()
          end
        end)

        return
      end

      -- activeParameter normally belongs to the top-level
      -- SignatureHelp response.
      local active_parameter = result.activeParameter

      if active_parameter == nil then
        active_parameter = result.active_parameter
      end

      vim.schedule(function()
        render(signature, active_parameter, token)
      end)
    end,
    bufnr
  )

  if success and token == current.token then
    current.client_id = client.id
    current.request_id = request_id
  end
end

local function update()
  local bufnr = vim.api.nvim_get_current_buf()

  if vim.bo[bufnr].buftype ~= '' then
    current.token = current.token + 1
    close_window()
    return
  end

  local call = M.inspect_call(bufnr)

  if not call then
    current.token = current.token + 1
    close_window()
    return
  end

  request_signature(bufnr, call)
end

function M.setup()
  local group = vim.api.nvim_create_augroup('call-info', {
    clear = true,
  })

  vim.api.nvim_create_autocmd({
    'CursorMoved',
    'CursorMovedI',
  }, {
    group = group,
    callback = update,
  })

  vim.api.nvim_create_autocmd({
    'BufEnter',
    'InsertEnter',
    'TextChanged',
    'TextChangedI',
  }, {
    group = group,
    callback = update,
  })

  vim.api.nvim_create_autocmd({
    'BufLeave',
    'BufWipeout',
  }, {
    group = group,
    callback = function()
      current.token = current.token + 1
      close_window()
    end,
  })
end

return M

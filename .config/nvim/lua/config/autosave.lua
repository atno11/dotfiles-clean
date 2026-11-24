-- Save on InsertLeave, or 30 seconds after the last Normal-mode text edit.
-- A buffer-local flag lets format/trim hooks distinguish this from :write.
local uv = vim.uv
local delay_ms = 30000
local timers = {}
local writing = {}
local deferred = {}

local function cancel(buf)
  local timer = timers[buf]
  timers[buf] = nil
  deferred[buf] = nil
  if timer then
    timer:stop()
    timer:close()
  end
end

local function eligible(buf)
  if not vim.api.nvim_buf_is_valid(buf) or not vim.api.nvim_buf_is_loaded(buf) then
    return false
  end
  local bo = vim.bo[buf]
  if bo.buftype ~= '' or not bo.buflisted or not bo.modifiable or bo.readonly or not bo.modified then
    return false
  end
  local name = vim.api.nvim_buf_get_name(buf)
  if name == '' or name:match '^%a[%w+.-]*://' then
    return false
  end
  return not uv.fs_stat(name) or vim.fn.filewritable(name) == 1
end

local function save(buf)
  cancel(buf)
  if writing[buf] or not eligible(buf) then
    return
  end
  local mode = vim.api.nvim_get_mode().mode
  if mode:match '^[iRc]' or vim.fn.pumvisible() == 1 then
    deferred[buf] = true
    return
  end
  writing[buf] = true
  vim.b[buf].hybrid_autosave_writing = true
  local ok, err = pcall(function()
    vim.api.nvim_buf_call(buf, function()
      vim.cmd 'silent update'
    end)
  end)
  if vim.api.nvim_buf_is_valid(buf) then
    vim.b[buf].hybrid_autosave_writing = nil
  end
  writing[buf] = nil
  if not ok then
    vim.notify('Autosave failed: ' .. tostring(err), vim.log.levels.WARN)
  end
end

local function debounce(buf)
  cancel(buf)
  if not eligible(buf) then
    return
  end
  local timer = assert(uv.new_timer())
  timers[buf] = timer
  timer:start(delay_ms, 0, vim.schedule_wrap(function()
    if timers[buf] ~= timer then
      return
    end
    save(buf)
  end))
end

local function flush_deferred()
  for _, buf in ipairs(vim.tbl_keys(deferred)) do
    save(buf)
  end
end

local group = vim.api.nvim_create_augroup('hybrid-autosave', { clear = true })
vim.api.nvim_create_autocmd('TextChanged', {
  group = group,
  callback = function(args)
    if not writing[args.buf] then
      debounce(args.buf)
    end
  end,
})
vim.api.nvim_create_autocmd('InsertLeave', {
  group = group,
  callback = function(args)
    save(args.buf)
    -- A Normal edit in another buffer may have become due during this Insert.
    flush_deferred()
  end,
})
vim.api.nvim_create_autocmd('CmdlineLeave', {
  group = group,
  callback = function()
    vim.schedule(flush_deferred)
  end,
})
vim.api.nvim_create_autocmd('BufWritePost', {
  group = group,
  callback = function(args)
    cancel(args.buf)
  end,
})
vim.api.nvim_create_autocmd({ 'BufUnload', 'BufWipeout' }, {
  group = group,
  callback = function(args)
    cancel(args.buf)
  end,
})
vim.api.nvim_create_autocmd('VimLeavePre', {
  group = group,
  callback = function()
    for buf in pairs(timers) do
      cancel(buf)
    end
  end,
})

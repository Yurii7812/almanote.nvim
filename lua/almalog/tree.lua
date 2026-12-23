-- 日を書いたら、親（週・月・年）のファイルも作って、互いのリンクを揃える（ほかの md アプリでも行き来できるように）
local dates = require('almalog.dates')
local doc = require('almalog.doc')
local M = {}

function M.read(path)
  local f = io.open(path, 'r')
  if not f then return end
  local s = f:read('*a')
  f:close()
  return vim.split((s:gsub('\n$', '')), '\n', { plain = true })
end

--- 途中で切れたファイルが残らないように、別名で書いてから置き換える
function M.write(path, text)
  vim.fn.mkdir(vim.fs.dirname(path), 'p')
  local real = vim.uv.fs_realpath(path) or path
  local tmp = real .. '.tmp' .. vim.uv.os_getpid()
  local f = assert(io.open(tmp, 'w'))
  assert(f:write(text))
  assert(f:close())
  assert(vim.uv.fs_rename(tmp, real))
end

--- name から上へ、親のファイルに name へのリンクがあるようにする
function M.link(dir, name)
  local parent = dates.parent(name)
  while parent do
    local path = dir .. '/' .. parent .. '.md'
    local old = M.read(path) or { '' }
    local b = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(b, 0, -1, false, old)
    doc.add_section(b, name, dates.label(name))
    doc.ensure_head(b, parent, doc.created(path, parent))
    local new = vim.api.nvim_buf_get_lines(b, 0, -1, false)
    vim.api.nvim_buf_delete(b, { force = true })
    if not vim.deep_equal(old, new) then M.write(path, table.concat(new, '\n') .. '\n') end
    name, parent = parent, dates.parent(parent)
  end
end

return M

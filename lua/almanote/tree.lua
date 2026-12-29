-- 日を書いたら、親（週・月・年・index）のファイルも作って、互いのリンクを揃える（ほかの md アプリでも行き来できるように）
local dates = require('almanote.dates')
local doc = require('almanote.doc')
local stamp = require('almanote.stamp')
local M = {}

--- ファイルそのままの行
function M.raw(path)
  local f = io.open(path, 'r')
  if not f then return end
  local s = f:read('*a')
  f:close()
  return vim.split((s:gsub('\n$', '')), '\n', { plain = true })
end

--- 行ごとの文字と時刻 { { t, c } }
function M.entries(path)
  local raw = M.raw(path)
  return raw and stamp.parse(doc.from_disk(raw))
end

--- 時刻を除いた行
function M.read(path)
  local e = M.entries(path)
  return e and stamp.texts(e)
end

--- 日のファイルを lines にする。前からある行の時刻はそのまま、新しい行には今の時刻
function M.save(path, lines)
  local e = stamp.update(M.entries(path) or {}, lines, stamp.now())
  M.write(path, table.concat(stamp.join(e), '\n') .. '\n')
end

--- 途中で切れたファイルが残らないように、別名で書いてから置き換える
function M.write(path, text)
  vim.fn.mkdir(vim.fs.dirname(path), 'p')
  local real = vim.uv.fs_realpath(path) or path
  local st = vim.uv.fs_stat(real)
  local tmp = real .. '.tmp' .. vim.uv.os_getpid()
  local f = assert(io.open(tmp, 'wb'))
  assert(f:write(text))
  assert(f:close())
  if st then vim.uv.fs_chmod(tmp, st.mode % 4096) end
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

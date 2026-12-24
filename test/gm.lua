-- nvim --headless -u NONE -l test/gm.lua
-- GM のウィンドウを実際に開く回帰テスト。実物の vault は使わない。
vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.env.ALMANOTE_NO_IME = '1'
vim.o.lines, vim.o.columns = 18, 100
local api, fn = vim.api, vim.fn
local doc, M = require('almanote.doc'), require('almanote')
local dir = fn.tempname()
fn.mkdir(dir, 'p')
local date = '2026-12-23'
local lines = { doc.TOC, doc.prefix(1) .. 'first', doc.prefix(2) .. 'second',
  '', doc.JOURNAL, '', '<a id="1"></a>' }
for i = 1, 30 do lines[#lines + 1] = 'line ' .. i end
lines[#lines + 1] = '<a id="2"></a>'
lines[#lines + 1] = 'second block'
fn.writefile(lines, dir .. '/' .. date .. '.md')
M.setup({ dir = dir, lang = 'en', lines = 30 })
M._open_name(date)
M.write()
local right = api.nvim_get_current_win()
local left = api.nvim_tabpage_list_wins(0)[1]
assert(left ~= right)
local function eq(a, b) assert(vim.deep_equal(a, b), vim.inspect(a) .. ' != ' .. vim.inspect(b)) end
local function hint(block, p, total)
  local text = ('Block %d  %d/%d'):format(block, p, total)
  assert(vim.wait(1000, function() return M.hint():find(text, 1, true) ~= nil end), M.hint())
end
local function view() return api.nvim_win_call(left, fn.winsaveview) end
hint(1, 1, 2)
local first = view()
local pos = api.nvim_win_get_cursor(right)
local content = api.nvim_buf_get_lines(0, 0, -1, false)
M._step(1)
hint(1, 2, 2)
local second = view()
assert(second.topline > first.topline)
eq(api.nvim_win_get_cursor(right), pos)
eq(api.nvim_buf_get_lines(0, 0, -1, false), content)
M._step(-1)
hint(1, 1, 2)
eq(view().topline, first.topline)
M._step(1)
M._step(1)
hint(2, 1, 1)
M._step(-1)
hint(1, 2, 2)
eq(view().topline, second.topline)
-- 端では止まり、隣のファイルへは移らない
local said
vim.notify = function(m) said = m end
local function here() return fn.fnamemodify(api.nvim_buf_get_name(0), ':t:r') end
local function stops(dir, name, msg)
  said = nil
  for _ = 1, 12 do M._step(dir) if said then break end end
  assert(said and said:find(msg, 1, true), vim.inspect(said))
  eq(here(), name)
end
for _, d in ipairs({ '2026-12-22', '2026-12-24', '2026-12-16' }) do
  fn.writefile({ doc.TOC, '', doc.JOURNAL, '', 'text ' .. d }, dir .. '/' .. d .. '.md')
end
stops(1, date, 'last one')
stops(-1, date, 'first one')
M.finish()
for _, name in ipairs({ '2026-12-w4', '2026-12-w3', '2026-12', '2026', 'index' }) do
  M._open_name(name)
  M.write()
  stops(1, name, 'last one')
  stops(-1, name, 'first one')
  M.finish()
end
-- 週の中では、次の日付へ進む
M._open_name('2026-12-w4')
M.write(true)
api.nvim_win_set_cursor(0, { 1, 0 })
fn.search('2026-12-22.md', 'w')
local at = fn.line('.')
for _ = 1, 6 do if fn.line('.') == at then M._step(1) end end
assert(fn.line('.') > at)
M.finish()
fn.delete(dir, 'rf')
print('GM page navigation passed')

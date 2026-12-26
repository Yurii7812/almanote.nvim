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
  -- 全部見えている時は、何も出ない
  local text = total > 1 and ((p < total and 'more ' or '') .. p .. '/' .. total)
  local function at()
    return api.nvim_win_call(left, function()
      for l = fn.line('w0'), 1, -1 do local id = fn.getline(l):match('^<a id="(%d+)">') if id then return tonumber(id) end end
    end)
  end
  local ok = vim.wait(1000, function()
    if at() ~= block then return false end
    if text then return M.hint():find(text, 1, true) ~= nil end
    return not M.hint():find('%d/%d')
  end)
  assert(ok, ('%s / %s %d'):format(M.hint(), tostring(at()), block))
end
local function view() return api.nvim_win_call(left, fn.winsaveview) end
hint(2, 1, 1) -- 時刻の無い日は、最後のブロックから
local function screen()
  vim.cmd('redraw')
  local l = {}
  for r = 1, vim.o.lines do local t = '' for c = 1, vim.o.columns do t = t .. fn.screenstring(r, c) end l[r] = t end
  return table.concat(l, '\n')
end
local shown = screen()
assert(shown:find('%-%-%- Block 2.*second block'), shown) -- 左：見出しの下に文
assert(shown:find('%-%-%- Block 1.*first.*%-%-%- Block 2.*second'), shown) -- 右：見出しの下に箇条書き
assert(not table.concat(api.nvim_buf_get_lines(0, 0, -1, false), '\n'):find('--- Block', 1, true))
M._step(-1)
M._step(-1)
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
local function here() return fn.fnamemodify(api.nvim_buf_get_name(0), ':t:r') end
local function stops(dir, name, msg)
  for _ = 1, 12 do M._step(dir) end
  assert(vim.wait(1000, function() return M.hint():find(msg, 1, true) ~= nil end), M.hint())
  eq(here(), name)
end
for _, d in ipairs({ '2026-12-22', '2026-12-24', '2026-12-16' }) do
  fn.writefile({ doc.TOC, '', doc.JOURNAL, '', 'text ' .. d }, dir .. '/' .. d .. '.md')
end
stops(1, date, 'last one')
stops(-1, date, 'first one')
M.finish()
-- もうまとめてあるブロックは、書き込みにせず、そのまとめの上で開く。空の「-」も足さない
M._open_name(date)
local before = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), '\n')
M.write()
eq(table.concat(api.nvim_buf_get_lines(0, 0, -1, false), '\n'), before)
left, right = unpack(api.nvim_tabpage_list_wins(0))
local function move(lnum)
  api.nvim_win_set_cursor(0, { lnum, 0 })
  api.nvim_exec_autocmds('CursorMoved', { buffer = 0 })
end
local function on(win) return fn.getbufoneline("%", api.nvim_win_get_cursor(win)[1]) end
assert(api.nvim_get_current_win() == right and on(right):find('second'))
-- 左で本文を読み進めると、右もそのブロックへ。左の画面は動かさない
M._follow()
assert(api.nvim_get_current_win() == left and on(left) == 'second block')
local top = view().topline
move(fn.search('^line 28$', 'bnw'))
assert(on(right):find('first'), on(right))
hint(1, 2, 2)
assert(view().topline <= top)
M._follow() -- リンクの無い行で Enter: 右へ戻る
assert(api.nvim_get_current_win() == right and on(right):find('first'))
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
-- 日の gm では、見えている範囲がそのまま1つのブロックになる
local long = '2026-12-10'
local body = { doc.JOURNAL, '' }
for i = 1, 100 do body[#body + 1] = i % 9 == 0 and '' or 'row ' .. i end
fn.writefile(body, dir .. '/' .. long .. '.md')
local function ids() return vim.tbl_map(function(m) return m.id end, doc.parse(0).marks) end
local function text() return table.concat(api.nvim_buf_get_lines(0, 0, -1, false), '\n') end
local function windows() left, right = unpack(api.nvim_tabpage_list_wins(0)) end
local function seen() return api.nvim_win_call(left, function() return fn.getline(fn.line('w0'), fn.line('w$')) end) end
local function range() local r = vim.tbl_filter(function(l) return l:match('^row') end, seen()) return r[1], r[#r] end
local function add(t) api.nvim_set_current_line(api.nvim_get_current_line() .. t) end
M._open_name(long)
local plain_text = text()
M.write() windows()
M._step(-1)
M.finish()
eq(text(), plain_text) -- 見ただけでは、何も付かない
M.write() windows()
M._step(-1) M._step(-1)
local a, z = range()
hint(ids()[#ids() - 2], 1, 1) -- 1画面＝1ブロック。「1/2」にはならない
add('ここの話')
local id = doc.item(api.nvim_get_current_line())
M.finish()
eq(ids()[#ids()], id) -- 書いた所より後ろの目印は残らない
-- その目次から飛ぶと、書いた時に見えていた所
fn.search('ここの話', 'w')
M._follow()
local d = doc.parse(0)
assert(fn.line('w0') >= doc.target(d.lines, tostring(id)) - 1 and fn.line('w0') <= fn.line('.'))
eq(api.nvim_get_current_line(), a)
-- 開き直しても同じ範囲。前のブロックも動いていない
local was = ids()
M.write() windows()
while true do
  local r = { range() }
  if r[1] == a then eq(r[2], z) break end
  M._step(-1)
end
-- 左を好きな所まで動かして書くと、そこから始まる
while M.hint():find('last one', 1, true) == nil do M._step(1) vim.wait(20) end
api.nvim_win_call(left, function() fn.winrestview({ topline = fn.search('^row 70$', 'nw'), lnum = fn.search('^row 71$', 'nw'), col = 0 }) end)
eq((range()), 'row 70')
api.nvim_set_current_win(right)
M._open(false)
add('70から')
eq((range()), 'row 70')
id = doc.item(api.nvim_get_current_line())
M.finish()
eq(vim.list_slice(ids(), 1, #was), was)
eq(d.lines[1] and api.nvim_buf_get_lines(0, 0, -1, false)[doc.target(api.nvim_buf_get_lines(0, 0, -1, false), tostring(id))], 'row 70')
eq(#vim.tbl_filter(function(l) return l:match('^row') end, api.nvim_buf_get_lines(0, 0, -1, false)), 89) -- 本文は1行も変わらない
-- 番号は上から順
local sorted = ids() table.sort(sorted) eq(ids(), sorted)
-- ほかの日から指されている目印は、使っていなくても残す
M.write() windows()
local tail = ids()[#ids()]
assert(tail > id)
fn.writefile({ doc.JOURNAL, '', ('[%s(%d)](%s.md#%d)'):format(long, tail, long, tail) }, dir .. '/2026-12-11.md')
M.finish()
eq(ids()[#ids()], tail)
fn.delete(dir, 'rf')
print('GM page navigation passed')

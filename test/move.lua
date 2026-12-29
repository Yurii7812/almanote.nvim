-- nvim --headless -u NONE -l test/move.lua
-- Ctrl＋矢印で、階層と日付を動く。書く画面は開いたまま。gT で切り替える
vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.env.ALMANOTE_NO_IME = '1'
vim.o.lines, vim.o.columns = 18, 100
local api, fn = vim.api, vim.fn
local doc, dates, M = require('almanote.doc'), require('almanote.dates'), require('almanote')
local dir = fn.tempname()
fn.mkdir(dir, 'p')
vim.env.XDG_CONFIG_HOME = dir .. '/conf'
local function day(name, body) fn.writefile(vim.list_extend({ doc.JOURNAL, '' }, body), dir .. '/' .. name .. '.md') end
local long = {}
for i = 1, 60 do long[i] = 'row ' .. i end
day('2026-12-22', { '22日' })
day('2026-12-23', long)
day('2026-12-24', { '24日' })
day('2026-12-29', { '29日' })
fn.writefile({ doc.TOC, '', doc.JOURNAL, '' }, dir .. '/2026-12-25.md') -- 読むものが無い日
M.setup({ dir = dir, lang = 'en' })
local function eq(a, b) assert(vim.deep_equal(a, b), debug.traceback(vim.inspect(a) .. ' != ' .. vim.inspect(b))) end
local function names() return vim.tbl_map(function(w) return fn.fnamemodify(api.nvim_buf_get_name(api.nvim_win_get_buf(w)), ':t:r') end, api.nvim_tabpage_list_wins(0)) end
local function key(k) api.nvim_feedkeys(vim.keycode(k), 'xt', false) end
local function files() local o = {} for f in vim.fs.dir(dir) do if f:match('%.md$') then o[f] = fn.readfile(dir .. '/' .. f) end end return o end
local function texts() local o = {} for f, l in pairs(files()) do for _, x in ipairs(l) do if x:match('%S') then o[#o + 1] = f .. x end end end table.sort(o) return o end

-- 1画面：上へ、下へ戻ると同じ行。左右は同じ段
M._open_name('2026-12-23')
api.nvim_win_set_cursor(0, { fn.search('^row 40$', 'nw'), 2 })
key('<C-Up>') eq(names(), { '2026-12-w4' })
assert(api.nvim_get_current_line():find('2026-12-23', 1, true))
key('<C-Up>') eq(names(), { '2026-12' })
key('<C-Right>') eq(names(), { '2026-12' }) -- 端で止まる
key('<C-Down>') eq(names(), { '2026-12-w4' })
key('<C-Down>') eq(names(), { '2026-12-23' })
eq(api.nvim_get_current_line(), 'row 40')
key('<C-Down>') eq(names(), { '2026-12-23' })
key('<C-Left>') eq(names(), { '2026-12-22' })
key('<C-Right>') key('<C-Right>') eq(names(), { '2026-12-24' })

-- 書く画面のまま：左右の幅も同じ
M._open_name('2026-12-23')
M.write()
key('<Esc>')
M._step(-1)
local wins = api.nvim_tabpage_list_wins(0)
api.nvim_win_set_width(wins[1], 45)
local function width() return api.nvim_win_get_width(api.nvim_tabpage_list_wins(0)[1]) end
local function top() return api.nvim_win_call(api.nvim_tabpage_list_wins(0)[1], function() return fn.getline(fn.line('w0'), fn.line('w0') + 1) end) end
local was, hint = top(), M._state()
eq(width(), 45)
key('<C-Up>') eq(names(), { '2026-12-23', '2026-12-w4' }) eq(M._state().kind, 'up') eq(width(), 45)
assert(not table.concat(api.nvim_buf_get_lines(0, 0, -1, false), '\n'):find('\n%- *\n')) -- 動いただけで、空の箇条書きを足さない
key('<C-Up>') eq(names(), { '2026-12-w4', '2026-12' }) eq(width(), 45)
key('<C-Up>') eq(names(), { '2026-12', '2026' })
key('<C-Up>') eq(names(), { '2026', 'index' })
key('<C-Up>') eq(names(), { '2026', 'index' })
for _ = 1, 3 do key('<C-Down>') end
eq(names(), { '2026-12-23', '2026-12-w4' })
key('<C-Down>') eq(names(), { '2026-12-23', '2026-12-23' }) eq(M._state().kind, 'toc') eq(width(), 45)
eq(top(), was)
-- 前後の日。読むものが無い日は飛ばす
key('<C-Right>') eq(names(), { '2026-12-24', '2026-12-24' })
key('<C-Right>') eq(names(), { '2026-12-29', '2026-12-29' })
key('<C-Right>') eq(names(), { '2026-12-29', '2026-12-29' })
key('<C-Left>') key('<C-Left>') eq(names(), { '2026-12-23', '2026-12-23' })
-- 書いている途中でも動けて、書いたものは残る
M._open(false) key('<Esc>')
api.nvim_feedkeys('A要点' .. vim.keycode('<C-Up>'), 'xt!', false)
eq(names(), { '2026-12-23', '2026-12-w4' })
assert(table.concat(fn.readfile(dir .. '/2026-12-23.md'), '\n'):find('%- %[要点%]%(#%d+%)'))
eq(api.nvim_get_mode().mode, 'n')
-- 左を読んでいる時は、左のまま
api.nvim_set_current_win(api.nvim_tabpage_list_wins(0)[1])
key('<C-Left>') eq(names()[2], '2026-12-w4')
M.finish()
eq(#names(), 1)

-- gT：切り替えて閉じると、元の窓と場所のまま。オフなら、いつもの Ctrl＋矢印
M._open_name('2026-12-23')
api.nvim_win_set_cursor(0, { fn.search('^row 5$', 'nw'), 0 })
local pos, win = api.nvim_win_get_cursor(0), api.nvim_get_current_win()
key('gT')
eq(#api.nvim_list_wins(), 2)
local text = api.nvim_buf_get_lines(0, 0, -1, false)
eq(#text, 2)
assert(text[1]:find('Ctrl+arrows', 1, true) and text[1]:find('on$'), text[1])
key('<CR>')
assert(api.nvim_buf_get_lines(0, 0, -1, false)[1]:find('off'))
key('j') key('<Right>')
assert(api.nvim_buf_get_lines(0, 1, 2, false)[1]:find('Punctuation$'))
eq({ M.config.wrap, M.config.breaks }, { true, false })
key('<Left>')
assert(api.nvim_buf_get_lines(0, 1, 2, false)[1]:find('breaks$'))
key('<Space>')
assert(api.nvim_buf_get_lines(0, 1, 2, false)[1]:find('off$'))
eq(M.config.wrap, false)
key('<Esc>')
eq({ api.nvim_get_current_win(), api.nvim_win_get_cursor(0) }, { win, pos })
key('<C-Right>') eq(names(), { '2026-12-23' }) eq(api.nvim_win_get_cursor(0)[1], pos[1])
eq(require('almanote.settings').load().arrows, false)
-- u で戻したら、ファイルも戻る
local function saved() api.nvim_exec_autocmds('BufLeave', { buffer = 0 }) return table.concat(fn.readfile(dir .. '/2026-12-23.md'), '\n') end
key('AKOKO<Esc>')
assert(saved():find('row 5KOKO', 1, true))
key('u')
eq(api.nvim_get_current_line(), 'row 5')
assert(not saved():find('KOKO', 1, true))
-- Ctrl+J：前の日を見ていても、書く画面でも、今日の一番下へ。もうそこで書いていれば区切り
local today = dates.today()
day(today, { '今日の文' })
local was23 = saved()
for _, screen in ipairs({ false, true }) do
  M._open_name('2026-12-23')
  if screen then M.write() end
  key('<Esc><C-j>')
  eq(names(), { today })
  eq(api.nvim_win_get_cursor(0)[1], api.nvim_buf_line_count(0))
end
eq(table.concat(fn.readfile(dir .. '/2026-12-23.md'), '\n'), was23)
fn.delete(dir, 'rf')
print('移動: ok')
